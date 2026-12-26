package com.cleanme.core.designsystem

import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalResources
import com.cleanme.core.resources.DSFormat

/** The formatter for the language on screen. */
val dsFormat: DSFormat
    @Composable @ReadOnlyComposable
    get() {
        LocalConfiguration.current
        return DSFormat(LocalResources.current)
    }
