package org.dx340.remote.controller

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import org.dx340.remote.protocol.DirectApproval
import org.json.JSONArray
import org.json.JSONObject
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.spec.ECGenParameterSpec
import java.util.Base64

/** One short-lived witness for an explicit enrollment. It uses a dedicated
 * alias, so even an unsupported/aborted attempt preserves the saved Remote key. */
internal object AndroidInstallationProof {
    private const val ALIAS = "dap.remote.direct.attestation.v1"

    // HELLO can precede the very first local approval. Only the current
    // authorization result knows whether this installation is now eligible.
    fun canConfirmOwner(grant: JSONObject) =
        grant.opt("authorized") == true && grant.opt("canConfirmOwner") == true

    @Synchronized
    fun generate(binding: ByteArray): JSONObject {
        require(binding.size == 32)
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (store.containsAlias(ALIAS)) store.deleteEntry(ALIAS)
        try {
            val spec = KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_SIGN)
                .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                .setDigests(KeyProperties.DIGEST_SHA256)
                .setAttestationChallenge(binding)
                .build()
            val witness = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").run {
                initialize(spec)
                generateKeyPair()
            }
            val chain = checkNotNull(store.getCertificateChain(ALIAS))
            require(chain.size in 2..DirectApproval.MAX_CERTIFICATES)
            val certificates = JSONArray()
            var total = 0
            for (item in chain) {
                val der = item.encoded
                total += der.size
                require(der.size in 1..DirectApproval.MAX_CERT_BYTES && total <= DirectApproval.MAX_CHAIN_BYTES)
                certificates.put(Base64.getEncoder().encodeToString(der))
            }
            return JSONObject().put("directChain", certificates)
                .put("directProof", DirectApproval.sign(witness.private, binding))
        } finally {
            if (store.containsAlias(ALIAS)) store.deleteEntry(ALIAS)
        }
    }
}
