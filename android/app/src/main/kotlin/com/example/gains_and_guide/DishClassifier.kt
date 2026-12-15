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
import java.security.MessageDigest
import kotlin.math.sqrt

/** Open-vocabulary, single-dish ranking. Scores are cosine similarities, not probabilities. */
internal class DishClassifier(context: Context, private val catalog: List<String>) : AutoCloseable {
    companion object {
        private const val SIDE = 224
        private const val PLANE = SIDE * SIDE
        private const val DIM = 768
        fun catalog(context: Context) = context.assets.open("food/dishes.txt")
            .bufferedReader().use { it.readLines() }
    }

    private val vectors = context.assets.open("food/dishes.bin").use { stream ->
        val bytes = stream.readBytes()
        val hash = MessageDigest.getInstance("SHA-256").digest(catalog.joinToString("\n").toByteArray())
        require(bytes.copyOfRange(0, hash.size).contentEquals(hash))
        require((bytes.size-hash.size) % (DIM*4) == 0)
        val buffer = ByteBuffer.wrap(bytes, hash.size, bytes.size-hash.size)
            .order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
        FloatArray(buffer.remaining()).also { buffer.get(it) }
    }
    private val scores = FloatArray(vectors.size / DIM).also { require(it.size > catalog.size) }
    private val env = OrtEnvironment.getEnvironment()
    private val bitmap = Bitmap.createBitmap(SIDE, SIDE, Bitmap.Config.ARGB_8888)
    private val canvas = Canvas(bitmap)
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    private val pixels = IntArray(PLANE)
    private val rgb = ByteBuffer.allocateDirect(3 * PLANE * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
    private val embedding = FloatArray(DIM)
    private val session = OrtSession.SessionOptions().use { options ->
        options.setIntraOpNumThreads(3)
        options.setInterOpNumThreads(1)
        options.addConfigEntry("session.intra_op.allow_spinning", "0")
        env.createSession(context.assets.open("food/siglip2.onnx").use { it.readBytes() }, options)
    }
    private val tensor = OnnxTensor.createTensor(env, rgb, longArrayOf(1, 3, SIDE.toLong(), SIDE.toLong()))
    private val inputs = mapOf("pixel_values" to tensor)
    private val outputs = setOf("pooler_output")

    fun detect(source: Bitmap, rotation: Int): List<Map<String, Any>> {
        canvas.save()
        canvas.translate(SIDE / 2f, SIDE / 2f)
        canvas.rotate(rotation.toFloat())
        canvas.scale(SIDE.toFloat()/source.width, SIDE.toFloat()/source.height)
        canvas.drawBitmap(source, -source.width/2f, -source.height/2f, paint)
        canvas.restore()
        bitmap.getPixels(pixels, 0, SIDE, 0, 0, SIDE, SIDE)
        for (i in pixels.indices) {
            val color = pixels[i]
            rgb.put(i, (color ushr 16 and 255)/127.5f - 1f)
            rgb.put(i + PLANE, (color ushr 8 and 255)/127.5f - 1f)
            rgb.put(i + 2*PLANE, (color and 255)/127.5f - 1f)
        }
        session.run(inputs, outputs).use { result ->
            (result[0] as OnnxTensor).floatBuffer.get(embedding)
        }
        var magnitude = 0f
        for (v in embedding) magnitude += v*v
        magnitude = sqrt(magnitude)
        if (magnitude <= 0f || !magnitude.isFinite()) return emptyList()
        var background = -1f
        for (index in scores.indices) {
            var dot = 0f
            val start = index * DIM
            for (j in embedding.indices) dot += embedding[j] * vectors[start+j]
            scores[index] = dot / magnitude
            if (index >= catalog.size) background = maxOf(background, scores[index])
        }
        val best = catalog.indices.maxOf { scores[it] }
        // Do not force a food match on a wall, empty plate or text screen.
        if (best < .10f || best < background + .02f) return emptyList()
        return catalog.indices.filter { scores[it] >= maxOf(best-.02f, background+.015f, .09f) }
            .sortedByDescending { scores[it] }.take(3)
            .map { mapOf("dish" to it, "similarity" to scores[it].toDouble()) }
    }

    override fun close() {
        tensor.close()
        session.close()
        bitmap.recycle()
    }
}
