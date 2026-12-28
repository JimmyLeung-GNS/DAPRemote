package org.dx340.remote.host

import android.content.ComponentName
import android.content.Context
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import org.dx340.remote.sources.SupportedSources

/** Local, DUMP-only check for preview gaps. Inspect a bounded public queue
 * while paused. Never open a provider, navigate a screen or disclose any
 * song, identifier, URI, token, picture, or other metadata to the caller. */
internal fun debugQueueImages(context: Context): String {
    val host = HostService.instance ?: return "inactive"
    if (host.activeControllers.isEmpty() || host.sources.selected != SupportedSources.APPLE ||
        !AppleUiAdapterProvider(context).coverPreviews) return "inactive"
    val sessions = context.getSystemService(MediaSessionManager::class.java)
        .getActiveSessions(ComponentName(context, SessionListener::class.java))
    val source = sessions.singleOrNull { it.packageName == SupportedSources.APPLE } ?: return "inactive"
    if (source.playbackState?.state != PlaybackState.STATE_PAUSED) return "inactive"
    val queue = source.queue ?: return "unavailable"
    return queue.take(12).joinToString(" ") { item ->
        val d = item.description
        val bitmap = if (d.iconBitmap?.isRecycled == false) "image" else "none"
        val uri = d.iconUri
        val shape = when {
            uri == null -> "absent"
            uri.scheme != "content" || uri.encodedAuthority != SupportedSources.APPLE + ".provider.ArtworkProvider" -> "other"
            uri.fragment != null || uri.toString().length > 1024 -> "invalid"
            uri.pathSegments.size != 4 -> "path"
            uri.lastPathSegment?.toLongOrNull() == null -> "suffix"
            uri.queryParameterNames == setOf("trackPid", "token") -> "album"
            uri.queryParameterNames == setOf("token") -> "single"
            uri.queryParameterNames == setOf("trackPid") -> {
                val id = uri.getQueryParameters("trackPid").singleOrNull()?.toLongOrNull()
                when {
                    id == null || id == 0L || uri.encodedQuery != "trackPid=$id" -> "noncanonical"
                    uri.toString().contains("http", true) || uri.pathSegments.any {
                        it == "." || it == ".." || ':' in it || '/' in it || it.any(Char::isISOControl)
                    } -> "invalid"
                    else -> "track"
                }
            }
            else -> "otherQuery"
        }
        "$shape/$bitmap"
    }
}
