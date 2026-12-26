package com.cleanme.app

import android.content.Intent
import android.os.Bundle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.fragment.app.FragmentActivity
import com.cleanme.core.designsystem.DSTheme
import dagger.hilt.android.AndroidEntryPoint
import javax.inject.Inject

/** The only screen of the app; everything inside is Compose. A fragment activity for the fingerprint prompt. */
@AndroidEntryPoint
class MainActivity : FragmentActivity() {
    @Inject lateinit var startup: AppStartup
    private val model by viewModels<AppViewModel>()

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        startup.start(intent.extras)
        if (savedInstanceState == null) model.opened(intent)
        setContent { DSTheme { AppRoot(model) } }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        model.opened(intent)
    }
}
