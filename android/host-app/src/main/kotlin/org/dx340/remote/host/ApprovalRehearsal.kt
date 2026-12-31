package org.dx340.remote.host

import org.dx340.remote.protocol.AppAuthentication
import org.dx340.remote.protocol.ApprovalTestProtocol
import org.dx340.remote.protocol.AuthorizationSession.Lease
import org.dx340.remote.protocol.DirectApproval
import org.dx340.remote.protocol.InstallationRequest
import org.json.JSONObject
import java.util.UUID

/**
 * A disposable enrollment inside an already authenticated controller connection.
 * Only the production lease can carry packets. The inner key never becomes a
 * controller. There is deliberately no reference to the live store, BLE,
 * authorization manager, command dispatcher or sources in this verifier.
 */
internal class ApprovalRehearsal(
    private val initial: Lease,
    private val original: ControllerTrust,
    permit: OwnerPin.Permit,
    private val elapsed: () -> Long,
    private val wall: () -> Long = System::currentTimeMillis,
    private val seal: (ByteArray) -> ByteArray = OwnerSecurity::mac
) {
    enum class Stage { OPEN, CHALLENGE, CHECKING, CODE, APPROVED, RECONNECT, DISCONNECTED, SIGNING, PASSED, ENDED }
    sealed interface Answer
    class Reply(val data: JSONObject) : Answer
    class Check(val attempt: AuthenticatedLink.Attest) : Answer

    private val ticket = UUID.randomUUID().toString()
    private val isolated = mutableMapOf<String, Any>()
    private val scope = "DAP-REHEARSAL-GRANT-1|$ticket|".toByteArray(Charsets.US_ASCII)
    private val window = PairingWindow<Lease>(elapsed)
    private var link: AuthenticatedLink? = null
    private var verifying: Check? = null
    private var returning: Lease? = null
    private var deadline = 0L
    private val address get() = initial.controller
    var stage = Stage.OPEN
        private set
    var incorrect = 0
        private set
    val hasTemporaryGrant get() = isolated.isNotEmpty()
    val remainingMs get() = if (terminal) 0L else (deadline - elapsed()).coerceAtLeast(0)
    val terminal get() = stage == Stage.PASSED || stage == Stage.ENDED

    init {
        check(original.pin != null)
        window.openTest(permit)
        deadline = elapsed() + window.remainingMs
    }

    // The same record encoding and verification as a direct approval, with
    // independent MAC purpose and storage. Re-read through a fresh verifier.
    private fun sandbox() = ControllerApprovalStore({ isolated.toMap() }, { changes ->
        require(changes.keys == setOf(address))
        changes.forEach { (key, value) ->
            if (value == null) isolated.remove(key) else isolated[key] = value
        }
        true
    }, wall, { bytes -> seal(scope + bytes) })

    fun matches(lease: Lease, trust: ControllerTrust): Boolean {
        if (remainingMs == 0L || lease.controller != address || original != trust || trust.pin == null) return false
        return when (stage) {
            Stage.DISCONNECTED -> lease !== initial
            Stage.SIGNING -> lease === returning
            else -> lease === initial
        }
    }

    fun lost(lease: Lease) {
        if (stage == Stage.RECONNECT && lease === initial && remainingMs > 0L) {
            link = null
            stage = Stage.DISCONNECTED
        } else close()
    }

    fun close() {
        window.close()
        isolated.clear()
        verifying = null
        returning = null
        link = null
        if (stage != Stage.PASSED) stage = Stage.ENDED
    }

    private fun response(status: String, challenge: String? = null) = Reply(JSONObject()
        .put("approvalTest", ApprovalTestProtocol.VERSION).put("ticket", ticket)
        .put("status", status).put("challenge", challenge).put("wrongRejected", incorrect > 0))

    private fun greet(lease: Lease, key: String, reconnect: Boolean): Reply {
        val trust = sandbox().trust(address)
        check(if (reconnect) trust.direct && trust.pin != null else trust.knownKey == null)
        val inner = AuthenticatedLink(testOnly = true)
        val hello = JSONObject().put("v", 1).put("id", "hello").put("type", "HELLO")
            .put("args", JSONObject().put("appAuth", AppAuthentication.VERSION)
                .put("appCert", InstallationRequest.VERSION).put("appKey", key)
                .put("directApproval", DirectApproval.VERSION))
        val greeting = inner.read(hello.toString().toByteArray(), ticket, trust, !reconnect,
            window.directTicket) as AuthenticatedLink.Greeting
        check(InstallationRequest.fingerprint(DirectApproval.decode(key, 91..91)) != original.pin)
        link = inner
        if (reconnect) returning = lease
        stage = if (reconnect) Stage.SIGNING else Stage.CHALLENGE
        return response(if (reconnect) "sign" else "challenge", greeting.data.getString("challenge"))
    }

    private fun authorize(args: JSONObject): AuthenticatedLink.Input {
        val body = ApprovalTestProtocol.decode(args.get("packet") as String)
        val message = checkNotNull(link).read(body, ticket, sandbox().trust(address),
            window.remainingMs > 0L, window.directTicket)
        val request = message.request
        check(request.length() == 5 && request.opt("type") == "AUTHORIZE" &&
            request.opt("hostEpoch") == ticket && request.opt("v") == 1)
        val payload = request.getJSONObject("args")
        if (stage == Stage.CHALLENGE) {
            check(payload.length() == 2 && payload.has("directProof") && payload.has("directChain"))
        } else check(payload.length() == 0)
        return message
    }

    fun receive(lease: Lease, trust: ControllerTrust, args: JSONObject): Answer {
        check(matches(lease, trust))
        check(args.opt("approvalTest") == ApprovalTestProtocol.VERSION)
        val step = args.get("step") as String
        if (step == "begin") {
            check(stage == Stage.OPEN && args.length() == 3)
            return greet(lease, args.get("key") as String, false)
        }
        check(args.opt("ticket") == ticket)
        if (step == "cancel") {
            check(args.length() == 3)
            close()
            return response("ended")
        }
        check(args.length() == 4)
        return when (step) {
            "prove" -> {
                check(stage == Stage.CHALLENGE)
                val attempt = authorize(args) as AuthenticatedLink.Attest
                stage = Stage.CHECKING
                Check(attempt).also { verifying = it }
            }
            "poll" -> {
                check(stage == Stage.CODE || stage == Stage.APPROVED)
                val message = authorize(args)
                if (stage == Stage.CODE) {
                    check(message is AuthenticatedLink.Enrollment)
                    response("code")
                } else {
                    check(message is AuthenticatedLink.Verified)
                    stage = Stage.RECONNECT
                    response("reconnect")
                }
            }
            "resume" -> {
                check(stage == Stage.DISCONNECTED)
                greet(lease, args.get("key") as String, true)
            }
            "finish" -> {
                check(stage == Stage.SIGNING && authorize(args) is AuthenticatedLink.Verified)
                stage = Stage.PASSED
                close()
                check(!hasTemporaryGrant)
                response("passed")
            }
            else -> error("INVALID_TEST_STEP")
        }
    }

    fun checked(lease: Lease, trust: ControllerTrust, request: Check, valid: Boolean): Reply {
        check(stage == Stage.CHECKING && verifying === request && matches(lease, trust))
        verifying = null
        if (!valid) {
            close()
            return response("unavailable")
        }
        checkNotNull(link).acceptAttestation(request.attempt, window.directTicket)
        check(window.request(lease, lease))
        stage = Stage.CODE
        return response("code")
    }

    fun approve(lease: Lease, trust: ControllerTrust, code: String): PairingWindow.Result {
        check(stage == Stage.CODE && matches(lease, trust) && code.matches(Regex("[0-9]{8}")))
        val current = checkNotNull(link)
        val store = sandbox()
        val key = current.directPin(code, window.directTicket, store.trust(address))
        val result = window.approve(checkNotNull(window.pending), lease, true, true, key != null) {
            current.bindDirect(store.approveDirect(address, checkNotNull(key)))
        }
        when (result) {
            PairingWindow.Result.APPROVED -> {
                stage = Stage.APPROVED
                deadline = elapsed() + ApprovalTestProtocol.RECONNECT_MS
            }
            PairingWindow.Result.WRONG_CODE -> incorrect++
            PairingWindow.Result.CLOSED, PairingWindow.Result.DENIED -> close()
        }
        return result
    }
}
