package com.example.gains_and_guide

import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.MultiFormatReader
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.ReaderException
import com.google.zxing.common.HybridBinarizer
import java.nio.ByteBuffer

/** Decode a band around the viewfinder centre from CameraX's luminance plane. */
internal class ProductBarcode {
    private val reader = MultiFormatReader().apply {
        setHints(mapOf(DecodeHintType.TRY_HARDER to true, DecodeHintType.POSSIBLE_FORMATS to listOf(
            BarcodeFormat.EAN_13, BarcodeFormat.EAN_8, BarcodeFormat.UPC_A
        )))
    }
    private var pixels = ByteArray(0)

    fun decode(buffer: ByteBuffer, width: Int, height: Int, stride: Int,
               pixelStride: Int, rotation: Int): String? {
        // One-dimensional readers also check the reverse direction.
        val vertical = rotation % 180 != 0
        val length = if (vertical) height else width
        val across = if (vertical) width else height
        // Sample across the guide instead of copying hundreds of adjacent
        // rows. ZXing visits these scanlines from the centre outwards.
        val band = minOf(41, across)
        val span = maxOf(180, across * 38 / 100).coerceAtMost(across)
        if (pixels.size != length * band) pixels = ByteArray(length * band)
        val start = buffer.position()
        for (i in 0 until band) {
            val line = (across - span) / 2 + i * (span - 1) / maxOf(1, band - 1)
            val base = start + line * if (vertical) pixelStride else stride
            val step = if (vertical) stride else pixelStride
            for (j in 0 until length) pixels[i * length + j] = buffer.get(base + j * step)
        }
        fun scan(margin: Int): String? {
            val source = PlanarYUVLuminanceSource(pixels, length, band, margin, 0,
                length - 2 * margin, band, false)
            return try {
                reader.decodeWithState(BinaryBitmap(HybridBinarizer(source))).text
            } catch (_: ReaderException) {
                null
            } finally {
                reader.reset()
            }
        }
        // Local histogram for a small code, full width for a close-up.
        return scan(length / 5) ?: scan(0)
    }
}
