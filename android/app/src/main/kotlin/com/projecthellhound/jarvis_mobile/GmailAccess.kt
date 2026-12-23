package com.projecthellhound.jarvis_mobile

import android.app.Activity
import android.content.Intent
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Google handles the account picker and consent. Never store a token on disk. */
class GmailAccess(private val activity: Activity, messenger: BinaryMessenger) {
    private val client = Identity.getAuthorizationClient(activity)
    private var pending: MethodChannel.Result? = null
    private val requestCode = 4130

    init {
        MethodChannel(messenger, "jarvis/gmail").setMethodCallHandler { call, result ->
            when {
                call.method != "authorize" -> result.notImplemented()
                pending != null -> result.error("busy", null, null)
                else -> {
                    pending = result
                    val request = AuthorizationRequest.builder()
                        .setRequestedScopes(listOf(Scope("https://www.googleapis.com/auth/gmail.readonly")))
                        .build()
                    client.authorize(request).addOnSuccessListener { grant ->
                        try {
                            if (grant.hasResolution()) {
                                activity.startIntentSenderForResult(
                                    requireNotNull(grant.pendingIntent).intentSender,
                                    requestCode, null, 0, 0, 0)
                            } else finish(grant.accessToken)
                        } catch (_: Exception) { finish(null) }
                    }.addOnFailureListener { finish(null) }
                }
            }
        }
    }

    private fun finish(token: String?) {
        val result = pending ?: return
        pending = null
        if (token.isNullOrBlank()) result.error("authorization", null, null)
        else result.success(token)
    }

    fun handle(code: Int, status: Int, data: Intent?): Boolean {
        if (code != requestCode) return false
        if (status != Activity.RESULT_OK || data == null) {
            pending?.error("cancelled", null, null)
            pending = null
        } else {
            try { finish(client.getAuthorizationResultFromIntent(data).accessToken) }
            catch (_: Exception) { finish(null) }
        }
        return true
    }
}
