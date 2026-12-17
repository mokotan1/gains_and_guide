package com.example.gains_and_guide

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.text.Normalizer
import kotlin.math.*

/** PP-OCRv6 Small DB detector + Korean v5 CTC recognizer. Camera worker only. */
internal class PaddleLabelOcr(context: Context) : AutoCloseable {
    private val env = OrtEnvironment.getEnvironment()
    private val assets = context.applicationContext.assets
    private val symbols = assets.open("ocr/ko.txt").bufferedReader().use { it.readLines() } + " "
    private fun session(name: String) = OrtSession.SessionOptions().use { options ->
        options.setIntraOpNumThreads(3)
        options.setInterOpNumThreads(1)
        options.addConfigEntry("session.intra_op.allow_spinning", "0")
        options.setMemoryPatternOptimization(false)
        env.createSession(assets.open("ocr/$name.onnx").use { it.readBytes() }, options)
    }
    private val detector = session("det")
    private val recognizer = try { session("ko") } catch (e: Exception) { detector.close(); throw e }
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    private val maxSide = 1600
    private val input = ByteBuffer.allocateDirect(3 * maxSide * maxSide * 4)
        .order(ByteOrder.nativeOrder()).asFloatBuffer()
    private val row = IntArray(maxSide)
    private val means = floatArrayOf(.485f, .456f, .406f)
    private val deviations = floatArrayOf(.229f, .224f, .225f)
    private val detScale = Array(3) { c -> FloatArray(256) { (it / 255f - means[c]) / deviations[c] } }
    private val recScale = Array(3) { FloatArray(256) { it / 127.5f - 1f } }

    private fun put(image: Bitmap, batch: Int, scale: Array<FloatArray>) {
        val w = image.width
        val n = w * image.height
        for (y in 0 until image.height) {
            image.getPixels(row, 0, w, 0, y, w, 1)
            var i = batch * 3 * n + y * w
            for (x in 0 until w) {
                val pixel = row[x]
                input.put(i, scale[0][pixel and 255])
                input.put(i + n, scale[1][pixel ushr 8 and 255])
                input.put(i + n * 2, scale[2][pixel ushr 16 and 255])
                i++
            }
        }
    }

    private fun run(model: OrtSession, count: Int, w: Int, h: Int): FloatBuffer {
        input.rewind()
        input.limit(count * 3 * w * h)
        val shape = longArrayOf(count.toLong(), 3, h.toLong(), w.toLong())
        return try {
            OnnxTensor.createTensor(env, input, shape).use { tensor ->
                model.run(mapOf(model.inputNames.single() to tensor)).use {
                    (it[0] as OnnxTensor).floatBuffer
                }
            }
        } finally {
            input.clear()
        }
    }

    data class Box(val x: Float, val y: Float, val width: Float, val height: Float, val angle: Float)
    data class Word(val text: String, val box: Box)

    // Extract connected text regions from the DB probability map. Fit a rotated
    // rectangle to each line and restore the margin removed by the detector.
    private fun detect(image: Bitmap, detail: Boolean): List<Box> {
        val side = if (detail) maxSide else 960
        val scale = side.toFloat() / max(image.width, image.height)
        fun dimension(n: Int) = (n * scale / 32).roundToInt().coerceIn(1, side / 32) * 32
        val w = dimension(image.width)
        val h = dimension(image.height)
        val small = Bitmap.createScaledBitmap(image, w, h, true)
        put(small, 0, detScale)
        if (small !== image) small.recycle()
        val scores = run(detector, 1, w, h)
        check(scores.remaining() == w * h)
        val pixels = IntArray(w * h)
        val boxes = mutableListOf<Box>()
        val sx = image.width.toFloat() / w
        val sy = image.height.toFloat() / h
        for (i in pixels.indices) {
            if (scores[i] < .2f) continue
            var sum = scores[i]
            scores.put(i, 0f)
            var count = 1
            pixels[0] = i
            var cursor = 0
            var xx = 0.0; var xy = 0.0; var yy = 0.0
            var mx = 0.0; var my = 0.0
            while (cursor < count) {
                val index = pixels[cursor++]
                val x = index % w
                val y = index / w
                mx += x; my += y; xx += x*x; xy += x*y; yy += y*y
                for (v in max(0, y-1)..min(h-1, y+1)) {
                    for (u in max(0, x-1)..min(w-1, x+1)) {
                        val j = v*w + u
                        if (scores[j] < .2f) continue
                        sum += scores[j]
                        scores.put(j, 0f)
                        pixels[count++] = j
                    }
                }
            }
            if (count < 10 || sum / count < .45f) continue
            val delta = xx - yy - (mx*mx - my*my)/count
            val theta = if (delta > 0) atan2(2*(xy - mx*my/count), delta) / 2 else 0.0
            val angle = if (abs(theta) < .48) theta.toFloat() else 0f
            val c = cos(angle); val s = sin(angle)
            var left = Float.MAX_VALUE; var top = Float.MAX_VALUE
            var right = -left; var bottom = -top
            for (j in 0 until count) {
                val x = pixels[j] % w
                val y = pixels[j] / w
                val u = c*x + s*y
                val v = c*y - s*x
                left = min(left, u); right = max(right, u)
                top = min(top, v); bottom = max(bottom, v)
            }
            val bw = right-left+1; val bh = bottom-top+1
            if (bh < 3 || bw < 3 || bh > bw*3) continue
            val pad = 1.4f * bw * bh / (bw + bh)
            val u = (left+right)/2; val v = (top+bottom)/2
            boxes.add(Box((u*c-v*s)*sx, (u*s+v*c)*sy, (bw+pad)*sx, (bh+pad)*sy, angle))
        }
        // Bound latency for packages covered with dense unrelated text.
        return boxes.sortedByDescending { it.height }.take(80)
    }

