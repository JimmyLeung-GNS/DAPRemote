package org.dx340.remote.host

import org.junit.Assert.*
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

class OwnerPinTest {
    private class FakeVault : OwnerPin.Vault {
        var record: ByteArray? = null
        var key = false
        var allowWrites = true
        var writes = 0
        var onWrite: () -> Unit = {}
        var onRead: () -> Unit = {}
        override fun read(): ByteArray? {
            onRead()
            return record?.clone()
        }
        override fun write(bytes: ByteArray) {
            onWrite()
            if (allowWrites) { record = bytes.clone(); writes++ }
        }
        override fun hasKey() = key
        override fun createKey() { check(!key); key = true }
        override fun cancelNewKey() { check(record == null); key = false }
        override fun mac(bytes: ByteArray) = Mac.getInstance("HmacSHA256").run {
            check(key)
            init(SecretKeySpec(ByteArray(32) { it.toByte() }, "HmacSHA256"))
            doFinal(bytes)
        }
    }

    private var up = 105_000L
    private var time = 1_800_000_000_000L
    private var boot = 7
    private val vault = FakeVault()
    private fun reopen() = OwnerPin(vault, { up }, { time }, { boot })
    private val pin = reopen()
    private val correct = "08367543" // Synthetic test value only.
    private fun create() = pin.create(correct.toCharArray(), correct.toCharArray())
    private fun checkPin(value: String = correct, use: OwnerPin.Use = OwnerPin.Use.DIRECT): OwnerPin.Result {
        val input = value.toCharArray()
        val result = reopen().verify(input, use)
        assertTrue(input.all { it == '\u0000' })
        return result
    }

    @Test fun retryCountdownIsReadOnlyAndSurvivesAnUpdate() {
        create()
        assertEquals(0L, pin.retryAfterMs())
        repeat(3) { checkPin("000000", OwnerPin.Use.PLAYER) }
        val before = vault.record!!.clone()
        val writes = vault.writes
        repeat(3) { assertEquals(60_000L, reopen().retryAfterMs()) }
        up += 12_345
        time += 10_000_000_000L
        assertEquals(47_655L, pin.retryAfterMs())
        assertEquals(47_655L, checkPin(use = OwnerPin.Use.PLAYER).waitMs)
        assertEquals(writes, vault.writes)
        assertArrayEquals(before, vault.record)
        up += 47_655
        assertEquals(0L, reopen().retryAfterMs())
        val window = PairingWindow<String> { up }
        window.openPlayer(checkNotNull(checkPin(use = OwnerPin.Use.PLAYER).permit))
        assertTrue(window.directTicket is PlayerWindow)
        assertEquals(60_000L, window.remainingMs)
        assertEquals(0L, pin.retryAfterMs())
    }

    @Test fun mismatchesAndUnsupportedCharactersDoNotCreateKeysAndInputsAreCleared() {
        for (bad in listOf("01234", "1234567890123", "12 3456", "+123456", "１２３４５６", "000001")) {
            val first = bad.toCharArray()
            val repeat = correct.toCharArray()
            assertThrows(IllegalArgumentException::class.java) { pin.create(first, repeat) }
            assertTrue(first.all { it == '\u0000' } && repeat.all { it == '\u0000' })
            assertFalse(pin.configured)
        }
        assertTrue(OwnerPin.valid("000999".toCharArray()))
        assertTrue(OwnerPin.valid("123456789012".toCharArray()))
    }

    @Test fun ownerSecretIsLocalAndPermitsAreOneUseShortLivedAndPurposeBound() {
        val first = correct.toCharArray()
        val repeat = first.clone()
        pin.create(first, repeat)
        assertTrue(first.all { it == '\u0000' } && repeat.all { it == '\u0000' })
        assertTrue(reopen().configured)
        assertFalse(vault.record!!.toString(Charsets.ISO_8859_1).contains(correct))
        assertThrows(IllegalStateException::class.java) { create() }
        val permit = checkPin().permit!!
        assertFalse(permit.take(OwnerPin.Use.TRUST_COMPUTER))
        assertFalse(permit.take(OwnerPin.Use.DIRECT))
        val short = checkPin().permit!!
        up += 30_000
        assertFalse(short.take(OwnerPin.Use.DIRECT))
        val valid = checkPin().permit!!
        assertTrue(valid.take(OwnerPin.Use.DIRECT))
        assertFalse(valid.take(OwnerPin.Use.DIRECT))
    }

    @Test fun delayPersistsAcrossProcessDeathRebootAndClockChangesAndResetsOnSuccess() {
        create()
        for (delay in listOf(0L, 0L, 60_000L, 300_000L, 900_000L, 3_600_000L, 3_600_000L)) {
            val failed = checkPin("000000")
            assertNull(failed.permit)
            assertEquals(delay, failed.waitMs)
            if (delay == 0L) continue
            val before = vault.writes
            time += 86_400_000
            assertEquals(delay, checkPin().waitMs)
            boot++
            up = 1
            assertEquals(delay - 1, checkPin().waitMs)
            up = delay - 1
            assertNull(checkPin().permit)
            assertEquals(before, vault.writes)
            up++
        }
        assertNotNull(checkPin().permit)
        assertEquals(0L, checkPin("000000").waitMs)
    }

