package com.example.gains_and_guide

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import java.io.ByteArrayOutputStream
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.tan

/** Geometry and lighting corrections for one exposure, entirely in memory. */
internal object LabelPhoto {
    fun upright(source: Bitmap, rotation: Int): Bitmap {
        val scale = minOf(1f, 4096f / maxOf(source.width, source.height))
        if (rotation == 0 && scale == 1f) return source
        val matrix = Matrix().apply {
            postScale(scale, scale)
            postRotate(rotation.toFloat())
        }
        return Bitmap.createBitmap(source, 0, 0, source.width, source.height, matrix, true)
    }

    fun preview(image: Bitmap): ByteArray {
        val scale = minOf(1f, 1440f / maxOf(image.width, image.height))
        val small = Bitmap.createScaledBitmap(image,
            (image.width * scale).roundToInt(), (image.height * scale).roundToInt(), true)
        return try {
            ByteArrayOutputStream().use {
                small.compress(Bitmap.CompressFormat.JPEG, 90, it)
                it.toByteArray()
            }
        } finally {
            if (small !== image) small.recycle()
        }
    }

    private val anchor = Regex("영양정보|영양성분(?!기준)|총내용량|나트[륨름]|탄수화[물믈]|단백질|지방|당류|콜레스테롤|kcal", RegexOption.IGNORE_CASE)
    private val value = Regex("""\d+(?:[.,]\d+)?(?:mg|g|ml|㎎|㎖|%)""", RegexOption.IGNORE_CASE)

    // Keep nearby numeric columns and the serving header. If the first pass
    // has too little evidence, retry the full frame instead of guessing a crop.
    fun region(w: Int, h: Int, words: List<PaddleLabelOcr.Word>): android.graphics.Rect {
        val all = android.graphics.Rect(0, 0, w, h)
        val candidates = words.filter { anchor.containsMatchIn(it.text.replace(" ", "")) }
        if (candidates.size < 2) return all
        // Isolated claims on the front of the package must not expand the panel.
        val height = candidates.map { it.box.height }.sorted()[candidates.size / 2]
        val hits = candidates.map { a ->
            candidates.filter { b ->
                abs(a.box.y - b.box.y) <= 16 * height &&
                    abs(a.box.x - b.box.x) <= 24 * height + (a.box.width + b.box.width) / 2
            }
        }.maxBy { it.size }
        if (hits.size < 2) return all
        val unit = hits.map { it.box.height }.sorted()[hits.size / 2].roundToInt()
        val bounds = android.graphics.Rect()
        fun include(box: PaddleLabelOcr.Box) {
            bounds.union((box.x - box.width/2).toInt(), (box.y - box.height/2).toInt(),
                (box.x + box.width/2).toInt(), (box.y + box.height/2).toInt())
        }
        hits.forEach { include(it.box) }
        val nearby = Rect(bounds).apply { inset(-14*unit, -3*unit) }
        for ((text, box) in words) {
            if (nearby.contains(box.x.toInt(), box.y.toInt()) &&
                value.containsMatchIn(text.replace(" ", ""))) include(box)
        }
        bounds.inset(-2*unit, -2*unit)
        if (!bounds.intersect(all) || bounds.width() < 64 || bounds.height() < 64) return all
        return bounds
    }

    fun inside(region: Rect, words: List<PaddleLabelOcr.Word>) =
        words.filter { region.contains(it.box.x.toInt(), it.box.y.toInt()) }

    // Estimate top and bottom slopes independently. Require multiple long lines
    // on both sides of the midpoint before applying a projective correction.
    fun rectify(image: Bitmap, region: Rect, words: List<PaddleLabelOcr.Word>): Bitmap {
        val boxes = inside(region, words).map { it.box }.filter { it.width >= 3 * it.height }
        val (top, bottom) = boxes.partition { it.y < region.exactCenterY() }
        if (minOf(top.size, bottom.size) < 2) return image
        fun slope(group: List<PaddleLabelOcr.Box>): Float? {
            val angles = group.map { it.angle }.sorted()
            val middle = (angles[(angles.size-1)/2] + angles[angles.size/2]) / 2
            if (angles.count { abs(it - middle) < .04f } < maxOf(2, angles.size * 2 / 3)) return null
            return tan(middle)
        }
        val a = slope(top) ?: return image
        val b = slope(bottom) ?: return image
        val w = image.width.toFloat()
        val h = image.height.toFloat()
        if (maxOf(abs(a), abs(b)) < .02f || abs(a-b)*w > .35f*h || maxOf(abs(a),abs(b))*w > .55f*h) return image
        val dy1 = a*w/2
        val dy2 = b*w/2
        val source = floatArrayOf(0f,-dy1, w,dy1, w,h+dy2, 0f,h-dy2)
        val target = floatArrayOf(0f,0f, w,0f, w,h, 0f,h)
        val matrix = Matrix()
        if (!matrix.setPolyToPoly(source, 0, target, 0, 4)) return image
        return Bitmap.createBitmap(image.width, image.height, Bitmap.Config.ARGB_8888).also {
            val canvas = Canvas(it)
            canvas.drawColor(Color.WHITE)
            canvas.drawBitmap(image, matrix, Paint(Paint.FILTER_BITMAP_FLAG))
        }
    }

    fun detail(image: Bitmap, region: android.graphics.Rect): Bitmap {
        val longest = maxOf(region.width(), region.height())
        val scale = minOf(2f, 2400f / longest)
        return Bitmap.createBitmap(image, region.left, region.top, region.width(), region.height(),
            Matrix().apply { setScale(scale, scale) }, true)
    }

