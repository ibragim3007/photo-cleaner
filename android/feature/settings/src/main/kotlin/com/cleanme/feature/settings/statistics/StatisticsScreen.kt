package com.cleanme.feature.settings.statistics

import com.cleanme.core.data.activity.ActivityRecord
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseOutCubic
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.data.activity.Achievement
import com.cleanme.core.data.activity.AchievementProgress
import com.cleanme.core.data.activity.AchievementSection
import com.cleanme.core.data.activity.AchievementTrack
import com.cleanme.core.data.activity.ActivityLog
import com.cleanme.core.data.cleanup.CleanupProgress
import com.cleanme.core.data.cleanup.CleanupStats
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSSegmentedPicker
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.vault.VaultLock
import dagger.hilt.android.lifecycle.HiltViewModel
import java.time.LocalDate
import javax.inject.Inject
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.StateFlow

@HiltViewModel
class StatisticsViewModel @Inject constructor(progress: CleanupProgress, private val log: ActivityLog, val vault: VaultLock) : ViewModel() {
    val stats: StateFlow<CleanupStats> = progress.stats
    val activity: StateFlow<ActivityRecord> = log.activity
    fun celebrated(achievements: Collection<Achievement>) = log.celebrated(achievements)
}

/**
 * What the cleaning has added up to: the freed space and the next goal first, then the achievements by
 * section or the numbers.
 */
@Composable
fun StatisticsScreen() {
    val model = hiltViewModel<StatisticsViewModel>()
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val stats by model.stats.collectAsStateWithLifecycle()
    val activity by model.activity.collectAsStateWithLifecycle()
    val vault by model.vault.flow.collectAsStateWithLifecycle()
    val progress = activity.progress(stats.freed)
    val sections = AchievementSection.shown(vault.isHidden)
    var showsNumbers by rememberSaveable { mutableStateOf(false) }
    var opened by remember { mutableStateOf<Achievement?>(null) }
    var celebration by remember { mutableStateOf<Pair<Achievement, Int>?>(null) }
    /** What has had its celebration: a new badge gets its color only after it. */
    var revealed by remember { mutableStateOf(activity.celebrated) }
    // An undone swipe can take a celebrated one back.
    val unlocked = sections.flatMap { it.achievements }.filterTo(LinkedHashSet(), progress::isUnlocked)
    LaunchedEffect(unlocked) {
        // One celebration for everything earned since the last visit, for the highest step of them.
        val new = unlocked.filter { it.id !in revealed }
        val top = new.maxByOrNull { Achievement.all(it.track).indexOf(it) } ?: return@LaunchedEffect
        // The screen settles first, so the badges are seen before they change.
        delay(700)
        opened = null
        showsNumbers = false
        model.celebrated(new)
        celebration = top to new.size - 1
    }
    Column(Modifier.dsScreen()) {
        DSTopBar(stringResource(R.string.statistics), navigator::back)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(top = DS.Space.xs, bottom = DS.Space.xxl),
            Arrangement.spacedBy(DS.Space.l),
        ) {
            FreedHero(stats.freed, progress, Modifier.dsAppear(0))
            // Before the first cleanup there are no numbers to switch to.
            if (stats.freed > 0) {
                DSSegmentedPicker(
                    showsNumbers, listOf(false to stringResource(R.string.achievements), true to stringResource(R.string.by_the_numbers)),
                    { haptics.play(DSHaptics.Pattern.Select); showsNumbers = it }, Modifier.dsAppear(1), height = 48,
                )
            }
            if (showsNumbers) NumbersCard(stats) else {
                val shown = unlocked.filterTo(HashSet()) { it.id in revealed }
                sections.forEachIndexed { index, section ->
                    AchievementSectionCard(section, progress, shown, Modifier.dsAppear(index + 2)) { haptics.play(DSHaptics.Pattern.Tap); opened = it }
                }
            }
        }
    }
    opened?.let { AchievementSheet(it, progress, activity.dates[it.id]) { opened = null } }
    celebration?.let { (achievement, others) ->
        AchievementCelebration(achievement, others) {
            celebration = null
            revealed = activity.celebrated
        }
    }
}

