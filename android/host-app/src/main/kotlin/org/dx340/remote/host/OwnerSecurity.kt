package org.dx340.remote.host

import android.content.Context
import android.os.SystemClock
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import java.io.File
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey

/** The player generates its own non-exportable MAC key. There is no copy
 * of the Windows issuer or of its backup passphrase on the player. */
internal object OwnerSecurity {
    private const val KEY = "dap.companion.owner.v1"
    val worker = Executors.newSingleThreadExecutor()
    private var instance: OwnerPin? = null

    @Synchronized fun pin(context: Context): OwnerPin {
        val app = context.applicationContext
        return instance ?: OwnerPin(Storage(app), SystemClock::elapsedRealtime, System::currentTimeMillis) {
            Settings.Global.getInt(app.contentResolver, Settings.Global.BOOT_COUNT, -1)
        }.also { instance = it }
    }

    private fun keys() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    fun mac(data: ByteArray): ByteArray = Mac.getInstance("HmacSHA256").run {
        init(checkNotNull(keys().getKey(KEY, null) as? SecretKey))
        doFinal(data)
    }

    private class Storage(context: Context) : OwnerPin.Vault {
        private val file = AtomicFile(File(context.noBackupFilesDir, "owner-pin-v1"))
        override fun hasKey() = keys().containsAlias(KEY)
        override fun createKey() {
            check(!hasKey())
            val spec = KeyGenParameterSpec.Builder(KEY, KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY)
                .setDigests(KeyProperties.DIGEST_SHA256).setKeySize(256).build()
            KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, "AndroidKeyStore").run {
                init(spec)
                generateKey()
            }
        }

        override fun cancelNewKey() {
            check(read() == null)
            keys().deleteEntry(KEY)
        }

        override fun read(): ByteArray? = try {
            file.openRead().use {
                check(it.available() in 1..256)
                it.readBytes()
            }
        } catch (_: java.io.FileNotFoundException) {
            check(!file.baseFile.exists())
            null
        }

        override fun write(bytes: ByteArray) {
            val stream = file.startWrite()
            try {
                stream.write(bytes)
                file.finishWrite(stream)
            } catch (e: Exception) {
                file.failWrite(stream)
                throw e
            }
        }

        override fun mac(bytes: ByteArray) = OwnerSecurity.mac(bytes)
    }
}