    // Look for a localized clipped patch with darker surroundings, and for
    // edges spread over several pixels. A plain white panel alone is not glare.
    fun quality(image: Bitmap): String? {
        val w = image.width
        val h = image.height
        if (minOf(w,h) < 64) return null
        val stride = maxOf(1, minOf(w,h)/500)
        val tiles = IntArray(100)
        val sums = IntArray(100)
        val totals = IntArray(100)
        val row = IntArray(w)
        val luma = IntArray(w)
        var detail = 0
        var crisp = 0
        for (y in 0 until h step stride) {
            image.getPixels(row, 0, w, 0, y, w, 1)
            for (x in row.indices) {
                val p = row[x]
                val v = ((p shr 16 and 255) * 3 + (p shr 8 and 255) * 6 + (p and 255)) / 10
                luma[x] = v
                val tile = y*10/h*10 + x*10/w
                sums[tile] += v
                totals[tile]++
                if (v >= 251) tiles[tile]++
                if (x >= 6 && abs(v - luma[x-6]) > 36) {
                    detail++
                    if (abs(v - luma[x-1]) > 22) crisp++
                }
            }
        }
        for (i in 11..88) {
            if (i%10 !in 1..8 || tiles[i] < totals[i]*.62) continue
            val neighbors = listOf(i-10, i+10, i-1, i+1)
            if (neighbors.count { sums[it] < 204 * totals[it] } >= 2 &&
                tiles.sum() < totals.sum() * .32) return "glare"
        }
        return if (detail > 150 && crisp < detail * .035) "blur" else null
    }

    // A centered cylindrical label is compressed horizontally at its edges.
    // Resample from the projected arc, preserving the center's pixel scale.
    private fun columns(width: Int, curved: Boolean): FloatArray {
        if (!curved) return FloatArray(width) { it.toFloat() }
        val angle = 1.15
        val span = sin(angle)
        val output = (width * angle / span).roundToInt()
        return FloatArray(output) { i ->
            val position = 2.0 * i / (output - 1) - 1.0
            ((1.0 + sin(position * angle) / span) * (width - 1) / 2)
                .toFloat().coerceIn(0f, width - 1f)
        }
    }

    /** Sliding local RGB means remove broad shadows. Use the strongest channel
     * difference so colored lettering with similar luminance still stands out. */
    fun enhance(image: Bitmap, curved: Boolean): Bitmap {
        val w = image.width
        val h = image.height
        val columns = columns(w, curved)
        val result = Bitmap.createBitmap(columns.size, h, Bitmap.Config.ARGB_8888)
        val radius = (minOf(w, h) / 50).coerceIn(12, 48)
        val red = IntArray(w)
        val green = IntArray(w)
        val blue = IntArray(w)
        val row = IntArray(w)
        val out = IntArray(columns.size)
        val contrast = ByteArray(w * h)
        var skew = 0L
        fun accumulate(y: Int, sign: Int) {
            if (y !in 0 until h) return
            image.getPixels(row, 0, w, 0, y, w, 1)
            for (x in row.indices) {
                val pixel = row[x]
                red[x] += sign * (pixel shr 16 and 255)
                green[x] += sign * (pixel shr 8 and 255)
                blue[x] += sign * (pixel and 255)
            }
        }
        for (y in 0 until radius) accumulate(y, 1)
        for (y in 0 until h) {
            accumulate(y + radius, 1)
            accumulate(y - radius - 1, -1)
            image.getPixels(row, 0, w, 0, y, w, 1)
            val height = minOf(y + radius + 1, h) - maxOf(y - radius, 0)
            var r = 0
            var g = 0
            var b = 0
            for (x in -radius until w) {
                val add = x + radius
                val remove = x - radius - 1
                if (add < w) {
                    r += red[add]; g += green[add]; b += blue[add]
                }
                if (remove >= 0) {
                    r -= red[remove]; g -= green[remove]; b -= blue[remove]
                }
                if (x < 0) continue
                val count = height * (minOf(add + 1, w) - maxOf(remove + 1, 0))
                val pixel = row[x]
                val dr = (pixel shr 16 and 255) - r / count
                val dg = (pixel shr 8 and 255) - g / count
                val db = (pixel and 255) - b / count
                val rg = if (abs(dr) >= abs(dg)) dr else dg
                val delta = (if (abs(rg) >= abs(db)) rg else db).coerceIn(-100, 100)
                contrast[y * w + x] = delta.toByte()
                // Only use the center to infer which side of the local
                // background represents lettering. Ignore packaging edges.
                if (x in w/5 until w-w/5 && y in h/5 until h-h/5) {
                    skew += delta * delta * delta
                }
            }
        }
        // Taking the absolute difference would also darken the background
        // around narrow strokes, joining adjacent Korean glyphs.
        val polarity = if (skew > 0) 1 else -1
        for (y in 0 until h) {
            for (x in out.indices) {
                val source = columns[x]
                val left = source.toInt()
                val i = y * w + left
                val a = contrast[i].toInt()
                val b = if (left+1 < w) contrast[i+1].toInt() else a
                val delta = (a + (b-a)*(source-left)).roundToInt() * polarity
                val gray = (255 - (delta - 4) * 6).coerceIn(0, 255)
                out[x] = -0x1000000 or (gray * 0x010101)
            }
            result.setPixels(out, 0, out.size, 0, y, out.size, 1)
        }
        return result
    }
}
