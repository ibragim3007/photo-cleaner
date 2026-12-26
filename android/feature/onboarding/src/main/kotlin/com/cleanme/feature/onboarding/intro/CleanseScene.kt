package com.cleanme.feature.onboarding.intro

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.BitmapFactory
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.core.graphics.createBitmap
import androidx.core.graphics.scale
import com.cleanme.core.designsystem.DSHaptics
import java.util.Locale
import kotlin.math.PI
import kotlin.math.acos
import kotlin.math.cbrt
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.random.Random
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.withContext

// The launch intro: a flat box crammed with photos. A blue line sweeps it, the junk crumbles into
// specks, and the keepers drop into neat rows that fill only half of the box: the rest is free.
//
// Every frame is a pure function of the script's time, so the intro can be played fast (a tap) or
// shown straight at its end with nothing to unwind.

/** When each act happens, in seconds from the start. */
internal object CleanseScript {
    /** Photos rain into the box, faster and faster. */
    const val FILL_START = 0.25f
    const val FILL_END = 1.15f

    /** Full: a shudder and a red pulse, then the beam. */
    const val SWEEP_START = 1.45f
    const val SWEEP_END = 2.75f

    /** The keepers drop into rows. */
    const val SETTLE_START = 2.55f
    const val SETTLE_END = 3.4f

    /** The welcome page takes over. */
    const val END = 3.65f

    /** The free half counts the photos it has room for, on its own clock. */
    const val COUNT_START = SETTLE_START + 0.55f
    const val COUNT_DURATION = 1.35f
    const val FREED_PHOTOS = 1000

    /** Landing times bunch up toward the end. */
    const val LANDING_CURVE = 1.7f
    const val BAND = 34f
    private const val FRONT_START = -78f
    private const val FRONT_END = CleanseGeometry.HEIGHT + 50

    /** The beam's y in box coordinates: a sine eased in and out. */
    fun front(t: Float): Float {
        val p = ((t - SWEEP_START) / (SWEEP_END - SWEEP_START)).coerceIn(0f, 1f)
        return FRONT_START + (FRONT_END - FRONT_START) * (0.5f - 0.5f * cos(PI.toFloat() * p))
    }

    /** When the beam reaches [y]: the inverse of [front]. */
    fun timeAtFront(y: Float): Float {
        val eased = ((y - FRONT_START) / (FRONT_END - FRONT_START)).coerceIn(0f, 1f)
        return SWEEP_START + acos(1 - 2 * eased) / PI.toFloat() * (SWEEP_END - SWEEP_START)
    }

    private fun filled(t: Float): Float = 1 - (1 - ((t - FILL_START) / (FILL_END - FILL_START)).coerceIn(0f, 1f)).pow(1 / LANDING_CURVE)

    /** Used space on the label's ring. */
    fun level(t: Float) = 0.06f + 0.92f * filled(t) - 0.49f * smoothstep(SWEEP_START + 0.1f, SWEEP_END + 0.1f, t)

    /** The red “full” alarm on the box. */
    fun alarm(t: Float) = smoothstep(0.45f, 1f, filled(t)) * (1 - smoothstep(SWEEP_START, SWEEP_START + (SWEEP_END - SWEEP_START) * 0.7f, t))

    /** The calm blue edge once the box is clean. */
    fun calm(t: Float) = smoothstep(SWEEP_START + 0.4f, SETTLE_END, t)

    /** The box straightens up from its messy pose as it's cleaned. */
    fun tilt(t: Float) = 1 - smoothstep(SWEEP_START - 0.1f, SETTLE_END + 0.1f, t)

    fun shake(t: Float): Float {
        val s = t - FILL_END
        return if (s <= 0 || s >= 0.6f) 0f else sin(s * 2 * PI.toFloat() * 11) * 5 * exp(-s * 7)
    }
}

/** The box: a 6 × 8 grid of slots. All scene coordinates are in its space, in dp. */
internal object CleanseGeometry {
    const val COLUMNS = 6
    const val ROWS = 8

    /** The settled keepers fill the bottom rows from here down. */
    const val FIRST_KEPT_ROW = 4
    const val WIDTH = 336f
    const val PADDING = 10f
    const val GAP = 5f
    const val TILE = (WIDTH - PADDING * 2 - GAP * (COLUMNS - 1)) / COLUMNS
    const val HEIGHT = PADDING * 2 + TILE * ROWS + GAP * (ROWS - 1)
    const val CORNER = 32f
    const val TILE_CORNER = 11f

    /** The middle of the rows the cleanup frees. */
    const val FREE_CENTER_Y = PADDING + (TILE * FIRST_KEPT_ROW + GAP * (FIRST_KEPT_ROW - 1)) / 2

    /** Room around the box for the overflowing pile and the rising dust. */
    const val STAGE_TOP = 190f
    const val STAGE_SIDE = 90f
    const val STAGE_BOTTOM = 60f

