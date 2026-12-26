package com.cleanme.core.ui.media

import android.app.Activity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts.StartIntentSenderForResult
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import com.cleanme.core.media.SystemPrompts
import kotlinx.coroutines.launch

/** Shows the system's own questions (“Allow CleanMe to trash 3 photos?”) while an activity is on screen. */
@Composable
fun SystemPromptHost(prompts: SystemPrompts) {
    var current by remember { mutableStateOf<SystemPrompts.Request?>(null) }
    val launcher = rememberLauncherForActivityResult(StartIntentSenderForResult()) { result ->
        current?.answer(result.resultCode == Activity.RESULT_OK)
        current = null
    }
    val owner = LocalLifecycleOwner.current
    LaunchedEffect(prompts, owner) {
        // Not over a screen nobody sees: a job that ends in the background waits with its question.
        owner.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            prompts.requests.collect { request ->
                current = request
                launcher.launch(IntentSenderRequest.Builder(request.sender).build())
            }
        }
    }
}
