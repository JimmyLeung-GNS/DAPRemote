package org.dx340.remote.controller

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import org.dx340.remote.protocol.AppAuthentication
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.spec.ECGenParameterSpec

/** App UID scoped. A locked or broken keystore must never trigger a software key or unsigned fallback. */
internal object ControllerIdentity {
    // Avoid giving different players the same persistent public identifier.
    internal fun alias(player: String): String {
        require(player.isNotBlank())
        val digest = MessageDigest.getInstance("SHA-256").digest("DAP-APP-1:$player".toByteArray())
        return "dap.remote.controller.p256.v1." + digest.joinToString("") { "%02x".format(it.toInt() and 255) }
    }

    fun open(player: String): AppAuthentication.Controller {
        val alias = alias(player)
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (!store.containsAlias(alias)) {
            val spec = KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN)
                .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                .setDigests(KeyProperties.DIGEST_SHA256)
                .build()
            KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").apply {
                initialize(spec)
                generateKeyPair()
            }
        }
        return AppAuthentication.Controller(store.getCertificate(alias).publicKey, store.getKey(alias, null) as PrivateKey)
    }
}
