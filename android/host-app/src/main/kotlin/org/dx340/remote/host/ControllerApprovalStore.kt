package org.dx340.remote.host

import android.content.Context
import org.dx340.remote.protocol.InstallationCertificates
import org.dx340.remote.protocol.InstallationRequest
import org.dx340.remote.protocol.DirectApproval
import org.dx340.remote.protocol.PeerAdmission
import org.json.JSONObject
import java.util.Base64

/** Legacy addresses and bare keys grant nothing. The credential token identifies
 * one exact verified certificate or one locally sealed direct approval. */
internal data class ControllerTrust(val knownKey: String? = null, val certificate: String? = null,
                                    val approved: Boolean = false, val expiresAt: Long? = null,
                                    val onPlayer: Boolean = false, val direct: Boolean = false, val accountOwner: String? = null) {
    val pin get() = knownKey?.takeIf { approved && certificate != null }
    val computerApproved get() = !direct && pin != null
}

internal class PendingInstallation(val address: String, val request: InstallationRequest) {
    fun export(authority: String): ByteArray = JSONObject()
        .put("format", InstallationRequest.VERSION).put("authority", authority)
        .put("appKey", request.appKey).put("challenge", request.challenge)
        .put("proof", request.signature).toString().toByteArray()
}

/** Main-thread store. All changes to a certificate and its grant are one durable edit.
 * Only cache the results of checking immutable bytes. Recheck time and storage on every use. */
