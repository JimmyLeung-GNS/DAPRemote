package org.dx340.remote.host

import org.dx340.remote.protocol.AppAuthentication
import org.dx340.remote.protocol.DirectApproval
import org.dx340.remote.protocol.InstallationRequest
import org.dx340.remote.protocol.JsonEnvelopeGuard
import org.dx340.remote.protocol.Wire
import org.json.JSONObject
import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction

/** One encrypted subscription. Only Verified may reach the command ledger or the sources. */
internal class AuthenticatedLink(private val testOnly: Boolean = false) {
    sealed interface Input { val request: JSONObject }
    class Greeting(override val request: JSONObject, val data: JSONObject) : Input
    class Refused(override val request: JSONObject, val reason: String) : Input
    class Enrollment(override val request: JSONObject) : Input
    class Attest(override val request: JSONObject, val binding: ByteArray, val ticket: Any) : Input
    class Certification(override val request: JSONObject, val proof: InstallationRequest) : Input
    class Verified(override val request: JSONObject, val text: String) : Input

    private var proof: AppAuthentication.Player? = null
    private var certificate: String? = null
    private var requested = false
    private var direct: Any? = null
    private var checking: Attest? = null
    private var attested = false
    private var attempted = false

    fun checkBinding() = checkNotNull(proof).directBinding(checkOnly = true)
    fun acceptAttestation(attempt: Attest, ticket: Any?) {
        check(attempt === checking && ticket === direct && ticket === attempt.ticket)
        checking = null
        attested = true
        requested = true
    }

    fun directPin(code: String, ticket: Any?, trust: ControllerTrust): String? = proof?.takeIf {
        ticket != null && ticket === direct && requested && attested && trust.knownKey == null &&
            trust.certificate == null && !trust.direct && it.matchesCode(code)
    }?.pin

    fun bindDirect(grant: ControllerTrust) {
        check(direct != null && attested && requested && grant.direct && grant.pin == checkNotNull(proof).pin)
        certificate = checkNotNull(grant.certificate)
        direct = null
    }
    fun trusted(trust: ControllerTrust) = certificate != null && certificate == trust.certificate &&
        proof?.trusted(trust.pin) == true
    fun approvalPin(code: String, trust: ControllerTrust) = proof?.takeIf {
        requested && certificate != null && certificate == trust.certificate &&
            it.pin == trust.knownKey && it.matchesCode(code)
    }?.pin

    fun read(packet: ByteArray, epoch: String, trust: ControllerTrust, setupOpen: Boolean,
             directTicket: Any? = null): Input {
        val current = proof
        val bytes = if (current == null) packet else try {
            current.verify(packet)
        } catch (_: Exception) {
            // Do not parse, echo, or respond to unauthenticated bytes once challenged.
            throw SecurityException("APP_PROOF_INVALID")
        }
        val text = Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(bytes)).toString()
        JsonEnvelopeGuard.validate(text)
        val request = JSONObject(text)
        require(request.getString("id").matches(Regex("[A-Za-z0-9-]{1,64}"))) { "MALFORMED_MESSAGE" }
        if (request.getInt("v") != 1) return Refused(request, "INCOMPATIBLE_PROTOCOL")
        val op = request.getString("type")
        // A rehearsal has no command surface, even after its temporary grant.
        if (testOnly && op != "HELLO" && op != "AUTHORIZE") return Refused(request, "TEST_ONLY")
        if (current == null) {
            val args = request.optJSONObject("args")
            if (op != "HELLO" || args?.opt("appAuth") != AppAuthentication.VERSION ||
                args.opt("appCert") != InstallationRequest.VERSION)
                return Refused(request, "APP_AUTH_REQUIRED")
            if (trust.pin == null && !setupOpen) return Refused(request, "APP_SETUP_REQUIRED")
            val challenge = try {
                AppAuthentication.Player(args.getString("appKey"))
            } catch (_: Exception) { return Refused(request, "APP_AUTH_REQUIRED") }
            if (trust.knownKey != null && trust.knownKey != challenge.pin) return Refused(request, "APP_KEY_CHANGED")
            if (trust.pin == null && directTicket != null) {
                if (args.opt("directApproval") != DirectApproval.VERSION)
                    return Refused(request, "DIRECT_UNAVAILABLE")
                if (trust.knownKey != null || trust.certificate != null || trust.direct)
                    return Refused(request, "USE_CERTIFICATE_SETUP")
                direct = directTicket
            }
            proof = challenge
            certificate = trust.certificate
            return Greeting(request, JSONObject().put("maxMessage", Wire.MAX_MESSAGE)
                .put("pairingSecurity", "Authenticated bond, verified installation and local approval")
                .put("appCert", InstallationRequest.VERSION).put("needsCertificate", certificate == null && direct == null)
                .put("directApproval", if (direct != null) DirectApproval.VERSION else null)
                .put("supportsDirectCheck", true)
                .put("appAuth", AppAuthentication.VERSION).put("challenge", challenge.challenge))
        }
        if (op == "HELLO") return Refused(request, "APP_AUTH_REQUIRED")
        if (request.opt("hostEpoch") != epoch) return Refused(request, "STALE_HOST")
        if (trusted(trust)) return Verified(request, text)
        if (trust.knownKey != null && trust.knownKey != current.pin) return Refused(request, "APP_KEY_CHANGED")
        if (certificate != trust.certificate) return Refused(request, "APP_SETUP_REQUIRED")
        if (op == "AUTHORIZE" && setupOpen) {
            val args = request.optJSONObject("args")
            val evidence = args?.has("directProof") == true || args?.has("directChain") == true
            if (direct == null && evidence) return Refused(request, "APP_SETUP_REQUIRED")
            if (direct != null || directTicket != null) {
                if (direct == null || direct !== directTicket || trust.knownKey != null || trust.direct)
                    return Refused(request, "APP_SETUP_REQUIRED")
                if (args?.has("certificateProof") == true) return Refused(request, "DIRECT_UNAVAILABLE")
                if (attested) return Enrollment(request)
                if (attempted) return Refused(request, "DIRECT_UNAVAILABLE")
                attempted = true
                val binding = if (testOnly) current.testBinding() else current.directBinding()
                return Attest(request, binding, checkNotNull(direct)).also { checking = it }
            }
            if (certificate == null) {
                val enrollment = try {
                    current.installationRequest(request.getJSONObject("args").getString("certificateProof"))
                } catch (_: Exception) { return Refused(request, "CERTIFICATE_PROOF_INVALID") }
                return Certification(request, enrollment)
            }
            requested = true
            return Enrollment(request)
        }
        return Refused(request, "APP_SETUP_REQUIRED")
    }
}
