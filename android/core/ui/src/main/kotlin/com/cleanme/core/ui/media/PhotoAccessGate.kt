package com.cleanme.core.ui.media

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.data.settings.AppLinks
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSEmptyState
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.media.MediaAccess
import com.cleanme.core.model.PhotoAccess
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.launch

@HiltViewModel
class PhotoAccessViewModel @Inject constructor(val access: MediaAccess, val links: AppLinks) : ViewModel()

/** Asks for the photo permissions. Returns a function that shows the system prompt. */
@Composable
fun rememberAccessRequest(access: MediaAccess, onAnswer: (PhotoAccess) -> Unit = {}): () -> Unit {
    val launcher = rememberLauncherForActivityResult(RequestMultiplePermissions()) {
        access.noteAsked()
        onAnswer(access.refresh())
    }
    return remember(launcher) { { launcher.launch(MediaAccess.request) } }
}

/** Shows [content] once photos may be read; otherwise asks, or explains how to turn access on. */
@Composable
fun PhotoAccessGate(message: String, swatch: Swatch, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val model = hiltViewModel<PhotoAccessViewModel>()
    val access by model.access.access.collectAsStateWithLifecycle()
    when (access) {
        PhotoAccess.Full, PhotoAccess.Limited -> content()
        PhotoAccess.NotDetermined -> {
            val ask = rememberAccessRequest(model.access)
            LaunchedEffect(Unit) { ask() }
            Box(modifier.fillMaxSize(), Alignment.Center) { DSSpinner() }
        }
        PhotoAccess.Denied -> Box(modifier.fillMaxSize(), Alignment.Center) {
            DSTopBar("", LocalAppNavigator.current::back, Modifier.align(Alignment.TopCenter))
            DSEmptyState(DSGlyph.Photo, stringResource(R.string.photo_access_needed), message, swatch = swatch) {
                DSPrimaryButton(stringResource(R.string.open_settings), { model.links.openAppSettings() })
            }
        }
    }
}
