package app.braviaremote.bravia_remote

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.math.BigInteger
import java.net.Socket
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.Principal
import java.security.PrivateKey
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.util.Date
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLEngine
import javax.net.ssl.X509ExtendedKeyManager
import javax.security.auth.x500.X500Principal

/**
 * The phone's TLS client identity: an RSA-2048 key pair generated inside the
 * Android Keystore. The private key is non-exportable; TLS signing happens in
 * the Keystore. Only the self-signed certificate (public data) leaves here.
 */
object KeystoreIdentity {
    private const val PROVIDER = "AndroidKeyStore"
    // v2: v1 keys lacked the raw-RSA permission TLS 1.3 needs (see generate()).
    private const val ALIAS = "bravia_remote_client_v2"
    private val RETIRED_ALIASES = listOf("bravia_remote_client_v1")
    private const val KEY_SIZE_BITS = 2048
    private const val VALIDITY_YEARS = 20L
    private const val SERIAL_BITS = 64

    private val lock = Any()

    private fun keyStore(): KeyStore = KeyStore.getInstance(PROVIDER).apply { load(null) }

    /** Returns the identity, generating it on first use. */
    fun entry(): KeyStore.PrivateKeyEntry = synchronized(lock) {
        val store = keyStore()
        RETIRED_ALIASES.filter(store::containsAlias).forEach(store::deleteEntry)
        if (!store.containsAlias(ALIAS)) generate()
        keyStore().getEntry(ALIAS, null) as KeyStore.PrivateKeyEntry
    }

    fun certificateDer(): ByteArray = entry().certificate.encoded

    fun reset() = synchronized(lock) {
        val store = keyStore()
        if (store.containsAlias(ALIAS)) store.deleteEntry(ALIAS)
    }

    private fun generate() {
        val now = System.currentTimeMillis()
        // PURPOSE_DECRYPT + ENCRYPTION_PADDING_NONE: for TLS 1.3 RSA-PSS
        // CertificateVerify, Conscrypt applies the PSS padding itself and asks
        // the Keystore for a raw RSA private-key operation. Without this the
        // handshake fails. The key remains non-exportable.
        val spec = KeyGenParameterSpec.Builder(
            ALIAS,
            KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_DECRYPT,
        )
            .setKeySize(KEY_SIZE_BITS)
            // TLS 1.2 client auth signs with NONEwithRSA (PKCS#1) or
            // SHA-x; TLS 1.3 requires RSA-PSS. Allow exactly those.
            .setDigests(
                KeyProperties.DIGEST_NONE,
                KeyProperties.DIGEST_SHA256,
                KeyProperties.DIGEST_SHA384,
                KeyProperties.DIGEST_SHA512,
            )
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setSignaturePaddings(
                KeyProperties.SIGNATURE_PADDING_RSA_PKCS1,
                KeyProperties.SIGNATURE_PADDING_RSA_PSS,
            )
            .setCertificateSubject(X500Principal("CN=atvremote"))
            .setCertificateSerialNumber(BigInteger(SERIAL_BITS, SecureRandom()).add(BigInteger.ONE))
            .setCertificateNotBefore(Date(now - TimeUnit.DAYS.toMillis(1)))
            .setCertificateNotAfter(Date(now + TimeUnit.DAYS.toMillis(365 * VALIDITY_YEARS)))
            .build()
        KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_RSA, PROVIDER).apply {
            initialize(spec)
            generateKeyPair()
        }
    }

    /** Presents the Keystore identity as the TLS client certificate. */
    fun keyManager(): X509ExtendedKeyManager {
        val entry = entry()
        val key = entry.privateKey
        val chain = arrayOf(entry.certificate as X509Certificate)
        return object : X509ExtendedKeyManager() {
            override fun chooseClientAlias(keyType: Array<out String>?, issuers: Array<out Principal>?, socket: Socket?) = ALIAS
            override fun chooseEngineClientAlias(keyType: Array<out String>?, issuers: Array<out Principal>?, engine: SSLEngine?) = ALIAS
            override fun getClientAliases(keyType: String?, issuers: Array<out Principal>?) = arrayOf(ALIAS)
            override fun getCertificateChain(alias: String?) = chain
            override fun getPrivateKey(alias: String?): PrivateKey = key
            override fun getServerAliases(keyType: String?, issuers: Array<out Principal>?): Array<String>? = null
            override fun chooseServerAlias(keyType: String?, issuers: Array<out Principal>?, socket: Socket?): String? = null
        }
    }
}
