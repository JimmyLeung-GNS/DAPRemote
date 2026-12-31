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
    class Account(override val request: JSONObject, val binding: String, val ticket: AccountWindow) : Input
    class Certification(override val request: JSONObject, val proof: InstallationRequest) : Input
    class Verified(override val request: JSONObject, val text: String) : Input

    private var proof: AppAuthentication.Player? = null
    private var certificate: String? = null
    // Identity equality ties the visible confirmation to a specific request.
    // No data class or string conversion exposing the comparison digits.
    class Comparison(val digits: String)
    private var visible: Comparison? = null
    private val compare get() = direct is PlayerWindow || direct is AccountWindow
    private val hardware get() = (direct as? PlayerWindow)?.hardware == true

    private var requested = false
    private var direct: Any? = null
    private var checking: Attest? = null
    private var accountCheck: Account? = null
    var account: AccountAuthority.Verified? = null
        private set
    private var evidenceReady = false
    private var attempted = false

    fun checkBinding() = checkNotNull(proof).directBinding(checkOnly = true)
    fun acceptAttestation(attempt: Attest, ticket: Any?) {
        check(attempt === checking && ticket === direct && ticket === attempt.ticket)
        checking = null
        evidenceReady = true
        requested = true
    }

    fun acceptAccount(attempt: Account, ticket: Any?, verified: AccountAuthority.Verified) {
        check(!testOnly && attempt === accountCheck && ticket === direct && ticket === attempt.ticket)
        accountCheck = null
        account = verified
        evidenceReady = true
        requested = true
    }

    private fun eligible(ticket: Any?, trust: ControllerTrust) =
        ticket != null && ticket === direct && requested && evidenceReady && trust.knownKey == null &&
            trust.certificate == null && !trust.direct

    fun comparison(ticket: Any?, trust: ControllerTrust): Comparison? {
        if (!compare || !eligible(ticket, trust)) return null
        return visible ?: Comparison(checkNotNull(proof).comparisonDigits()).also { visible = it }
    }

    fun confirmedKey(shown: Comparison, ticket: Any?, trust: ControllerTrust): String? =
        proof?.takeIf { compare && shown === visible && eligible(ticket, trust) && it.matchesCode(shown.digits) }?.pin

    fun directPin(code: String, ticket: Any?, trust: ControllerTrust): String? = proof?.takeIf {
        !compare && eligible(ticket, trust) && it.matchesCode(code)
    }?.pin

    fun bindDirect(grant: ControllerTrust) {
        check(direct != null && evidenceReady && requested && grant.direct && grant.pin == checkNotNull(proof).pin)
        check(grant.accountOwner == account?.fingerprint)
        check(grant.onPlayer == (direct is PlayerWindow && !hardware))
        visible = null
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
                if (directTicket is PlayerWindow) {
                    // Pin the verification method to the initial greeting.
                    // Android hardware verification cannot silently become a key-only check.
                    val android = args.has("directApproval")
                    if (testOnly || args.opt("appKey") !is String ||
                        args.length() != (if (android) 4 else 3) ||
                        android && args.opt("directApproval") != DirectApproval.VERSION)
                        return Refused(request, "APP_SETUP_REQUIRED")
                } else if (directTicket is AccountWindow) {
                    if (testOnly || args.opt("accountApproval") != AccountAuthority.VERSION || args.has("directApproval"))
                        return Refused(request, "ACCOUNT_SETUP_REQUIRED")
                } else if (args.opt("directApproval") != DirectApproval.VERSION || args.has("accountApproval"))
                    return Refused(request, "DIRECT_UNAVAILABLE")
                if (trust.knownKey != null || trust.certificate != null || trust.direct)
                    return Refused(request, "USE_CERTIFICATE_SETUP")
                if (directTicket is PlayerWindow && !directTicket.claim(args.has("directApproval")))
                    return Refused(request, "APP_SETUP_REQUIRED")
                direct = directTicket
            }
            if (trust.pin == null && args.has("accountApproval") && direct !is AccountWindow)
                return Refused(request, "ACCOUNT_SETUP_REQUIRED")
            proof = challenge
            certificate = trust.certificate
            return Greeting(request, JSONObject().put("maxMessage", Wire.MAX_MESSAGE)
                .put("pairingSecurity", "Authenticated bond, verified installation and local approval")
                .put("appCert", InstallationRequest.VERSION).put("needsCertificate", certificate == null && direct == null)
                .put("accountApproval", if (direct is AccountWindow) AccountAuthority.VERSION else null)
                .put("compareCode", if (compare) true else null)
                .put("directApproval", if (direct != null && (direct !is PlayerWindow || hardware) && direct !is AccountWindow) DirectApproval.VERSION else null)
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
            val window = direct as? AccountWindow
            if (args?.has("accountProof") == true && window == null)
                return Refused(request, "ACCOUNT_SETUP_REQUIRED")
            if (direct == null && evidence) return Refused(request, "APP_SETUP_REQUIRED")
            if (direct != null || directTicket != null) {
                if (direct == null || direct !== directTicket || trust.knownKey != null || trust.direct)
                    return Refused(request, "APP_SETUP_REQUIRED")
                if (direct is PlayerWindow && !hardware) {
                    // current.verify above checked the signature, nonce, request
                    // sequence and payload for this installation. No controller
                    // becomes trusted until the owner's live eight-digit check.
                    if (testOnly || args == null || !PlayerWindow.accepts(args))
                        return Refused(request, "APP_SETUP_REQUIRED")
                    evidenceReady = true
                    requested = true
                    return Enrollment(request)
                }
                if (args?.has("certificateProof") == true) return Refused(request, "DIRECT_UNAVAILABLE")
                if (window != null && (evidence || testOnly)) return Refused(request, "ACCOUNT_SETUP_REQUIRED")
                if (evidenceReady) return Enrollment(request)
                if (attempted) return Refused(request, "DIRECT_UNAVAILABLE")
                attempted = true
                if (window != null) {
                    if (args?.opt("accountProof") !is String) return Refused(request, "ACCOUNT_SETUP_REQUIRED")
                    return Account(request, current.accountBinding, window).also { accountCheck = it }
                }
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
