package tech.miyukivigil.seaphone

import android.content.Context
import org.bouncycastle.asn1.x500.X500Name
import org.bouncycastle.cert.jcajce.JcaX509CertificateConverter
import org.bouncycastle.cert.jcajce.JcaX509v3CertificateBuilder
import org.bouncycastle.operator.jcajce.JcaContentSignerBuilder
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.math.BigInteger
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.security.spec.ECGenParameterSpec
import java.util.Date
import java.util.UUID
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocketFactory
import javax.net.ssl.X509TrustManager

object TlsIdentity {
    private const val KS_FILE = "seaphone_identity.p12"
    private const val KS_PASS = "seaphone-local"
    private const val ALIAS = "client"
    private const val PREFS = "sea_phone_prefs"

    fun deviceId(ctx: Context): String {
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        var id = prefs.getString("device_id", null)
        if (id.isNullOrBlank()) {
            id = UUID.randomUUID().toString()
            prefs.edit().putString("device_id", id).apply()
        }
        return id
    }

    fun saveDesktopPeer(ctx: Context, host: String, port: Int, fingerprint: String, name: String) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString("peer_host", host)
            .putInt("peer_port", port)
            .putString("peer_fp", fingerprint.lowercase())
            .putString("peer_name", name)
            .apply()
    }

    data class PeerConfig(val host: String, val port: Int, val fingerprint: String, val name: String)

    fun loadDesktopPeer(ctx: Context): PeerConfig? {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val host = p.getString("peer_host", null) ?: return null
        val fp = p.getString("peer_fp", null) ?: return null
        val port = p.getInt("peer_port", Proto.DEFAULT_PORT)
        val name = p.getString("peer_name", "sea-shell") ?: "sea-shell"
        return PeerConfig(host, port, fp, name)
    }

    private fun loadOrCreateKeyStore(ctx: Context): KeyStore {
        val file = File(ctx.filesDir, KS_FILE)
        val ks = KeyStore.getInstance("PKCS12")
        if (file.exists()) {
            FileInputStream(file).use { ks.load(it, KS_PASS.toCharArray()) }
            return ks
        }

        val kpg = KeyPairGenerator.getInstance("EC")
        kpg.initialize(ECGenParameterSpec("secp256r1"), SecureRandom())
        val kp = kpg.generateKeyPair()

        val id = deviceId(ctx)
        val now = System.currentTimeMillis()
        val notBefore = Date(now - 86_400_000L)
        val notAfter = Date(now + 3650L * 86_400_000L)
        val subject = X500Name("CN=$id")
        val serial = BigInteger(128, SecureRandom())

        val builder = JcaX509v3CertificateBuilder(subject, serial, notBefore, notAfter, subject, kp.public)
        val signer = JcaContentSignerBuilder("SHA256withECDSA").build(kp.private)
        val cert = JcaX509CertificateConverter().getCertificate(builder.build(signer))

        ks.load(null, null)
        ks.setKeyEntry(ALIAS, kp.private, KS_PASS.toCharArray(), arrayOf(cert))
        FileOutputStream(file).use { ks.store(it, KS_PASS.toCharArray()) }
        return ks
    }

    fun certFingerprint(cert: X509Certificate): String {
        val md = MessageDigest.getInstance("SHA-256")
        return Proto.bytesToHex(md.digest(cert.encoded))
    }

    fun buildSocketFactory(ctx: Context, expectedServerFp: String?): SSLSocketFactory {
        val ks = loadOrCreateKeyStore(ctx)
        val kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm())
        kmf.init(ks, KS_PASS.toCharArray())

        val trustManager = object : X509TrustManager {
            override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) {}
            override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
                val leaf = chain?.firstOrNull() ?: throw CertificateException("No server cert")
                if (!expectedServerFp.isNullOrBlank()) {
                    val actual = certFingerprint(leaf)
                    if (!actual.equals(expectedServerFp, ignoreCase = true)) {
                        throw CertificateException("Server certificate fingerprint mismatch: $actual")
                    }
                }
            }
            override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
        }

        val sslCtx = SSLContext.getInstance("TLS")
        sslCtx.init(kmf.keyManagers, arrayOf(trustManager), SecureRandom())
        return sslCtx.socketFactory
    }
}
