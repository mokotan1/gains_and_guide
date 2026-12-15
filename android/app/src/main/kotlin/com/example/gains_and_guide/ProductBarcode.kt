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
        setHints(mapOf(DecodeHintType.POSSIBLE_FORMATS to listOf(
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
        val band = minOf(180, across)
        if (pixels.size != length * band) pixels = ByteArray(length * band)
        val start = buffer.position()
        for (i in 0 until band) {
            val line = (across - band) / 2 + i
            val base = start + line * if (vertical) pixelStride else stride
            val step = if (vertical) stride else pixelStride
            for (j in 0 until length) pixels[i * length + j] = buffer.get(base + j * step)
        }
        val source = PlanarYUVLuminanceSource(pixels, length, band, 0, 0, length, band, false)
        return try {
            reader.decodeWithState(BinaryBitmap(HybridBinarizer(source))).text
        } catch (_: ReaderException) {
            null
        } finally {
            reader.reset()
        }
    }
}