    fun center(column: Int, row: Int) = Offset(PADDING + TILE / 2 + column * (TILE + GAP), PADDING + TILE / 2 + row * (TILE + GAP))
}

internal class CleanseTile(
    val look: Look,
    val isJunk: Boolean,
    val zoom: Float,
    val anchor: Offset,
    val chaosCenter: Offset,
    val chaosRotation: Float,
    val chaosScale: Float,
    private val dropSpin: Float,
    val landTime: Float,
    /** Keepers: the beam passes the middle and it straightens up. */
    private val passTime: Float,
    /** Keepers: the slot in the settled rows, and when it starts moving there. */
    val target: Offset?,
    private val settleDelay: Float,
) {
    sealed interface Look {
        data class Photo(val index: Int) : Look
        data class Blurred(val index: Int) : Look
        data class Dark(val index: Int) : Look
        data class Screenshot(val variant: Int) : Look
    }

    /** [rotation] in radians; [flash] as the beam passes a keeper. */
    class Pose(val center: Offset, val rotation: Float, val scale: Float, val opacity: Float, val flash: Float)

    fun pose(t: Float): Pose? {
        val dropStart = landTime - DROP
        if (t < dropStart) return null
        // Falls in from above the camera: big and a little spun, lands with a soft squash.
        val drop = springCurve(t - dropStart, 0.42f, 0.64f)
        var center = Offset(chaosCenter.x, chaosCenter.y - 30 * (1 - drop))
        var rotation = chaosRotation + dropSpin * (1 - drop)
        var scale = chaosScale * (1.5f - 0.5f * drop)
        var flash = 0f
        if (!isJunk) {
            val passed = t - passTime
            if (passed > 0) {
                val straight = springCurve(passed, 0.5f, 0.68f)
                rotation *= 1 - straight
                scale += (1 - scale) * straight
                flash = exp(-passed * 5.5f)
            }
            if (target != null) {
                val move = springCurve(t - CleanseScript.SETTLE_START - settleDelay, 0.56f, 0.74f)
                center = Offset(chaosCenter.x + (target.x - chaosCenter.x) * move, center.y + (target.y - chaosCenter.y) * move)
                // Lifts a touch on the way.
                scale *= 1 + 0.08f * sin(PI.toFloat() * move.coerceIn(0f, 1f))
            }
        }
        return Pose(center, rotation, scale, ((t - dropStart) / 0.1f).coerceIn(0f, 1f), flash)
    }

    companion object {
        const val DROP = 0.32f
    }
}

/** A speck of a junk photo that rises, swirls and cools to the brand's blue. */
internal class CleanseSpeck(
    private val origin: Offset,
    private val spawn: Float,
    private val life: Float,
    private val velocity: Offset,
    private val swirl: Offset,
    private val phase: Float,
    private val size: Float,
    val isSparkle: Boolean,
    val tile: Int,
    /** Where on the photo it came from, 0…1. */
    val unit: Offset,
) {
    /** Its position, size, opacity and how far it has turned blue, into [out]; false when it's not there. */
    fun at(t: Float, out: FloatArray): Boolean {
        val age = t - spawn
        if (age <= 0 || age >= life) return false
        val k = age / life
        val drag = (1 - exp(-2.4f * age)) / 2.4f
        out[0] = origin.x + velocity.x * drag + swirl.y * sin(age * swirl.x + phase) * k
        out[1] = origin.y + velocity.y * drag - 34 * age * age
        out[2] = size * (1 - 0.65f * k)
        out[3] = (age / 0.06f).coerceAtMost(1f) * (1 - k).pow(1.4f)
        out[4] = 0.45f + 0.55f * smoothstep(0.05f, 0.55f, k)
        return true
    }
}

/** The pile: which photos, where, which are junk, and where the keepers go. Seeded: the same every launch. */
internal class CleanseScene {
    val tiles: List<CleanseTile>
    val specks: List<CleanseSpeck>
    val junk: List<Int>
    val kept: List<Int>

