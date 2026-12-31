package org.dx340.remote.dx340_phone

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import io.flutter.plugin.common.MethodChannel

/** A browser can return only to a live user-initiated flow. Neither a cold start
 * nor a forged deep link can start Flutter or open a Bluetooth connection. */
class AccountCallbackActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent.action == Intent.ACTION_VIEW) intent.data?.let(AccountBrowser::receive)
        finish()
    }
}

internal object AccountBrowser {
    private var reply: MethodChannel.Result? = null
    private var state: String? = null
    val busy get() = reply != null

    fun launch(activity: Activity, text: String, result: MethodChannel.Result) {
        val uri = Uri.parse(text)
        val expected = uri.getQueryParameter("state")
        if (busy || text.length > 4096 || uri.scheme != "https" || uri.host.isNullOrEmpty() ||
            uri.userInfo != null || uri.fragment != null || uri.path != "/authorize" ||
            expected?.matches(Regex("[A-Za-z0-9_-]{43}")) != true) {
            result.error("SIGN_IN", "Close the other sign-in first.", null)
            return
        }
        reply = result
        state = expected
        try {
            activity.startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
        } catch (_: Exception) {
            reply = null
            state = null
            result.error("SIGN_IN", "Open your browser and try again.", null)
        }
    }

    fun receive(uri: Uri) {
        if (!busy || uri.toString().length > 4096 || uri.scheme != "org.dx340.remote.account" ||
            uri.encodedAuthority != "signin" || uri.encodedPath != "/complete" || uri.fragment != null ||
            uri.getQueryParameters("state").singleOrNull() != state) return
        finish(uri.toString())
    }

    fun cancel() = finish(null)

    private fun finish(callback: String?) {
        val pending = reply
        state = null
        reply = null
        pending?.success(callback)
    }
}
