package com.cleanme.core.compress

import java.io.ByteArrayInputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CompressionTest {
    private fun probe(codec: VideoProbe.Codec, megabits: Double, width: Int = 3840, height: Int = 2160) = VideoProbe(codec, width, height, 30.0, megabits * 1e6, false, 60_000)

    @Test
    fun `lossless keeps the frame and never promises more than it gives`() {
        val probe = probe(VideoProbe.Codec.H264, 50.0)
        val plan = VideoPlan.make(probe, 375_000_000, VideoMode.Lossless)!!
        assertEquals(3840 to 2160, plan.width to plan.height)
        assertTrue(plan.estimatedBytes in 1 until 375_000_000)
    }

    @Test
    fun `a video already light stays as it is`() = assertNull(VideoPlan.make(probe(VideoProbe.Codec.Hevc, 8.0), 60_000_000, VideoMode.Lossless))

    @Test
    fun `a deep cut lowers the resolution, to even sides`() {
        val plan = VideoPlan.make(probe(VideoProbe.Codec.H264, 20.0), 150_000_000, VideoMode.Reduced(0.8))!!
        assertTrue(plan.shortSide < 2160)
        assertEquals(0, plan.width % 2 + plan.height % 2)
    }

    @Test
    fun `more cut, smaller file`() {
        val sizes = listOf(0.2, 0.5, 0.8).map { VideoPlan.make(probe(VideoProbe.Codec.H264, 50.0), 375_000_000, VideoMode.Reduced(it))!!.estimatedBytes }
        assertEquals(sizes.sortedDescending(), sizes)
    }

    @Test
    fun `turning the motion off keeps the packet's length`() {
        val xmp = """<x GCamera:MotionPhoto="1" GCamera:MotionPhotoPresentationTimestampUs="1500"/>"""
        val still = MotionXmp.withoutMotion(xmp)
        assertEquals(xmp.length, still.length)
        assertTrue("MotionPhoto=\"0\"" in still)
        assertEquals(1500L, MotionXmp.timestamp(xmp))
    }

    @Test
    fun `metadata survives a rewrite of the picture`() {
        // The smallest thing that still is a JPEG: a start, a scan and an end.
        val jpeg = byteArrayOf(-1, 0xD8.toByte(), -1, 0xDA.toByte(), 0, 2, 7, 7, -1, 0xD9.toByte())
        val xmp = """<x:xmpmeta GCamera:MotionPhoto="0"/>"""
        val written = JpegSegments.write(jpeg, "Exif\u0000\u0000II*".encodeToByteArray(), xmp)
        val read = JpegSegments.read(ByteArrayInputStream(written))
        assertNotNull(read)
        assertEquals(xmp, read!!.xmp)
        assertNotNull(read.exif)
        assertFalse(written.contentEquals(jpeg))
    }
}
