package com.cleanme.core.ui.compare

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon

/** The white line with a round handle at [split] of the width. */
@Composable
fun BoxScope.CompareDivider(split: Float) {
    Box(Modifier.matchParentSize().drawBehind {
        val x = size.width * split
        // A thin dark edge keeps the white line visible on bright photos.
        drawRect(Color.Black.copy(alpha = 0.35f), Offset(x - 2.25.dp.toPx(), 0f), Size(4.5.dp.toPx(), size.height))
        drawRect(Color.White, Offset(x - 1.25.dp.toPx(), 0f), Size(2.5.dp.toPx(), size.height))
    })
    BoxWithConstraints(Modifier.matchParentSize()) {
        Box(
            Modifier.align(Alignment.CenterStart).offset(maxWidth * split - 22.dp).size(44.dp).background(DS.Palette.accent, CircleShape).border(2.5.dp, Color.White, CircleShape),
            Alignment.Center,
        ) { DSIcon(DSGlyph.Compare, size = 22.dp, weight = 0.1f, color = Color.White) }
    }
}

@Composable
fun CompareTag(title: String, value: String?, isAccent: Boolean, modifier: Modifier = Modifier) {
    Row(
        modifier.padding(DS.Space.s).background(if (isAccent) DS.Palette.accent else DS.Palette.scrim, CircleShape).padding(horizontal = DS.Space.s, vertical = 6.dp),
        Arrangement.spacedBy(DS.Space.xxs), Alignment.CenterVertically,
    ) {
        DSText(title, DS.Type.rounded(13, FontWeight.SemiBold), color = Color.White.copy(alpha = 0.85f))
        if (value == null) DSSpinner(size = 12.dp, color = Color.White) else DSText(value, DS.Type.rounded(13, digits = true), color = Color.White)
    }
}
