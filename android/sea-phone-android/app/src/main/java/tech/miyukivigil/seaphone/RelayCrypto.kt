package tech.miyukivigil.seaphone

import android.util.Base64
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * Hardware-accelerated AES-256-GCM E2EE matching `native/sea-link/src/lib.rs` bit-for-bit.
 */
object RelayCrypto {
    private val rng = SecureRandom()

    fun encrypt(secretB64: String, plaintext: ByteArray): Pair<String, String> {
        val keyBytes = Base64.decode(secretB64, Base64.DEFAULT)
        val nonce = ByteArray(12).also { rng.nextBytes(it) }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(keyBytes, "AES"), GCMParameterSpec(128, nonce))
        val ct = cipher.doFinal(plaintext)
        return Pair(
            Base64.encodeToString(nonce, Base64.NO_WRAP),
            Base64.encodeToString(ct, Base64.NO_WRAP),
        )
    }

    fun decrypt(secretB64: String, nonceB64: String, ctB64: String): ByteArray? {
        return try {
            val keyBytes = Base64.decode(secretB64, Base64.DEFAULT)
            val nonce = Base64.decode(nonceB64, Base64.DEFAULT)
            val ct = Base64.decode(ctB64, Base64.DEFAULT)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(keyBytes, "AES"), GCMParameterSpec(128, nonce))
            cipher.doFinal(ct)
        } catch (_: Throwable) {
            null
        }
    }
}