    init {
        val random = Random(0xC1EA5E)
        fun between(a: Float, b: Float) = a + (b - a) * random.nextFloat()
        val s = CleanseGeometry.TILE

        // 1. The pile: every slot jostled, turned and sized a little differently, plus a few on top.
        class Draft(val center: Offset, val rotation: Float, val scale: Float, val row: Int, val isJunk: Boolean)
        val drafts = buildList {
            for (row in 0 until CleanseGeometry.ROWS) {
                // Half of every row is junk, so the beam has something to burn all the way down.
                val junkColumns = (0 until CleanseGeometry.COLUMNS).shuffled(random).take(CleanseGeometry.COLUMNS / 2)
                for (column in 0 until CleanseGeometry.COLUMNS) {
                    val slot = CleanseGeometry.center(column, row)
                    add(Draft(slot + Offset(s * between(-0.34f, 0.34f), s * between(-0.34f, 0.34f)), between(-0.26f, 0.26f), between(0.94f, 1.14f), row, column in junkColumns))
                }
            }
            val edge = CleanseGeometry.PADDING + s * 0.6f
            repeat(5) { add(Draft(Offset(between(edge, CleanseGeometry.WIDTH - edge), -s * between(0.02f, 0.42f)), between(-0.45f, 0.45f), between(0.96f, 1.1f), -1, true)) }
        }

        // 2. Where the keepers settle: the lowest ones take the bottom row, and so on up.
        val slots = HashMap<Int, Pair<Int, Int>>()
        drafts.indices.filter { !drafts[it].isJunk }.sortedByDescending { drafts[it].center.y }.chunked(CleanseGeometry.COLUMNS).forEachIndexed { rank, chunk ->
            chunk.sortedBy { drafts[it].center.x }.forEachIndexed { column, index -> slots[index] = column to CleanseGeometry.ROWS - 1 - rank }
        }

        // 3. Landing order: bottom first, like filling a box, with some shuffle; the overflow lands last.
        val keys = drafts.mapIndexed { index, draft -> if (draft.row < 0) 100f + index else CleanseGeometry.ROWS - draft.row + between(0f, 2.6f) }
        val landing = FloatArray(drafts.size)
        val lead = CleanseTile.DROP * 0.6f
        drafts.indices.sortedBy { keys[it] }.forEachIndexed { rank, index ->
            val p = 1 - (1 - rank / (drafts.size - 1f)).pow(CleanseScript.LANDING_CURVE)
            landing[index] = CleanseScript.FILL_START + lead + (CleanseScript.FILL_END - CleanseScript.FILL_START - lead) * p
        }

        // 4. Looks: the keepers get the bright, sharp shots; the junk is app screenshots and the other
        //    photos, blurred or underexposed.
        val keepers = (0 until CleansePhotos.KEEPERS).shuffled(random)
        val spoiled = (CleansePhotos.KEEPERS until CleansePhotos.COUNT).shuffled(random).mapIndexed { n, photo -> if (n % 2 == 0) CleanseTile.Look.Blurred(photo) else CleanseTile.Look.Dark(photo) }
        val junkCount = drafts.count { it.isJunk }
        val junkLooks = ArrayDeque((spoiled + List(junkCount - spoiled.size) { CleanseTile.Look.Screenshot(it) }).shuffled(random))

        // 5. Tiles.
        tiles = drafts.mapIndexed { index, draft ->
            val slot = slots[index]
            CleanseTile(
                look = slot?.let { (column, row) -> CleanseTile.Look.Photo(keepers[((row - CleanseGeometry.FIRST_KEPT_ROW) * CleanseGeometry.COLUMNS + column) % keepers.size]) } ?: junkLooks.removeFirst(),
                isJunk = draft.isJunk,
                zoom = between(1f, 1.28f), anchor = Offset(between(0.28f, 0.72f), between(0.28f, 0.72f)),
                chaosCenter = draft.center, chaosRotation = draft.rotation, chaosScale = draft.scale, dropSpin = between(-0.5f, 0.5f), landTime = landing[index],
                passTime = CleanseScript.timeAtFront(draft.center.y + CleanseScript.BAND * 0.3f),
                target = slot?.let { (column, row) -> CleanseGeometry.center(column, row) },
                settleDelay = slot?.let { (column, row) -> (CleanseGeometry.ROWS - 1 - row) * 0.075f + column * 0.012f + between(0f, 0.025f) } ?: 0f,
            )
        }

        // 6. Dust: each junk photo crumbles into specks.
        specks = tiles.flatMapIndexed { index, tile ->
            if (!tile.isJunk) return@flatMapIndexed emptyList()
            List(38) { n ->
                val unit = Offset(random.nextFloat(), random.nextFloat())
                val local = Offset((unit.x - 0.5f) * s * tile.chaosScale, (unit.y - 0.5f) * s * tile.chaosScale)
                val (c, r) = cos(tile.chaosRotation) to sin(tile.chaosRotation)
                val origin = tile.chaosCenter + Offset(local.x * c - local.y * r, local.x * r + local.y * c)
                val isSparkle = n % 8 == 0
                CleanseSpeck(
                    origin, CleanseScript.timeAtFront(origin.y + CleanseScript.BAND * 0.62f) + between(-0.04f, 0.07f), if (isSparkle) between(1.2f, 1.9f) else between(0.8f, 1.6f),
                    Offset(between(-46f, 46f) + (origin.x - CleanseGeometry.WIDTH / 2) * 0.22f, between(-150f, -45f)), Offset(between(3f, 7f), between(6f, 20f)),
                    between(0f, 2 * PI.toFloat()), if (isSparkle) between(6f, 10f) else between(1.6f, 3.6f), isSparkle, index, unit,
                )
            }
        }
        junk = tiles.indices.filter { tiles[it].isJunk }
        // Bottom rows last, so the ones dropping in pass over the settled ones.
        kept = tiles.indices.filter { !tiles[it].isJunk }.sortedBy { tiles[it].target?.y ?: 0f }
    }