/** The one loud element: everything freed so far and the way to the next badge. */
@Composable
private fun FreedHero(freed: Long, progress: AchievementProgress, modifier: Modifier) {
    val reduceMotion = LocalReduceMotion.current
    val shown = remember { Animatable(0f) }
    LaunchedEffect(freed) { if (reduceMotion) shown.snapTo(freed.toFloat()) else shown.animateTo(freed.toFloat(), tween(900, easing = EaseOutCubic)) }
    val ink = Swatch.Recommendation.onFill
    Column(modifier.fillMaxWidth().dsTile(Swatch.Recommendation).padding(DS.Space.l), Arrangement.spacedBy(DS.Space.l)) {
        Column(verticalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
            DSText(stringResource(R.string.space_freed), DS.Type.headline, color = ink)
            // Exact once it has settled: a float is too coarse for terabytes.
            val bytes = if (shown.isRunning) shown.value.toLong() else freed
            DSFittingText(dsFormat.bytes(bytes), DS.Type.rounded(60, FontWeight.ExtraBold, digits = true), color = ink)
            val photos = (freed / 2_500_000).toInt()
            // An estimate reads better round: two leading digits are enough.
            val step = generateSequence(1) { it * 10 }.first { photos / it < 100 }
            val round = photos / step * step
            DSText(
                if (photos < 10) stringResource(R.string.clean_up_a_little_and_this) else pluralStringResource(R.plurals.room_for_about_new_photos, round, round), DS.Type.callout, color = ink,
            )
        }
        progress.next(AchievementTrack.Space)?.let { next ->
            AchievementGoal(
                next, progress, Modifier.background(Color.Black.copy(alpha = 0.16f), DS.Shape.m).padding(DS.Space.s), { shown.value / next.goal }, ink, Color.White, Color.White.copy(alpha = 0.28f),
            )
        }
    }
}

/** How the space was freed: the tally and the months. */
@Composable
private fun NumbersCard(stats: CleanupStats) {
    val format = dsFormat
    // Only what has happened: a zero is no reward.
    val cells = listOfNotNull(
        if (stats.deletedFiles > 0) Triple(format.number(stats.deletedFiles), R.string.files_deleted, Swatch.Sunset) else null,
        if (stats.cleanups > 0) Triple(format.number(stats.cleanups), R.string.cleanups, Swatch.Ocean) else null,
        if (stats.biggest > 0) Triple(format.bytes(stats.biggest), R.string.biggest_cleanup, Swatch.Gold) else null,
        if (stats.compressionSaved > 0) Triple(format.bytes(stats.compressionSaved), R.string.saved_by_compressing, Swatch.Lagoon) else null,
    )
    Column(Modifier.fillMaxWidth().dsSurface().padding(DS.Space.l), Arrangement.spacedBy(DS.Space.l)) {
        if (cells.isNotEmpty()) {
            DSText(stringResource(R.string.by_the_numbers), DS.Type.headline)
            Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s)) {
                for (row in cells.chunked(2)) Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s)) {
                    for ((value, title, swatch) in row) {
                        Column(Modifier.weight(1f).background(DS.Palette.surfaceMuted, DS.Shape.m).padding(DS.Space.s), Arrangement.spacedBy(DS.Space.xxs)) {
                            DSFittingText(value, DS.Type.cardTitle.copy(fontFeatureSettings = "tnum"), color = swatch.ink, minScale = 0.7f)
                            DSFittingText(stringResource(title), DS.Type.caption, color = DS.Palette.textSecondary, minScale = 0.7f)
                        }
                    }
                    if (row.size == 1) Spacer(Modifier.weight(1f))
                }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s)) {
            DSText(stringResource(R.string.by_month), DS.Type.headline)
            val rows = monthRows(stats)
            val most = rows.maxOfOrNull { it.second } ?: 1
            rows.forEachIndexed { index, (title, bytes) -> MonthRow(title, bytes, bytes.toFloat() / most, index) }
        }
    }
}

/** The six latest months; the rest of the total, dated or not, is folded into “Earlier”. */
@Composable
private fun monthRows(stats: CleanupStats): List<Pair<String, Long>> {
    val format = dsFormat
    val recent = stats.months.take(6)
    val earlier = stats.freed - recent.sumOf { it.bytes }
    return recent.map { (month, bytes) -> format.monthName(month.monthValue).let { if (month.year == LocalDate.now().year) it else "$it ${month.year}" } to bytes } +
        if (earlier > 0) listOf(stringResource(R.string.earlier) to earlier) else emptyList()
}

@Composable
private fun MonthRow(title: String, bytes: Long, share: Float, index: Int) {
    val grown = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        delay(250L + index * DS.Motion.STAGGER)
        grown.animateTo(1f, DS.Motion.entrance())
    }
    Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s), verticalAlignment = Alignment.CenterVertically) {
        DSFittingText(title, DS.Type.caption, Modifier.width(84.dp), DS.Palette.textSecondary, minScale = 0.7f)
        AchievementBar({ share * grown.value }, Modifier.weight(1f))
        DSFittingText(dsFormat.bytes(bytes), DS.Type.caption.copy(fontFeatureSettings = "tnum", fontWeight = FontWeight.SemiBold), Modifier.width(64.dp), align = TextAlign.End, minScale = 0.7f)
    }
}
