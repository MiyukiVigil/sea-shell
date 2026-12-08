use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::pki_types::{CertificateDer, PrivateKeyDer, ServerName, UnixTime};
use rustls::pki_types::pem::PemObject;
use rustls::server::danger::{ClientCertVerified, ClientCertVerifier};
use rustls::{DigitallySignedStruct, DistinguishedName, Error as TlsError, SignatureScheme};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::fs;
use std::io;
use std::path::Path;
use std::process::Command;
use std::sync::{Arc, RwLock};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct IdentityMeta {
    pub device_id: String,
    pub device_name: String,
    pub fingerprint: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TrustedPeer {
    pub device_id: String,
    pub device_name: String,
    pub device_type: String,
    pub fingerprint: String,
    #[serde(default)]
    pub last_address: String,
}

#[derive(Debug, Default, Clone, Serialize, Deserialize)]
pub struct TrustStore {
    pub peers: HashMap<String, TrustedPeer>, // keyed by device_id
}

impl TrustStore {
    pub fn load(dir: &Path) -> Self {
        let p = dir.join("trusted_peers.json");
        fs::read_to_string(&p)
            .ok()
            .and_then(|s| serde_json::from_str(&s).ok())
            .unwrap_or_default()
    }

    pub fn save(&self, dir: &Path) -> io::Result<()> {
        fs::create_dir_all(dir)?;
        let p = dir.join("trusted_peers.json");
        let tmp = dir.join("trusted_peers.json.tmp");
        fs::write(&tmp, serde_json::to_string_pretty(self).unwrap_or_default())?;
        fs::rename(tmp, p)
    }

    pub fn is_trusted_fp(&self, fp: &str) -> bool {
        self.peers.values().any(|p| p.fingerprint == fp)
    }

    pub fn find_by_fp(&self, fp: &str) -> Option<&TrustedPeer> {
        self.peers.values().find(|p| p.fingerprint == fp)
    }
}

pub fn cert_fingerprint(cert: &CertificateDer<'_>) -> String {
    let mut h = Sha256::new();
    h.update(cert.as_ref());
    hex::encode(h.finalize())
}

pub fn short_code(fp: &str) -> String {
    // 6-digit human verification code derived from fingerprint hex
    let v = u32::from_str_radix(fp.get(0..8).unwrap_or("0"), 16).unwrap_or(0);
    format!("{:06}", v % 1_000_000)
}

/// Ensure ECDSA P-256 self-signed PEM cert + key exist in `dir`.
pub fn load_or_create_identity(
    dir: &Path,
    default_name: &str,
) -> io::Result<(IdentityMeta, Vec<CertificateDer<'static>>, PrivateKeyDer<'static>)> {
    fs::create_dir_all(dir)?;
    let cert_path = dir.join("identity.pem");
    let key_path = dir.join("identity.key");
    let meta_path = dir.join("identity.json");

    if !cert_path.exists() || !key_path.exists() {
        let device_id = uuid::Uuid::new_v4().to_string();
        let status = Command::new("openssl")
            .args([
                "req",
                "-x509",
                "-newkey",
                "ec",
                "-pkeyopt",
                "ec_paramgen_curve:prime256v1",
                "-keyout",
            ])
            .arg(&key_path)
            .arg("-out")
            .arg(&cert_path)
            .args(["-days", "3650", "-nodes", "-subj"])
            .arg(format!("/CN={device_id}"))
            .status()?;
        if !status.success() {
            return Err(io::Error::new(
                io::ErrorKind::Other,
                "openssl failed to generate sea-phone identity certificate",
            ));
        }
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = fs::set_permissions(&key_path, fs::Permissions::from_mode(0o600));
        }
        let certs: Vec<CertificateDer<'static>> = CertificateDer::pem_file_iter(&cert_path)
            .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e.to_string()))?
            .collect::<Result<Vec<_>, _>>()
            .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e.to_string()))?;
        let fp = certs
            .first()
            .map(cert_fingerprint)
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidData, "empty cert"))?;
        let meta = IdentityMeta {
            device_id,
            device_name: default_name.to_string(),
            fingerprint: fp,
        };
        fs::write(&meta_path, serde_json::to_string_pretty(&meta).unwrap_or_default())?;
    }

    let certs: Vec<CertificateDer<'static>> = CertificateDer::pem_file_iter(&cert_path)
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e.to_string()))?
        .collect::<Result<Vec<_>, _>>()
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e.to_string()))?;
    let key = PrivateKeyDer::from_pem_file(&key_path)
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e.to_string()))?;
    let fp = certs
        .first()
        .map(cert_fingerprint)
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidData, "empty cert"))?;

    let mut meta: IdentityMeta = fs::read_to_string(&meta_path)
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or_else(|| IdentityMeta {
            device_id: uuid::Uuid::new_v4().to_string(),
            device_name: default_name.to_string(),
            fingerprint: fp.clone(),
        });
    meta.fingerprint = fp;
    Ok((meta, certs, key))
}

