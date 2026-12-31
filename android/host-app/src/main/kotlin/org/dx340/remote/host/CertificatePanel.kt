package org.dx340.remote.host

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.text.InputFilter
import android.text.InputType
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import org.dx340.remote.protocol.InstallationCertificates
import java.io.ByteArrayOutputStream
import java.text.DateFormat
import java.util.Date

/** File transfers are local owner actions. No URI permission is retained.
 * A file returned by another app never establishes trust on its own. */
internal class CertificatePanel(
    private val activity: Activity,
    private val store: ControllerApprovalStore,
    saved: Bundle?,
    private val changed: () -> Unit,
    private val protectAuthority: (() -> Unit) -> Unit
) {
    private companion object {
        const val TRUST = 344
        const val EXPORT = 345
        const val IMPORT = 346
    }
    private var picker = saved?.getInt("certificatePicker") ?: 0
    private var subject = saved?.getString("certificateSubject")
    private var transferring = false
    private var last: List<Any?>? = null
    val busy get() = picker != 0 || transferring
    val view = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }

    fun save(state: Bundle) {
        state.putInt("certificatePicker", picker)
        state.putString("certificateSubject", subject)
    }

    private fun note(message: String) = Toast.makeText(activity, message, Toast.LENGTH_LONG).show()
    private fun caption(message: String) {
        view.addView(TextView(activity).apply { text = message; textSize = 16f; useCompanionPrimaryText() })
    }

    private fun secureButton(label: String) =
        object : Button(activity) {
            override fun onFilterTouchEventForSecurity(event: MotionEvent): Boolean =
                super.onFilterTouchEventForSecurity(event) &&
                    event.flags and MotionEvent.FLAG_WINDOW_IS_PARTIALLY_OBSCURED == 0
        }.apply {
            filterTouchesWhenObscured = true
            text = label
            isAllCaps = false
            minHeight = (48 * resources.displayMetrics.density).toInt()
        }

    private fun action(label: String, click: () -> Unit) {
        view.addView(secureButton(label).apply { setOnClickListener { if (!busy) click() } })
    }

    fun render(advanced: Boolean, running: Boolean, pairing: Boolean) {
        val root = store.authority()
        val pending = store.pending()?.request?.subject
        val state = listOf(advanced, running, pairing, store.hasAuthority, root?.fingerprint, store.ready(),
            store.hasRequest, pending, store.hasComputerRecords, transferring)
        if (state == last) return
        last = state
        view.removeAllViews()
        if (transferring) {
            caption("Checking the local file…")
            return
        }
        if (!store.hasAuthority) {
            caption("Computer backup option · Copy dap-authority.cer to the player by USB. Keep the private key on your computer.")
            action("Import trusted computer") { choose(TRUST, null) }
            return
        }
        if (advanced && root != null) {
            val expiry = DateFormat.getDateInstance().format(Date(root.expiresAt))
            caption("Trusted computer · " + root.displayID.chunked(4).joinToString(" ") + "\nValid until " + expiry)
        }
        if (!pairing && store.hasRequest) {
            if (pending != null && store.ready()) {
                caption("Save this request locally and take it to your computer over USB. Read the installation ID from Remote when signing. Copy the signed .cer file back here.")
                action("Save certificate request") { choose(EXPORT, pending) }
                action("Import installation certificate") { choose(IMPORT, pending) }
            } else caption("This request is unavailable. Check the date or discard it and start setup again.")
            action("Discard request") {
                AlertDialog.Builder(activity).setTitle("Discard certificate request?")
                    .setMessage("Any certificate issued for this request will no longer work.")
                    .setNegativeButton(android.R.string.cancel, null)
                    .setPositiveButton("Discard") { _, _ ->
                        runCatching { HostService.removalSaved(activity, store.discardRequest(pending)) }
                            .onFailure { note("The request changed. Check it again.") }
                        changed()
                    }.show()
            }
        }
        if (advanced || !store.ready()) {
            if (running || store.hasComputerRecords || store.hasRequest) {
                caption("To change the trusted computer, stop phone control, discard any request and revoke certificate and older entries under Controller access. Keep direct approvals.")
            } else action("Forget trusted computer") {
                val expected = root?.fingerprint
                AlertDialog.Builder(activity).setTitle("Forget this computer?")
                    .setMessage("You will need to verify a computer again for certificate setup. Direct approvals stay in place.")
                    .setNegativeButton(android.R.string.cancel, null)
                    .setPositiveButton("Forget") { _, _ ->
                        protectAuthority {
                            runCatching {
                                check(HostService.instance == null && store.authority()?.fingerprint == expected)
                                HostService.removalSaved(activity, store.removeComputer())
                            }.onFailure { note("Stop phone control and remove certificate entries and requests first.") }
                            changed()
                        }
                    }.show()
            }
        }
    }

    private fun choose(operation: Int, pending: String?) {
        val intent = if (operation == EXPORT) Intent(Intent.ACTION_CREATE_DOCUMENT)
            .setType("application/json").putExtra(Intent.EXTRA_TITLE, "dap-installation-request.json")
        else Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*")
        intent.addCategory(Intent.CATEGORY_OPENABLE).putExtra(Intent.EXTRA_LOCAL_ONLY, true)
        subject = pending
        picker = operation
        try {
            activity.startActivityForResult(intent, operation)
        } catch (_: Exception) {
            picker = 0
            subject = null
            note("Couldn’t open the system file picker. Choose local storage on this player.")
        }
    }

    private fun read(uri: Uri): ByteArray {
        val output = ByteArrayOutputStream()
        val buffer = ByteArray(1024)
        requireNotNull(activity.contentResolver.openInputStream(uri)).use { stream ->
            while (true) {
                val n = stream.read(buffer)
                if (n == -1) break
                require(n > 0 && output.size() + n <= InstallationCertificates.MAX_BYTES)
                output.write(buffer, 0, n)
            }
        }
        return output.toByteArray()
    }

    fun result(operation: Int, code: Int, intent: Intent?) {
        if (operation !in TRUST..IMPORT || operation != picker) return
        val expected = subject
        picker = 0
        subject = null
        if (code != Activity.RESULT_OK) return
        val uri = intent?.data?.takeIf { it.scheme == "content" }
        if (uri == null) { note("Choose a local file on this player."); return }
        val export = if (operation == EXPORT) runCatching {
            store.exportRequest(checkNotNull(expected))
        }.getOrElse { note("The request changed. Save a new copy."); return } else null
        transferring = true
        changed()
        // Never wait on a document provider on the BLE / activity thread.
        Thread({
            val result = runCatching {
                if (export != null) {
                    checkNotNull(activity.contentResolver.openOutputStream(uri, "wt")).use { it.write(export) }
                    null
                } else read(uri).also { if (operation == TRUST) InstallationCertificates.Authority.parse(it) }
            }
            activity.runOnUiThread {
                if (activity.isDestroyed || activity.isFinishing) return@runOnUiThread
                transferring = false
                try {
                    val bytes = result.getOrThrow()
                    when (operation) {
                        TRUST -> verifyComputer(checkNotNull(bytes))
                        EXPORT -> note("Request saved. Sign it on your trusted computer.")
                        IMPORT -> {
                            store.install(checkNotNull(bytes), checkNotNull(expected))
                            note("Certificate accepted. Reopen phone setup for the 8-digit approval.")
                        }
                    }
                } catch (_: Exception) {
                    note(when (operation) {
                        EXPORT -> "Couldn’t save the request. Choose a local folder."
                        TRUST -> "Choose the public dap-authority.cer created on your computer."
                        else -> "Certificate rejected. Check the date, trusted computer and current request."
                    })
                }
                changed()
            }
        }, "LocalCertificateFile").start()
    }

    private fun verifyComputer(bytes: ByteArray) {
        val entry = EditText(activity).apply {
            hint = "32 characters, 0–9 and A–F"
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            filters = arrayOf(InputFilter.AllCaps(), InputFilter.LengthFilter(48))
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
            imeOptions = EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
            isSaveEnabled = false
            filterTouchesWhenObscured = true
        }
        val confirm = secureButton("Trust computer")
        val fields = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            addView(entry)
            addView(confirm)
        }
        val dialog = AlertDialog.Builder(activity).setTitle("Verify trusted computer")
            .setMessage("Enter the computer ID shown by the signing tool on your own computer. Never take it from a file or another person.")
            .setView(fields).setNegativeButton(android.R.string.cancel, null).create()
        dialog.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        dialog.show()
        confirm.setOnClickListener {
            val id = entry.text.toString()
            // Verify the PIN at the final change, not before an open-ended ID prompt.
            protectAuthority {
                if (dialog.isShowing) try {
                    store.trustComputer(bytes, id)
                    dialog.dismiss()
                    changed()
                } catch (error: Exception) {
                    entry.error = when (error.message) {
                        "COMPUTER_ID_MISMATCH" -> "Computer ID didn’t match. Verify the file and all 32 characters."
                        "CERTIFICATE_TIME" -> "Check the date on both devices and the certificate expiry."
                        else -> "Couldn’t save trust. Check storage and try again."
                    }
                }
            }
        }
    }
}