class ControllerApprovalStore internal constructor(
    private val read: () -> Map<String, *>,
    private val commit: (Map<String, Any?>) -> Boolean,
    private val now: () -> Long = System::currentTimeMillis,
    private val localSeal: (ByteArray) -> ByteArray = OwnerSecurity::mac
) {
    constructor(context: Context, preferencesName: String = "controllers") :
        this(context, preferencesName, System::currentTimeMillis)

    internal constructor(context: Context, preferencesName: String, now: () -> Long) : this(
        { context.getSharedPreferences(preferencesName, Context.MODE_PRIVATE).all },
        { changes ->
            val editor = context.getSharedPreferences(preferencesName, Context.MODE_PRIVATE).edit()
            changes.forEach { (name, value) ->
                when (value) {
                    null -> editor.remove(name)
                    is String -> editor.putString(name, value)
                    is Boolean -> editor.putBoolean(name, value)
                    else -> error("APPROVAL_SAVE_FAILED")
                }
            }
            editor.commit()
        }, now
    )

    enum class Removal { UNCHANGED, REMOVED, FAILED }

    private companion object {
        const val DIRECT_LIFETIME = 1825L * 86_400_000L
        val random = java.security.SecureRandom()
        const val AUTHORITY = "installation-authority"
        const val REQUEST = "pending-installation"
        val addressPattern = Regex("([0-9A-F]{2}:){5}[0-9A-F]{2}")
        val fingerprint = Regex("[0-9a-f]{64}")
        val decoder = Base64.getDecoder()
        val encoder = Base64.getEncoder()
    }
    private var rootCache: Pair<String, InstallationCertificates.Authority>? = null
    private var requestCache: Pair<String, PendingInstallation>? = null
    private data class Checked(val root: String, val raw: String, val token: String,
                               val leaf: InstallationCertificates.Installation)
    private val checked = mutableMapOf<String, Checked>()
    private val directChecks = mutableMapOf<String, String>()

    val hasAuthority get() = read().containsKey(AUTHORITY)
    val hasRequest get() = read().containsKey(REQUEST)
    val hasComputerRecords get() = identities().any { !trust(it).direct }
    internal fun authority(): InstallationCertificates.Authority? {
        val raw = read()[AUTHORITY] as? String ?: return null
        rootCache?.takeIf { it.first == raw }?.let { return it.second }
        return runCatching { InstallationCertificates.Authority.parse(decoder.decode(raw)) }
            .getOrNull()?.also { rootCache = raw to it }
    }
    fun ready() = authority()?.validAt(now()) == true
    fun trustComputer(der: ByteArray, computerID: String) {
        check(!hasAuthority && !hasRequest) { "AUTHORITY_ALREADY_SET" }
        val root = InstallationCertificates.Authority.parse(der)
        check(root.validAt(now())) { "CERTIFICATE_TIME" }
        check(computerID.replace(" ", "").replace("-", "").uppercase() == root.displayID) { "COMPUTER_ID_MISMATCH" }
        save(mapOf(AUTHORITY to encoder.encodeToString(der)))
    }

    fun removeComputer(): Removal {
        check(!hasComputerRecords && !hasRequest) { "REMOVE_CONTROLLERS_FIRST" }
        return remove(setOf(AUTHORITY).intersect(read().keys))
    }

    fun identities(): Set<String> = read().keys.filter(addressPattern::matches).toSet()
    fun hasApproved() = identities().any { pin(it) != null }
    fun pin(address: String): String? = trust(address).pin

    internal fun trust(address: String): ControllerTrust {
        val raw = read()[address] as? String ?: return ControllerTrust()
        if (fingerprint.matches(raw)) return ControllerTrust(raw)
        val parts = raw.split('|', limit = 5)
        if (parts.first() == PlayerWindow.VERSION || parts.first() == DirectApproval.VERSION || parts.first() == AccountAuthority.VERSION)
            return localTrust(address, raw, parts)
        if (parts.size != 5 || parts[0] != InstallationRequest.VERSION || !fingerprint.matches(parts[1]))
            return ControllerTrust()
        val known = ControllerTrust(parts[1])
        val root = authority() ?: return known
        val time = now()
        if (!root.validAt(time)) return known
        val current = checked[address]?.takeIf { it.raw == raw && it.root == root.fingerprint } ?: runCatching {
            val bytes = decoder.decode(parts[4])
            val leaf = root.verify(bytes, parts[2], parts[1], time)
            Checked(root.fingerprint, raw, InstallationRequest.fingerprint(bytes), leaf)
        }.getOrNull()?.also { checked[address] = it } ?: return known
        if (!current.leaf.validAt(time)) return known
        return ControllerTrust(current.leaf.pin, current.token, parts[3] == "approved", current.leaf.expiresAt)
    }

    private fun localTag(address: String, body: String) =
        localSeal("DAP-OWNER-GRANT-1|$address|$body".toByteArray(Charsets.US_ASCII))

    private fun localTrust(address: String, raw: String, parts: List<String>): ControllerTrust {
        val key = parts.getOrNull(1)?.takeIf(fingerprint::matches)
        val unknown = ControllerTrust(key, direct = true)
        if (key == null || parts.size != 5 || !addressPattern.matches(address)) return unknown
        val created = parts[2].toLongOrNull() ?: return unknown
        val expires = created + DIRECT_LIFETIME
        if (created <= 0 || now() !in created until expires) return unknown
        val owner = if (parts[0] == AccountAuthority.VERSION)
            parts[3].substringAfter('.', "").takeIf(fingerprint::matches) ?: return unknown else null
        return runCatching {
            if (directChecks[address] != raw) {
                DirectApproval.decode(if (owner == null) parts[3] else parts[3].substringBefore('.'), 16..16)
                val tag = DirectApproval.decode(parts[4], 32..32)
                check(java.security.MessageDigest.isEqual(tag, localTag(address, raw.substringBeforeLast('|'))))
                directChecks[address] = raw
            }
            ControllerTrust(key, InstallationRequest.fingerprint(raw.toByteArray()), true, expires, onPlayer = parts[0] == PlayerWindow.VERSION, direct = true, accountOwner = owner)
        }.getOrDefault(unknown)
    }

    /** Called solely from the live local approval window after PIN, proof and code.
     * No active or waiting certificate can be replaced by this operation. */
    internal fun accountMatches(owner: AccountAuthority.Verified): Boolean {
        if (!owner.current(now()) || !fingerprint.matches(owner.fingerprint)) return false
        // A different sign-in cannot silently replace any existing account grant.
        val records = read()
        return identities().all { address ->
            val raw = records[address] as? String
            raw?.startsWith(AccountAuthority.VERSION + "|") != true ||
                trust(address).accountOwner == owner.fingerprint
        }
    }

    internal fun approveDirect(address: String, key: String, account: AccountAuthority.Verified? = null,
                               player: PlayerWindow? = null): ControllerTrust {
        check(player == null || account == null)
        check(account == null || accountMatches(account)) { "ACCOUNT_MISMATCH" }
        require(addressPattern.matches(address) && fingerprint.matches(key))
        check(!hasRequest) { "CERTIFICATE_REQUEST_BUSY" }
        val existing = read()[address]
        check(existing == null || existing is Boolean) { "REVOKE_FIRST" }
        check(existing != null || identities().size < PeerAdmission.MAX_CONTROLLERS) { "CONTROLLER_LIMIT" }
        val time = now()
        check(time > 0 && time <= Long.MAX_VALUE - DIRECT_LIFETIME)
        val unique = ByteArray(16).also(random::nextBytes)
        val type = when {
            player != null -> PlayerWindow.VERSION
            account != null -> AccountAuthority.VERSION
            else -> DirectApproval.VERSION
        }
        val tagInput = encoder.encodeToString(unique) + (account?.let { "." + it.fingerprint } ?: "")
        val body = listOf(type, key, time.toString(), tagInput).joinToString("|")
        val tag = localTag(address, body)
        check(tag.size == 32)
        val raw = body + "|" + encoder.encodeToString(tag)
        save(mapOf(address to raw))
        return ControllerTrust(key, InstallationRequest.fingerprint(raw.toByteArray()), true,
            time + DIRECT_LIFETIME, onPlayer = player != null, direct = true, accountOwner = account?.fingerprint)
    }

    internal fun pending(): PendingInstallation? {
        val raw = read()[REQUEST] as? String ?: return null
        requestCache?.takeIf { it.first == raw }?.let { return it.second }
        return runCatching {
            val parts = raw.split('|', limit = 4)
            require(parts.size == 4 && addressPattern.matches(parts[0]))
            PendingInstallation(parts[0], InstallationRequest.verify(parts[1], parts[2], parts[3]))
        }.getOrNull()?.also { requestCache = raw to it }
    }

    internal fun request(address: String, proof: InstallationRequest) {
        require(addressPattern.matches(address)) { "INVALID_CONTROLLER" }
        check(ready()) { "AUTHORITY_REQUIRED" }
        val state = trust(address)
        check(state.knownKey == null || state.knownKey == proof.pin) { "APP_KEY_CHANGED" }
        check(state.certificate == null) { "ALREADY_CERTIFIED" }
        val ids = identities()
        check(address in ids || ids.size < PeerAdmission.MAX_CONTROLLERS) { "CONTROLLER_LIMIT" }
        if (hasRequest) {
            val previous = pending()
            check(previous?.address == address && previous.request.pin == proof.pin) { "CERTIFICATE_REQUEST_BUSY" }
            return // A repeated connection must not invalidate the file already being signed.
        }
        save(mapOf(REQUEST to listOf(address, proof.appKey, proof.challenge, proof.signature).joinToString("|")))
    }

    fun exportRequest(subject: String): ByteArray {
        val request = checkNotNull(pending())
        check(request.request.subject == subject && ready()) { "STALE_REQUEST" }
        return request.export(checkNotNull(authority()).fingerprint)
    }

    fun install(der: ByteArray, expectedSubject: String) {
        val pending = checkNotNull(pending()) { "STALE_REQUEST" }
        val proof = pending.request
        check(proof.subject == expectedSubject) { "STALE_REQUEST" }
        val state = trust(pending.address)
        check(state.certificate == null && (state.knownKey == null || state.knownKey == proof.pin)) { "APP_KEY_CHANGED" }
        val ids = identities()
        check(pending.address in ids || ids.size < PeerAdmission.MAX_CONTROLLERS) { "CONTROLLER_LIMIT" }
        checkNotNull(authority()).verify(der, proof.subject, proof.pin, now())
        val value = listOf(InstallationRequest.VERSION, proof.pin, proof.subject, "waiting",
            encoder.encodeToString(der)).joinToString("|")
        save(mapOf(pending.address to value, REQUEST to null))
    }

    fun approve(address: String, pin: String) {
        require(addressPattern.matches(address)) { "INVALID_CONTROLLER" }
        require(fingerprint.matches(pin)) { "INVALID_APP_KEY" }
        val state = trust(address)
        check(state.certificate != null) { "CERTIFICATE_REQUIRED" }
        check(state.knownKey == pin) { "APP_KEY_CHANGED" }
        if (state.approved) return
        val value = (read()[address] as String).split('|', limit = 5).toMutableList()
        check(value[3] == "waiting") { "CERTIFICATE_REQUIRED" }
        value[3] = "approved"
        save(mapOf(address to value.joinToString("|")))
    }

    private fun save(changes: Map<String, String?>) {
        val before = read()
        if (!commit(changes)) {
            // SharedPreferences.commit can update RAM even on a failed write.
            // Never let a failed approval leave newly active trust in memory.
            // Do not turn a failed migration into the loss of a legacy Boolean.
            commit(changes.keys.associateWith { before[it] })
            error("APPROVAL_SAVE_FAILED")
        }
    }
    private fun remove(ids: Set<String>): Removal {
        if (ids.isEmpty()) return Removal.UNCHANGED
        checked.clear()
        directChecks.clear()
        rootCache = null
        requestCache = null
        return if (commit(ids.associateWith { null })) Removal.REMOVED else Removal.FAILED
    }
    fun discardRequest(expectedSubject: String?): Removal {
        check(pending()?.request?.subject == expectedSubject) { "STALE_REQUEST" }
        return remove(setOf(REQUEST).intersect(read().keys))
    }
    fun revoke(address: String): Removal {
        require(addressPattern.matches(address)) { "INVALID_CONTROLLER" }
        val targets = identities().intersect(setOf(address)).toMutableSet()
        if (pending()?.address == address) targets.add(REQUEST)
        return remove(targets)
    }
    fun retainBonded(bonded: Set<String>?): Removal {
        if (bonded == null) return Removal.UNCHANGED
        val targets = (identities() - bonded).toMutableSet()
        if (hasRequest && pending()?.address !in bonded) targets.add(REQUEST)
        return remove(targets)
    }
    fun revokeAll(): Removal = remove(identities() + setOf(REQUEST).intersect(read().keys))
}