/// Custom rustls server-side client cert verifier: accepts any valid self-signed client cert
/// (we verify fingerprint pinning OR active QR pairing token at the application handshake layer).
#[derive(Debug)]
pub struct PinningClientVerifier {
    provider: Arc<rustls::crypto::CryptoProvider>,
}

impl PinningClientVerifier {
    pub fn new(provider: Arc<rustls::crypto::CryptoProvider>) -> Self {
        Self { provider }
    }
}

impl ClientCertVerifier for PinningClientVerifier {
    fn root_hint_subjects(&self) -> &[DistinguishedName] {
        &[]
    }

    fn verify_client_cert(
        &self,
        _end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _now: UnixTime,
    ) -> Result<ClientCertVerified, TlsError> {
        Ok(ClientCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, TlsError> {
        rustls::crypto::verify_tls12_signature(
            message,
            cert,
            dss,
            &self.provider.signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, TlsError> {
        rustls::crypto::verify_tls13_signature(
            message,
            cert,
            dss,
            &self.provider.signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.provider
            .signature_verification_algorithms
            .supported_schemes()
    }

    fn client_auth_mandatory(&self) -> bool {
        // Allow clients to present cert (mandatory mTLS for Android & mock client)
        true
    }
}

/// Custom rustls client-side server cert verifier checking optional expected SHA-256 fingerprint.
#[derive(Debug)]
pub struct PinningServerVerifier {
    provider: Arc<rustls::crypto::CryptoProvider>,
    expected_fp: Option<String>,
    seen_fp: Arc<RwLock<Option<String>>>,
}

impl PinningServerVerifier {
    pub fn new(
        provider: Arc<rustls::crypto::CryptoProvider>,
        expected_fp: Option<String>,
    ) -> (Self, Arc<RwLock<Option<String>>>) {
        let seen = Arc::new(RwLock::new(None));
        (
            Self {
                provider,
                expected_fp,
                seen_fp: seen.clone(),
            },
            seen,
        )
    }
}

impl ServerCertVerifier for PinningServerVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, TlsError> {
        let fp = cert_fingerprint(end_entity);
        if let Some(ref want) = self.expected_fp {
            if !fp.eq_ignore_ascii_case(want) {
                return Err(TlsError::InvalidCertificate(
                    rustls::CertificateError::BadSignature,
                ));
            }
        }
        if let Ok(mut guard) = self.seen_fp.write() {
            *guard = Some(fp);
        }
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, TlsError> {
        rustls::crypto::verify_tls12_signature(
            message,
            cert,
            dss,
            &self.provider.signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, TlsError> {
        rustls::crypto::verify_tls13_signature(
            message,
            cert,
            dss,
            &self.provider.signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.provider
            .signature_verification_algorithms
            .supported_schemes()
    }
}

pub fn build_server_config(
    certs: Vec<CertificateDer<'static>>,
    key: PrivateKeyDer<'static>,
) -> Result<Arc<rustls::ServerConfig>, TlsError> {
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let verifier = Arc::new(PinningClientVerifier::new(provider.clone()));
    let cfg = rustls::ServerConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()?
        .with_client_cert_verifier(verifier)
        .with_single_cert(certs, key)?;
    Ok(Arc::new(cfg))
}

pub fn build_client_config(
    certs: Vec<CertificateDer<'static>>,
    key: PrivateKeyDer<'static>,
    expected_server_fp: Option<String>,
) -> Result<Arc<rustls::ClientConfig>, TlsError> {
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let (verifier, _) = PinningServerVerifier::new(provider.clone(), expected_server_fp);
    let cfg = rustls::ClientConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()?
        .dangerous()
        .with_custom_certificate_verifier(Arc::new(verifier))
        .with_client_auth_cert(certs, key)?;
    Ok(Arc::new(cfg))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn identity_generation_and_reload() {
        let dir = std::env::temp_dir().join(format!("sea-phone-test-{}", uuid::Uuid::new_v4()));
        let (m1, c1, _) = load_or_create_identity(&dir, "test-host").unwrap();
        let (m2, c2, _) = load_or_create_identity(&dir, "test-host").unwrap();
        assert_eq!(m1.device_id, m2.device_id);
        assert_eq!(m1.fingerprint, m2.fingerprint);
        assert_eq!(c1[0].as_ref(), c2[0].as_ref());
        assert_eq!(short_code(&m1.fingerprint).len(), 6);
        let _ = fs::remove_dir_all(&dir);
    }
}
