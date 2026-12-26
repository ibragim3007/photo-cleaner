package com.cleanme.core.ui.showcase

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.boldMarks
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.resources.R

/** Three steps that mirror what the user will see in the system settings. [button] opens them. */
@Composable
fun AccessSettingsGuide(button: String, modifier: Modifier = Modifier) {
    val steps = listOf(
        DSGlyph.Gear to stringResource(R.string.tap_to_open_settings, button),
        DSGlyph.Photo to stringResource(R.string.choose_photos),
        DSGlyph.Check to stringResource(R.string.select_full_access_and_come_back),
    )
    Column(modifier.fillMaxWidth().dsSurface().padding(vertical = DS.Space.xxs)) {
        steps.forEachIndexed { index, (glyph, text) ->
            if (index > 0) Box(Modifier.fillMaxWidth().padding(start = 56.dp).height(1.dp).background(DS.Palette.hairline))
            Row(Modifier.padding(horizontal = DS.Space.s, vertical = 10.dp), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
                DSGlyphBadge(glyph, size = 32.dp)
                DSText(boldMarks(text), DS.Type.callout, Modifier.weight(1f))
                DSText("${index + 1}", DS.Type.caption, color = DS.Palette.textTertiary)
            }
        }
    }
}
