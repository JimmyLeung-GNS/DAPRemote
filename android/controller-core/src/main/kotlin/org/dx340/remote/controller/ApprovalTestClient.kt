package org.dx340.remote.controller

import org.dx340.remote.protocol.AppAuthentication
import org.dx340.remote.protocol.ApprovalTestProtocol
import org.json.JSONObject
import java.security.KeyPairGenerator
import java.security.spec.ECGenParameterSpec
import java.util.UUID

/**
 * Disposable identity inside an approved phone connection. No Context, file,
 * Keystore alias, player preference or method for signing playback commands.
 * Only the ordinary Remote session may transport these requests.
 */
class ApprovalTestClient(val address: String) {
    private enum class Phase { NEW, BEGIN, WITNESS, PROVE, CODE, RETURNING, RESUME, FINISH, DONE }
    sealed interface Action
    class Generate(val binding: ByteArray) : Action
    class Send(val args: JSONObject) : Action
    object Display : Action
    object Reconnect : Action
    class Passed(val wrongRejected: Boolean) : Action
    class Stopped(val unavailable: Boolean) : Action

    private var phase = Phase.NEW
    private var ticket: String? = null
    private var firstChallenge: String? = null
    private val keys = KeyPairGenerator.getInstance("EC").run {
        initialize(ECGenParameterSpec("secp256r1"))
        generateKeyPair()
    }
    private fun fresh() = AppAuthentication.Controller(keys.public, keys.private)
    private var auth = fresh()
    val returning get() = phase == Phase.RETURNING
    val code get() = if (phase == Phase.CODE) auth.verificationCode else null
    val step get() = when (phase) {
        Phase.CODE -> "code"
        Phase.RETURNING, Phase.RESUME, Phase.FINISH -> "reconnecting"
        Phase.DONE -> null
        else -> "checking"
    }

    private fun args(step: String) = JSONObject()
        .put("approvalTest", ApprovalTestProtocol.VERSION).put("step", step).put("ticket", ticket)

    private fun packet(step: String, evidence: JSONObject = JSONObject()): JSONObject {
        val message = JSONObject().put("v", 1).put("id", UUID.randomUUID().toString())
            .put("type", "AUTHORIZE").put("hostEpoch", checkNotNull(ticket)).put("args", evidence)
        return args(step).put("packet", ApprovalTestProtocol.encode(auth.sign(message.toString().toByteArray())))
    }

    fun begin(): JSONObject {
        check(phase == Phase.NEW)
        phase = Phase.BEGIN
        return args("begin").put("key", auth.encodedKey)
    }

    fun prove(evidence: JSONObject): JSONObject {
        check(phase == Phase.WITNESS && evidence.length() == 2 &&
            evidence.has("directChain") && evidence.has("directProof"))
        phase = Phase.PROVE
        return packet("prove", evidence)
    }

    fun poll(): JSONObject {
        check(phase == Phase.CODE)
        return packet("poll")
    }

    fun resume(player: String): JSONObject {
        check(returning && player == address)
        phase = Phase.RESUME
        return args("resume").put("key", auth.encodedKey)
    }

    fun cancel(): JSONObject? {
        phase = Phase.DONE
        return ticket?.let { args("cancel") }
    }

    fun received(data: JSONObject): Action {
        check(phase != Phase.DONE && data.opt("approvalTest") == ApprovalTestProtocol.VERSION)
        val status = data.get("status") as String
        if (status == "ended" || status == "unavailable") {
            phase = Phase.DONE
            return Stopped(status == "unavailable")
        }
        val id = data.get("ticket") as String
        if (phase == Phase.BEGIN) {
            check(status == "challenge" && UUID.fromString(id).toString() == id)
            ticket = id
            val challenge = data.get("challenge") as String
            auth.begin(AppAuthentication.VERSION, challenge)
            firstChallenge = challenge
            phase = Phase.WITNESS
            return Generate(auth.testBinding())
        }
        check(ticket == id)
        return when (status) {
            "code" -> {
                check(phase == Phase.PROVE || phase == Phase.CODE)
                phase = Phase.CODE
                Display
            }
            "reconnect" -> {
                check(phase == Phase.CODE)
                phase = Phase.RETURNING
                Reconnect
            }
            "sign" -> {
                check(phase == Phase.RESUME)
                val challenge = data.get("challenge") as String
                check(challenge != firstChallenge)
                auth = fresh().apply { begin(AppAuthentication.VERSION, challenge) }
                phase = Phase.FINISH
                Send(packet("finish"))
            }
            "passed" -> {
                check(phase == Phase.FINISH)
                phase = Phase.DONE
                Passed(data.opt("wrongRejected") == true)
            }
            else -> error("UNKNOWN_TEST_REPLY")
        }
    }
}
