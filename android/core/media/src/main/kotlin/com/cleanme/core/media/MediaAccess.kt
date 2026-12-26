package com.cleanme.core.media

import android.Manifest.permission.ACCESS_MEDIA_LOCATION
import android.Manifest.permission.READ_EXTERNAL_STORAGE
import android.Manifest.permission.READ_MEDIA_IMAGES
import android.Manifest.permission.READ_MEDIA_VIDEO
import android.Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED
import android.content.Context
import android.content.pm.PackageManager.PERMISSION_GRANTED
import android.os.Build
import androidx.core.content.ContextCompat
import com.cleanme.core.common.AppLifecycle
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.model.PhotoAccess
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import javax.inject.Inject
import javax.inject.Singleton

/** What the app may see of the library, and which permissions to ask for. */
@Singleton
class MediaAccess @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val store: KeyValueStore,
    lifecycle: AppLifecycle,
) {
    private val state = MutableStateFlow(read())
    val access: StateFlow<PhotoAccess> = state.asStateFlow()
    val current: PhotoAccess get() = refresh()

    init {
        // It can be changed in the system settings while the app is away.
        lifecycle.add(object : AppLifecycle.Listener {
            override fun onForeground() {
                refresh()
            }
        })
    }

    /** Android has no “never asked” state of its own, so the app remembers asking. */
    fun noteAsked() {
        store.put(ASKED, true)
        refresh()
    }

    fun refresh(): PhotoAccess = read().also { state.value = it }

    private fun read(): PhotoAccess = when {
        fullPermissions.all(::has) -> PhotoAccess.Full
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE && has(READ_MEDIA_VISUAL_USER_SELECTED) -> PhotoAccess.Limited
        store.boolean(ASKED) == true -> PhotoAccess.Denied
        else -> PhotoAccess.NotDetermined
    }

    private fun has(permission: String) = ContextCompat.checkSelfPermission(context, permission) == PERMISSION_GRANTED

    companion object {
        private const val ASKED = "photoAccess.asked"

        private val fullPermissions: List<String> =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                listOf(READ_MEDIA_IMAGES, READ_MEDIA_VIDEO)
            } else {
                listOf(READ_EXTERNAL_STORAGE)
            }

        /** Everything the system prompt asks for at once. Location keeps the place in compressed copies. */
        val request: Array<String> = buildList {
            addAll(fullPermissions)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) add(READ_MEDIA_VISUAL_USER_SELECTED)
            add(ACCESS_MEDIA_LOCATION)
        }.toTypedArray()
    }
}
