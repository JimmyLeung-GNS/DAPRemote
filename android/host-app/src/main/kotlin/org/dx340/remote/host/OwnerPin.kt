package org.dx340.remote.host

import java.nio.ByteBuffer
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

/** Local only. No PIN, password-derived bytes or unlock state goes into BLE,
 * saved instance state, a log, a backup, or a service Intent. */
internal class OwnerPin(
    private val vault: Vault,
    private val elapsed: () -> Long,
    private val wall: () -> Long,
    private val boot: () -> Int
) {
    interface Vault {
        fun read(): ByteArray?
        fun write(bytes: ByteArray)
        fun hasKey(): Boolean
        fun createKey()
        fun cancelNewKey()
        fun mac(bytes: ByteArray): ByteArray
    }

    enum class Use { PLAYER, ACCOUNT, DIRECT, CHANGE, TRUST_COMPUTER, APPROVAL_TEST }
    class Permit internal constructor(private val use: Use, private val deadline: Long, private val clock: () -> Long) {
        private var spent = false
        @Synchronized fun take(expected: Use): Boolean {
            if (spent) return false
            spent = true
            return use == expected && deadline - clock() in 1L..30_000L
        }
    }
    class Result(val permit: Permit? = null, val waitMs: Long = 0)
    private class State(val salt: ByteArray, val check: ByteArray, val mistakes: Int = 0,
                        val bootNumber: Int = 0, val uptime: Long = 0, val time: Long = 0)
    companion object {
        private const val MAGIC = 0x444f5031
        private const val LENGTH = 4 + 16 + 32 + 4 + 4 + 8 + 8
        private const val ROUNDS = 600_000
        private val random = SecureRandom()
        fun valid(pin: CharArray) = pin.size in 6..12 && pin.all { it in '0'..'9' }
        private fun delay(attempts: Int): Long = when (attempts) {
            0, 1, 2 -> 0L
            3 -> 60_000L
            4 -> 300_000L
            5 -> 900_000L
            else -> 3_600_000L
        }
    }

    // The UI and a reconnect can ask while a worker is persisting a retry.
    // AtomicFile requires exclusive access even for openRead. Keep the file
    // lock separate from the longer PIN derivation. An orphaned key still
    // prevents the player from treating an existing owner as a first run.
    val configured: Boolean get() = synchronized(vault) {
        vault.read() != null || vault.hasKey()
    }

    private fun derive(pin: CharArray, salt: ByteArray): ByteArray {
        require(valid(pin))
        val spec = PBEKeySpec(pin, salt, ROUNDS, 256)
        try {
            val result = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
            try {
                return vault.mac("DAP-OWNER-VERIFY-1".toByteArray() + salt + result)
            } finally { result.fill(0) }
        } finally { spec.clearPassword() }
    }

    private fun seal(data: ByteArray) = vault.mac("DAP-OWNER-STATE-1".toByteArray() + data)

    private fun load(): State {
        val bytes = synchronized(vault) { checkNotNull(vault.read()) }
        check(bytes.size == LENGTH + 32)
        val body = bytes.copyOf(LENGTH)
        check(MessageDigest.isEqual(seal(body), bytes.copyOfRange(LENGTH, bytes.size)))
        val buf = ByteBuffer.wrap(body)
        check(buf.int == MAGIC)
        val salt = ByteArray(16).also { buf.get(it) }
        val check = ByteArray(32).also { buf.get(it) }
        val mistakes = buf.int
        check(mistakes in 0..6)
        return State(salt, check, mistakes, buf.int, buf.long, buf.long)
    }

    private fun store(state: State) {
        val body = ByteBuffer.allocate(LENGTH).putInt(MAGIC).put(state.salt).put(state.check)
            .putInt(state.mistakes).putInt(state.bootNumber).putLong(state.uptime).putLong(state.time).array()
        val bytes = body + seal(body)
        synchronized(vault) {
            vault.write(bytes)
            check(bytes.contentEquals(vault.read()))
        }
    }

    @Synchronized fun create(pin: CharArray, confirm: CharArray) {
        try {
            require(valid(pin) && pin.contentEquals(confirm))
            val salt = ByteArray(16).also(random::nextBytes)
            synchronized(vault) {
                check(!configured)
                vault.createKey()
            }
            try {
                store(State(salt, derive(pin, salt)))
            } catch (failure: Exception) {
                // Only the key created by this invocation can be rolled back.
                // Existing or ambiguous records must always fail closed.
                runCatching { synchronized(vault) { if (vault.read() == null) vault.cancelNewKey() } }
                throw failure
            }
        } finally { pin.fill('\u0000'); confirm.fill('\u0000') }
    }

    @Synchronized fun change(permit: Permit, pin: CharArray, confirm: CharArray) {
        try {
            check(permit.take(Use.CHANGE)) { "PIN_CHANGE_EXPIRED" }
            require(valid(pin) && pin.contentEquals(confirm))
            load()
            val salt = ByteArray(16).also(random::nextBytes)
            store(State(salt, derive(pin, salt)))
        } finally { pin.fill('\u0000'); confirm.fill('\u0000') }
    }

    private fun retryAfter(old: State, count: Int, up: Long, time: Long): Long {
        // A reboot cannot turn a manual clock change into a free retry.
        // Wait out any active penalty against uptime on the new boot.
        val since = when {
            count < 0 || old.bootNumber < 0 -> minOf(time - old.time, if (up >= old.uptime) up - old.uptime else up)
            count == old.bootNumber -> up - old.uptime
            else -> up
        }
        return (delay(old.mistakes) - since.coerceAtLeast(0)).coerceAtLeast(0)
    }

    // Read only. Rendering the remaining wait never consumes a trial.
    @Synchronized fun retryAfterMs(): Long = retryAfter(load(), boot(), elapsed(), wall())

    @Synchronized fun verify(pin: CharArray, use: Use): Result {
        try {
            val old = load()
            val count = boot()
            val up = elapsed()
            val time = wall()
            val wait = retryAfter(old, count, up, time)
            if (wait > 0L) return Result(waitMs = wait)
            if (!valid(pin)) return Result()
            // Reserve this attempt durably before comparison. Killing the app
            // mid-check must not recover attempts or leave a reusable unlock.
            val attempts = minOf(6, old.mistakes + 1)
            store(State(old.salt, old.check, attempts, count, up, time))
            if (!MessageDigest.isEqual(derive(pin, old.salt), old.check)) return Result(waitMs = delay(attempts))
            store(State(old.salt, old.check))
            return Result(Permit(use, elapsed() + 30_000, elapsed))
        } finally { pin.fill('\u0000') }
    }
}
