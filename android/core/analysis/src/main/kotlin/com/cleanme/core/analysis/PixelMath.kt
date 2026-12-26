package com.cleanme.core.analysis

import android.graphics.Bitmap
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/** Pixels of a picture as `0xAARRGGBB`, free of Android so the math can be tested on the JVM. */
class PixelImage(val width: Int, val height: Int, val argb: IntArray) {
    init {
        require(argb.size == width * height)
    }

    /** Luminance 0…255, resampled to [width] × [height] by averaging. */
    fun gray(width: Int, height: Int): GrayImage {
        val result = IntArray(width * height)
        forEachCell(width, height) { index, r, g, b -> result[index] = (299 * r + 587 * g + 114 * b) / 1000 }
        return GrayImage(width, height, result)
    }

    /** Calls [body] with the average color of every cell of a [columns] × [rows] grid. */
    inline fun forEachCell(columns: Int, rows: Int, body: (index: Int, r: Int, g: Int, b: Int) -> Unit) {
        for (row in 0 until rows) {
            val top = row * height / rows
            val bottom = max(top + 1, (row + 1) * height / rows)
            for (column in 0 until columns) {
                val left = column * width / columns
                val right = max(left + 1, (column + 1) * width / columns)
                var r = 0L
                var g = 0L
                var b = 0L
                for (y in top until bottom) for (x in left until right) {
                    val color = argb[y * width + x]
                    r += color shr 16 and 0xFF
                    g += color shr 8 and 0xFF
                    b += color and 0xFF
                }
                val count = (bottom - top) * (right - left)
                body(row * columns + column, (r / count).toInt(), (g / count).toInt(), (b / count).toInt())
            }
        }
    }
}

class GrayImage(val width: Int, val height: Int, val values: IntArray)

/** The bitmap's pixels, scaled down to [maxSide] on the long side. */
fun Bitmap.pixels(maxSide: Int = Int.MAX_VALUE): PixelImage {
    val scale = min(1f, maxSide.toFloat() / max(width, height))
    val source = if (scale < 1f) {
        Bitmap.createScaledBitmap(this, max(1, (width * scale).roundToInt()), max(1, (height * scale).roundToInt()), true)
    } else {
        this
    }
    val values = IntArray(source.width * source.height)
    source.getPixels(values, 0, source.width, 0, 0, source.width, source.height)
    return PixelImage(source.width, source.height, values)
}

/** Image math of the scanners. Pure and synchronous: meant for background threads. */
object PixelMath {
    // Duplicates

    /**
     * 64-bit difference hash: each bit says whether a pixel is brighter than its right neighbour on
     * a 9 × 8 gray copy. Survives re-compression and resizing.
     */
    fun differenceHash(image: PixelImage): Long {
        val gray = image.gray(9, 8).values
        var hash = 0L
        for (row in 0 until 8) for (column in 0 until 8) {
            hash = hash shl 1
            if (gray[row * 9 + column] > gray[row * 9 + column + 1]) hash = hash or 1
        }
        return hash
    }

    fun hammingDistance(a: Long, b: Long): Int = (a xor b).countOneBits()

    /** Long side of the gray copy used to confirm duplicates. */
    const val SIGNATURE_SIDE = 512
    private const val BLOCK = 8

    /** A gray copy whose size depends only on the aspect ratio, so two copies of a picture compare one to one. */
    fun signature(image: PixelImage, aspect: Double): GrayImage {
        val short = max(BLOCK, (SIGNATURE_SIDE * min(aspect, 1 / aspect) / BLOCK).roundToInt() * BLOCK)
        val gray = if (aspect >= 1) image.gray(SIGNATURE_SIDE, short) else image.gray(short, SIGNATURE_SIDE)
        return blur(gray)
    }