    @Test fun onlyAnInterruptedFirstWriteWithoutAnyRecordCanRollBackTheNewKey() {
        vault.allowWrites = false
        assertThrows(IllegalStateException::class.java) { create() }
        assertFalse(pin.configured)
        vault.allowWrites = true
        create()
        assertNotNull(checkPin().permit)
        val expired = checkPin(use = OwnerPin.Use.CHANGE).permit!!
        up += 30_001
        assertThrows(IllegalStateException::class.java) {
            pin.change(expired, "001122".toCharArray(), "001122".toCharArray())
        }
        assertNotNull(checkPin().permit)
    }

    @Test fun damagedMissingOrUnwritableStateNeverAllowsAnUnlockOrReinitialization() {
        create()
        val original = vault.record!!.clone()
        vault.allowWrites = false
        assertThrows(IllegalStateException::class.java) { checkPin() }
        vault.allowWrites = true
        vault.record!![42] = (original[42].toInt() xor 1).toByte()
        assertThrows(IllegalStateException::class.java) { checkPin() }
        vault.record = null
        assertTrue(reopen().configured)
        assertThrows(IllegalStateException::class.java) { create() }
        vault.record = original
        vault.key = false
        assertTrue(reopen().configured)
        assertThrows(IllegalStateException::class.java) { checkPin() }
    }

    @Test fun aReconnectingPhoneCannotOpenTheFileDuringRetryReservation() {
        create()
        val writing = CountDownLatch(1)
        val release = CountDownLatch(1)
        val checking = CountDownLatch(1)
        val reading = CountDownLatch(1)
        val pool = Executors.newFixedThreadPool(2)
        vault.onWrite = {
            writing.countDown()
            check(release.await(10, TimeUnit.SECONDS))
        }
        try {
            val attempt = pool.submit<OwnerPin.Result> {
                pin.verify("111111".toCharArray(), OwnerPin.Use.DIRECT)
            }
            assertTrue(writing.await(10, TimeUnit.SECONDS))
            vault.onRead = { reading.countDown() }
            val reconnect = pool.submit<Boolean> {
                checking.countDown()
                pin.configured
            }
            assertTrue(checking.await(10, TimeUnit.SECONDS))
            assertFalse(reading.await(250, TimeUnit.MILLISECONDS))
            release.countDown()
            assertTrue(reconnect.get(10, TimeUnit.SECONDS))
            assertNull(attempt.get(10, TimeUnit.SECONDS).permit)
            assertEquals(2, vault.writes)
            checkPin("111111")
            assertEquals(60_000L, checkPin("111111").waitMs)
        } finally {
            release.countDown()
            pool.shutdownNow()
        }
    }

    @Test fun changingRequiresFreshCurrentPinAndKeepsTheDeviceMacKey() {
        create()
        val other = "000001112222"
        val mac = vault.mac("grant".toByteArray())
        assertThrows(IllegalStateException::class.java) {
            pin.change(checkPin().permit!!, other.toCharArray(), other.toCharArray())
        }
        val permission = checkPin(use = OwnerPin.Use.CHANGE).permit!!
        pin.change(permission, other.toCharArray(), other.toCharArray())
        assertThrows(IllegalStateException::class.java) {
            pin.change(permission, correct.toCharArray(), correct.toCharArray())
        }
        assertArrayEquals(mac, vault.mac("grant".toByteArray()))
        assertNull(checkPin().permit)
        assertNotNull(checkPin(other).permit)
    }

    @Test fun onlyTheSameLivePhoneCanConfirmOneForegroundSetup() {
        val consent = OwnerSetupConsent<Any> { up }
        val phone = Any()
        val other = Any()
        assertThrows(IllegalStateException::class.java) { consent.challenge(phone) }
        val first = consent.begin(phone)
        val nonce = consent.challenge(phone)
        assertThrows(IllegalStateException::class.java) { consent.confirm(other, nonce) }
        assertThrows(IllegalStateException::class.java) { consent.confirm(phone, nonce.reversed()) }
        assertFalse(consent.consume(first, phone))
        consent.confirm(phone, nonce)
        assertThrows(IllegalStateException::class.java) { consent.confirm(phone, nonce) }
        assertFalse(consent.consume(first, other))
        assertTrue(consent.consume(first, phone))
        assertFalse(consent.consume(first, phone))
        val second = consent.begin(phone)
        assertThrows(IllegalStateException::class.java) { consent.confirm(phone, nonce) }
        consent.cancel(first)
        consent.confirm(phone, consent.challenge(phone))
        consent.disconnected(phone)
        assertFalse(consent.consume(second, phone))
        val third = consent.begin(phone)
        consent.confirm(phone, consent.challenge(phone))
        up += 60_000
        assertFalse(consent.consume(third, phone))
        val fourth = consent.begin(phone)
        consent.cancel(fourth)
        assertFalse(consent.current(fourth, phone))
    }
}
