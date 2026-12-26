package com.cleanme.core.ui.media

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import com.cleanme.core.data.activity.ActivityLog
import com.cleanme.core.media.uri
import com.cleanme.core.model.MediaItem
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.drop

/** Opens the system share sheet and waits for it: `true` once the item was sent somewhere. */
@Stable
class MediaSharer internal constructor(private val context: Context, private val onShared: (count: Int) -> Unit) {
    internal var launch: (Intent) -> Unit = {}
    internal var wasChosen = false
    private var waiting: CompletableDeferred<Boolean>? = null

    suspend fun share(item: MediaItem): Boolean = share(listOf(item))

    suspend fun share(items: List<MediaItem>): Boolean = share(items.map { it.uri }, items.map { it.mimeType })

    suspend fun share(uris: List<Uri>, mimeTypes: List<String>): Boolean {
        if (waiting != null || uris.isEmpty()) return false
        val answer = CompletableDeferred<Boolean>().also { waiting = it }
        wasChosen = false
        val send = Intent(if (uris.size == 1) Intent.ACTION_SEND else Intent.ACTION_SEND_MULTIPLE)
            .setType(mimeTypes.distinct().singleOrNull() ?: "*/*")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (uris.size == 1) send.putExtra(Intent.EXTRA_STREAM, uris.first()) else send.putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList(uris))
        // The chooser hands the reading right on through the clip.
        send.clipData = ClipData.newRawUri(null, uris.first()).apply { uris.drop(1).forEach { addItem(ClipData.Item(it)) } }
        // The system tells which app was picked; closing the sheet tells nothing.
        val picked = PendingIntent.getBroadcast(
            context, 0, Intent(ACTION).setPackage(context.packageName),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
        )
        return try {
            launch(Intent.createChooser(send, null, picked.intentSender))
            answer.await().also { if (it) onShared(uris.size) }
        } finally {
            waiting = null
        }
    }

    internal fun finish() {
        waiting?.complete(wasChosen)
    }

    internal companion object {
        const val ACTION = "com.cleanme.SHARED"
    }
}

@HiltViewModel
internal class SharerViewModel @Inject constructor(val activity: ActivityLog) : ViewModel()

@Composable
fun rememberMediaSharer(): MediaSharer {
    val context = LocalContext.current
    val model = hiltViewModel<SharerViewModel>()
    val sharer = remember(context) { MediaSharer(context.applicationContext, model.activity::shared) }
    val launcher = rememberLauncherForActivityResult(StartActivityForResult()) { sharer.finish() }
    sharer.launch = launcher::launch
    DisposableEffect(sharer) {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                sharer.wasChosen = true
            }
        }
        ContextCompat.registerReceiver(context, receiver, IntentFilter(MediaSharer.ACTION), ContextCompat.RECEIVER_NOT_EXPORTED)
        onDispose { context.unregisterReceiver(receiver) }
    }
    return sharer
}
