package com.example.gains_and_guide

import android.content.Context
import android.graphics.Bitmap
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
import kotlin.math.atan2

/** Runs on the camera executor. Each engine returns independent table rows. */
internal class LabelScanner(context: Context) : AutoCloseable {
    private val paddle = lazy { PaddleLabelOcr(context) }
    private val korean = lazy {
        TextRecognition.getClient(KoreanTextRecognizerOptions.Builder().build())
    }

    internal fun readKorean(bitmap: Bitmap): List<PaddleLabelOcr.Word> {
        val text = Tasks.await(korean.value.process(InputImage.fromBitmap(bitmap, 0)))
        return text.textBlocks.flatMap { block -> block.lines.flatMap { line ->
            val points = line.cornerPoints
            val angle = if (points != null && points.size >= 2)
                atan2((points[1].y - points[0].y).toFloat(), (points[1].x - points[0].x).toFloat())
            else 0f
            line.elements.mapNotNull { element ->
                val box = element.boundingBox ?: return@mapNotNull null
                PaddleLabelOcr.Word(element.text, PaddleLabelOcr.Box(
                    box.exactCenterX(), box.exactCenterY(), box.width().toFloat(), box.height().toFloat(), angle))
            }
        } }
    }

    fun scan(original: Bitmap, curved: Boolean, cancelled: () -> Boolean,
             quality: (String?) -> Unit): List<String> {
        val readings = mutableListOf<String>()
        fun add(image: Bitmap, words: List<PaddleLabelOcr.Word>) {
            val panel = LabelPhoto.region(image.width, image.height, words)
            readings.add(NutritionTable.read(LabelPhoto.inside(panel, words)))
        }
        val first = runCatching { paddle.value.read(original, cancelled = cancelled) }
        if (cancelled()) return emptyList()
        val words = first.getOrDefault(emptyList())
        val region = LabelPhoto.region(original.width, original.height, words)
        if (first.isSuccess) add(original, words)
        val crop = LabelPhoto.detail(original, region)
        try {
            quality(LabelPhoto.quality(crop))
            val flat = LabelPhoto.rectify(crop, region, words)
            try {
                // Keep colour for ML Kit. Its boxes can locate a panel missed
                // by the first pass, before the high resolution Paddle retry.
                val second = runCatching { readKorean(flat) }.getOrNull()
                if (cancelled()) return emptyList()
                if (second != null) add(flat, second)
                val inner = LabelPhoto.region(flat.width, flat.height, second.orEmpty())
                val detail = if (region.width() == original.width && region.height() == original.height &&
                    (inner.width() < flat.width || inner.height() < flat.height))
                    LabelPhoto.detail(flat, inner) else flat
                try {
                    val enhanced = LabelPhoto.enhance(detail, curved)
                    try {
                        runCatching { paddle.value.read(enhanced, detail = true, cancelled = cancelled) }
                            .getOrNull()?.let { add(enhanced, it) }
                    } finally {
                        enhanced.recycle()
                    }
                } finally {
                    if (detail !== flat) detail.recycle()
                }
            } finally {
                if (flat !== crop) flat.recycle()
            }
        } finally {
            if (crop !== original) crop.recycle()
        }
        check(readings.isNotEmpty())
        return readings.distinct()
    }

    override fun close() {
        if (korean.isInitialized()) korean.value.close()
        if (paddle.isInitialized()) paddle.value.close()
    }
}