    /**
     * Whether two signatures show the same picture: re-compression noise is allowed, a changed
     * number, QR code or face is not.
     */
    fun isSamePicture(a: GrayImage, b: GrayImage): Boolean {
        if (a.width != b.width || a.height != b.height) return false
        var total = 0L
        var worst = 0
        for (top in 0 until a.height step BLOCK) for (left in 0 until a.width step BLOCK) {
            var sum = 0
            for (y in top until min(top + BLOCK, a.height)) for (x in left until min(left + BLOCK, a.width)) {
                sum += abs(a.values[y * a.width + x] - b.values[y * a.width + x])
            }
            total += sum
            worst = max(worst, sum)
        }
        return total.toDouble() / a.values.size <= 3 && worst.toDouble() / (BLOCK * BLOCK) <= 14
    }

    /** 3 × 3 box blur: removes compression ringing around sharp edges, real changes survive it. */
    private fun blur(image: GrayImage): GrayImage {
        val (w, h) = image.width to image.height
        val out = IntArray(w * h)
        for (y in 0 until h) for (x in 0 until w) {
            var sum = 0
            for (dy in -1..1) for (dx in -1..1) {
                sum += image.values[(y + dy).coerceIn(0, h - 1) * w + (x + dx).coerceIn(0, w - 1)]
            }
            out[y * w + x] = sum / 9
        }
        return GrayImage(w, h, out)
    }

    // Similar shots

    private const val CELLS = 4
    private const val BINS = 8
    private const val COLOR_GRID = 4
    const val DESCRIPTOR_SIZE = CELLS * CELLS * BINS + COLOR_GRID * COLOR_GRID * 3

    /**
     * What a shot looks like: directions of its edges by area plus its colors by area, as a unit
     * vector in signed bytes. Two frames of one moment land close together even when the camera
     * moved a little between them.
     */
    fun sceneDescriptor(image: PixelImage): ByteArray {
        val side = 64
        val gray = image.gray(side, side).values
        val edges = FloatArray(CELLS * CELLS * BINS)
        val cell = side / CELLS.toFloat()
        for (y in 1 until side - 1) for (x in 1 until side - 1) {
            val i = y * side + x
            val dx = (gray[i + 1] - gray[i - 1]).toFloat()
            val dy = (gray[i + side] - gray[i - side]).toFloat()
            val magnitude = hypot(dx, dy)
            if (magnitude < 6) continue
            val angle = ((atan2(dy, dx) + PI) / PI * BINS).toFloat() % BINS
            val bin = angle.toInt().coerceIn(0, BINS - 1)
            // Each edge also counts for the neighbouring cells it's near: small shifts matter less.
            val cx = x / cell - 0.5f
            val cy = y / cell - 0.5f
            for (row in cy.toInt()..cy.toInt() + 1) for (column in cx.toInt()..cx.toInt() + 1) {
                if (row !in 0 until CELLS || column !in 0 until CELLS) continue
                val weight = max(0f, 1 - abs(cx - column)) * max(0f, 1 - abs(cy - row))
                edges[(row * CELLS + column) * BINS + bin] += sqrt(magnitude) * weight
            }
        }
        val colors = FloatArray(COLOR_GRID * COLOR_GRID * 3)
        image.forEachCell(COLOR_GRID, COLOR_GRID) { index, r, g, b ->
            val luma = 0.299f * r + 0.587f * g + 0.114f * b
            colors[index * 3] = luma
            colors[index * 3 + 1] = (b - luma) * 1.4f
            colors[index * 3 + 2] = (r - luma) * 1.4f
        }
        center(edges)
        for (channel in 0 until 3) center(colors, channel, 3, keepLevel = channel != 0)
        val out = ByteArray(DESCRIPTOR_SIZE)
        write(edges, out, 0, sqrt(0.6f))
        write(colors, out, edges.size, sqrt(0.4f))
        return out
    }

    /** Distance between two descriptors: 0 is identical, ~1.4 unrelated. */
    fun distance(a: ByteArray, b: ByteArray): Float {
        var sum = 0
        for (i in a.indices) {
            val d = a[i] - b[i]
            sum += d * d
        }
        return sqrt(sum.toFloat()) / 127f
    }