    /** The intro's tactile track, timed to the script. */
    val haptics: List<DSHaptics.Beat> = buildList {
        fun tap(at: Float, intensity: Float) = add(DSHaptics.Beat((at * 1000).toInt(), intensity))
        // Filling up: a tick for every other photo, heavier as the box fills.
        val landings = tiles.map { it.landTime }.sorted()
        landings.forEachIndexed { n, time -> if (n % 2 == 0) tap(time - 0.03f, 0.2f + 0.35f * n / landings.size) }
        // Full: a heavy thud with the shudder.
        add(DSHaptics.Beat(((CleanseScript.FILL_END + 0.02f) * 1000).toInt(), 1f, 220))
        // The beam: a crackle as each photo turns to dust.
        for (index in junk) tap(CleanseScript.timeAtFront(tiles[index].chaosCenter.y + CleanseScript.BAND * 0.6f), 0.38f)
        // Settling: a soft knock as each row lands.
        for (rank in 0 until CleanseGeometry.ROWS - CleanseGeometry.FIRST_KEPT_ROW) tap(CleanseScript.SETTLE_START + rank * 0.075f + 0.2f, 0.45f + 0.1f * rank)
        tap(CleanseScript.SETTLE_END + 0.02f, 0.55f)
        tap(CleanseScript.SETTLE_END + 0.16f, 0.9f)
        // The count: ticks that slow down with the number, then a crisp landing.
        for (step in 1 until 12) {
            val time = CleanseScript.COUNT_START + (1 - cbrt(1 - step / 12f)) * CleanseScript.COUNT_DURATION
            if (time > CleanseScript.SETTLE_END + 0.26f) tap(time, 0.14f + 0.012f * step)
        }
        tap(CleanseScript.COUNT_START + CleanseScript.COUNT_DURATION + 0.02f, 0.6f)
    }
}

/** The bundled sample photos `intro_01` … `intro_43`; the first ones are the bright, sharp keepers. */
internal class CleansePhotos(val photos: List<ImageBitmap>, private val blurred: Map<Int, ImageBitmap>, private val colors: List<IntArray>) {
    fun blurred(index: Int): ImageBitmap = blurred[index] ?: photos[index]

    /** The photo's color at a unit point. */
    fun color(photo: Int, at: Offset): Color {
        val x = (at.x * GRID).toInt().coerceIn(0, GRID - 1)
        val y = (at.y * GRID).toInt().coerceIn(0, GRID - 1)
        return Color(colors[photo][y * GRID + x])
    }

    companion object {
        const val COUNT = 43
        const val KEEPERS = 24
        private const val GRID = 4

        /** Decodes the photos (already tiny) and blurs the junk ones. Off the main thread. */
        @SuppressLint("DiscouragedApi")
        suspend fun load(context: Context): CleansePhotos = withContext(Dispatchers.Default) {
            val bitmaps = (1..COUNT).map { index ->
                async {
                    val id = context.resources.getIdentifier("intro_%02d".format(Locale.ROOT, index), "drawable", context.packageName)
                    BitmapFactory.decodeResource(context.resources, id, BitmapFactory.Options().apply { inScaled = false }) ?: createBitmap(8, 8)
                }
            }.awaitAll()
            CleansePhotos(
                bitmaps.map { it.asImageBitmap() },
                // Shrunk and stretched back: a soft blur for next to nothing.
                (KEEPERS until COUNT).associateWith { index -> bitmaps[index].scale(14, 14).scale(108, 108).asImageBitmap() },
                bitmaps.map { bitmap -> IntArray(GRID * GRID).also { bitmap.scale(GRID, GRID).getPixels(it, 0, GRID, 0, 0, GRID, GRID) } },
            )
        }
    }
}

/** A damped spring from 0 to 1 (may overshoot), [t] seconds after it was let go. */
internal fun springCurve(t: Float, response: Float, damping: Float): Float {
    if (t <= 0) return 0f
    val w = 2 * PI.toFloat() / response
    val wd = w * sqrt(1 - damping * damping)
    return 1 - exp(-damping * w * t) * (cos(wd * t) + damping * w / wd * sin(wd * t))
}

internal fun smoothstep(a: Float, b: Float, x: Float): Float {
    val k = ((x - a) / (b - a)).coerceIn(0f, 1f)
    return k * k * (3 - 2 * k)
}