    // A short token's apparent slope is often the descender of "g".
    // Check its last two separated ink runs in the rectified crop. A real
    // trailing 9 shares the same baseline and must stay numeric.
    private fun hasDescender(image: Bitmap, width: Int): Boolean {
        val pixels = IntArray(width * 48)
        image.getPixels(pixels, 0, width, 0, 0, width, 48)
        val hist = IntArray(256)
        for (i in pixels.indices) {
            val p = pixels[i]
            pixels[i] = ((p shr 16 and 255) * 3 + (p shr 8 and 255) * 6 + (p and 255)) / 10
            hist[pixels[i]]++
        }
        fun percentile(n: Int): Int {
            var remaining = n
            for (i in hist.indices) { remaining -= hist[i]; if (remaining <= 0) return i }
            return 255
        }
        val low = percentile(pixels.size / 16)
        val high = percentile(pixels.size * 15 / 16)
        if (high - low < 45) return false
        val mid = (high + low) / 2
        val dark = percentile(pixels.size/2) > mid
        val glyphs = mutableListOf<IntRange>()
        var top = 48; var bottom = 0; var start = 0
        for (x in 0..width) {
            var ink = false
            if (x < width) for (y in 1..46) {
                if ((pixels[y*width+x] < mid) == dark) {
                    top = min(top, y); bottom = max(bottom, y)
                    ink = true
                }
            }
            if (!ink) {
                if (x-start >= 5 && bottom-top >= 10) glyphs.add(top..bottom)
                top = 48; bottom = 0; start = x+1
            }
        }
        if (glyphs.size < 2) return false
        val a = glyphs[glyphs.size - 2]
        val b = glyphs.last()
        val h = a.last - a.first + 1f
        return (b.first-a.first)/h in .12f.. .45f && (b.last-a.last)/h in .12f.. .45f
    }

    private fun decode(data: FloatBuffer, steps: Int): String {
        val classes = symbols.size + 1
        var last = 0
        var confidence = 0f
        var length = 0
        val text = StringBuilder()
        repeat(steps) {
            var best = 0
            var probability = data.get()
            for (index in 1 until classes) {
                val value = data.get()
                if (value > probability) { best = index; probability = value }
            }
            if (best != 0 && best != last) {
                text.append(symbols[best - 1])
                confidence += probability
                length++
            }
            last = best
        }
        if (length == 0 || confidence / length < .55f) return ""
        return Normalizer.normalize(text.toString(), Normalizer.Form.NFC).trim()
    }

    fun read(image: Bitmap, detail: Boolean = false, cancelled: () -> Boolean = { false }): List<Word> {
        val words = mutableListOf<Word>()
        val boxes = detect(image, detail)
        val slopes = boxes.filter { it.width > 2.3f * it.height }.map { it.angle }.sorted()
        val slope = slopes.getOrNull(slopes.size / 2) ?: 0f
        for (batch in boxes.sortedBy { it.width / it.height }.chunked(4)) {
            if (cancelled()) break
            val width = (ceil(48 * batch.maxOf { it.width / it.height } / 32).toInt() * 32)
                .coerceIn(160, 768)
            val strip = Bitmap.createBitmap(width, 48, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(strip)
            val descenders = BooleanArray(batch.size)
            for ((i, box) in batch.withIndex()) {
                val lineWidth = min(width.toFloat(), 48 * box.width / box.height)
                canvas.drawColor(0xff808080.toInt())
                canvas.save()
                canvas.clipRect(0f, 0f, lineWidth, 48f)
                canvas.translate(lineWidth / 2, 24f)
                canvas.scale(lineWidth / box.width, 48 / box.height)
                val angle = if (box.width < box.height * 2.3f) slope else box.angle
                canvas.rotate(-angle * 180f / PI.toFloat())
                canvas.drawBitmap(image, -box.x, -box.y, paint)
                canvas.restore()
                if (lineWidth < 240f) descenders[i] = hasDescender(strip, lineWidth.toInt())
                put(strip, i, recScale)
            }
            strip.recycle()
            val output = run(recognizer, batch.size, width, 48)
            val rowSize = batch.size * (symbols.size + 1)
            check(output.remaining() % rowSize == 0) { "Unexpected OCR vocabulary: ${output.remaining()} / $rowSize" }
            val steps = output.remaining() / rowSize
            for ((i, box) in batch.withIndex()) {
                val raw = decode(output, steps)
                val text = if (descenders[i] && raw.matches(Regex("""\d+(?:[.,]\d+)?\s*9""")))
                    raw.dropLast(1).trimEnd() + "g" else raw
                if (text.isNotEmpty()) words.add(Word(text, box))
            }
        }
        return words
    }

    override fun close() {
        recognizer.close()
        detector.close()
    }
}