    private fun center(values: FloatArray, offset: Int = 0, step: Int = 1, keepLevel: Boolean = false) {
        if (keepLevel) return
        var sum = 0f
        var count = 0
        for (i in offset until values.size step step) { sum += values[i]; count++ }
        val mean = sum / count
        for (i in offset until values.size step step) values[i] -= mean
    }

    private fun write(values: FloatArray, out: ByteArray, offset: Int, weight: Float) {
        val norm = sqrt(values.sumOf { (it * it).toDouble() }).toFloat()
        if (norm < 1e-3f) return
        for (i in values.indices) out[offset + i] = (values[i] / norm * weight * 127).roundToInt().toByte()
    }

    // Quality

    /** Variance of the 4-neighbour Laplacian. Motion blur and missed focus drive it down. */
    fun sharpness(gray: GrayImage): Float = laplacian(gray, 1, 1, gray.width - 1, gray.height - 1)

    /**
     * Sharpness of the sharpest area. A portrait with a soft background or a clear sky is flat on
     * the whole but crisp somewhere; a smeared shot is soft everywhere.
     */
    fun peakSharpness(gray: GrayImage, tiles: Int = 6): Float {
        var peak = 0f
        val w = gray.width / tiles
        val h = gray.height / tiles
        if (w < 8 || h < 8) return sharpness(gray)
        for (row in 0 until tiles) for (column in 0 until tiles) {
            val left = max(1, column * w)
            val top = max(1, row * h)
            peak = max(peak, laplacian(gray, left, top, min(gray.width - 1, left + w), min(gray.height - 1, top + h)))
        }
        return peak
    }

    private fun laplacian(gray: GrayImage, left: Int, top: Int, right: Int, bottom: Int): Float {
        val v = gray.values
        val w = gray.width
        var sum = 0.0
        var squares = 0.0
        var count = 0
        for (y in top until bottom) for (x in left until right) {
            val i = y * w + x
            val value = (4 * v[i] - v[i - 1] - v[i + 1] - v[i - w] - v[i + w]).toDouble()
            sum += value
            squares += value * value
            count++
        }
        if (count == 0) return 0f
        val mean = sum / count
        return (squares / count - mean * mean).toFloat()
    }

    /**
     * How well a shot is exposed and how lively it is, 0…1: full range of tones, neither dark nor
     * blown out, with some color.
     */
    fun look(image: PixelImage): Float {
        var sum = 0.0
        var squares = 0.0
        var color = 0.0
        var clipped = 0
        val side = 48
        image.forEachCell(side, side) { _, r, g, b ->
            val luma = 0.299 * r + 0.587 * g + 0.114 * b
            sum += luma
            squares += luma * luma
            color += max(r, max(g, b)) - min(r, min(g, b))
            if (luma < 12 || luma > 246) clipped++
        }
        val count = side * side
        val mean = sum / count
        val spread = sqrt(max(0.0, squares / count - mean * mean))
        val exposure = 1 - min(1.0, abs(mean - 125) / 125)
        val contrast = min(1.0, spread / 65)
        val chroma = min(1.0, color / count / 70)
        return (0.4 * exposure + 0.35 * contrast + 0.25 * chroma - 0.5 * clipped / count).coerceIn(0.0, 1.0).toFloat()
    }
}

/** Disjoint sets, for turning matching pairs into groups. */
class UnionFind(count: Int) {
    private val parent = IntArray(count) { it }

    fun find(x: Int): Int {
        var root = x
        while (parent[root] != root) root = parent[root]
        var node = x
        while (parent[node] != root) node = parent[node].also { parent[node] = root }
        return root
    }

    fun union(a: Int, b: Int) {
        val (ra, rb) = find(a) to find(b)
        if (ra != rb) parent[max(ra, rb)] = min(ra, rb)
    }

    /** Groups of two and more. */
    fun clusters(): List<List<Int>> = parent.indices.groupBy(::find).values.filter { it.size > 1 }
}
