package com.example.gains_and_guide

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.system.measureTimeMillis

class FoodCameraTest {
    @Test fun extendedFoodCatalogAndBackgroundRejection() {
        val inst = InstrumentationRegistry.getInstrumentation()
        val catalog = DishClassifier.catalog(inst.targetContext)
        val labels = catalog.map { it.substringBefore('|') }
        assertTrue(labels.toSet().size == catalog.size && labels.size >= 200)
        assertTrue(labels.containsAll(listOf("김밥", "닭가슴살", "비빔밥", "삶은 달걀")))
        DishClassifier(inst.targetContext, catalog).use { model ->
            fun verify(image: Bitmap, expected: String?) {
                val elapsed = measureTimeMillis {
                    val results = model.detect(image, 0)
                    val matches = results.map { labels[it["dish"] as Int] }
                    assertTrue("$expected: $matches $results",
                        if (expected == null) matches.isEmpty() else matches.firstOrNull() == expected)
                }
                android.util.Log.i("FoodCameraTest", "Dish $expected: $elapsed ms")
                image.recycle()
            }
            verify(inst.context.assets.open("Banana-Single.jpg").use {
                BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = 4 })!!
            }, "바나나")
            verify(Bitmap.createBitmap(360, 480, Bitmap.Config.ARGB_8888).apply {
                eraseColor(Color.WHITE)
            }, null)
            // Optional local fixtures stay outside the source tree and production APK.
            inst.context.assets.list("dishTests")?.filter { it.endsWith(".jpg") }?.forEach { file ->
                verify(inst.context.assets.open("dishTests/$file").use {
                    BitmapFactory.decodeStream(it)!!
                }, file.substringBefore('.'))
            }
        }
    }

    @Test fun cropsNutritionAreaAndKeepsAmountColumn() {
        val image = Bitmap.createBitmap(4000, 3000, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image)
        canvas.drawColor(Color.WHITE)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 65f; color = Color.BLACK }
        listOf("영양정보", "총 내용량 40 g", "열량 175 kcal", "나트륨 240 mg",
            "탄수화물 23 g", "단백질 7 g").forEachIndexed { i, text ->
            canvas.drawText(text, 1340f, 810f+i*132f, paint)
        }
        val start = android.os.SystemClock.elapsedRealtime()
        PaddleLabelOcr(InstrumentationRegistry.getInstrumentation().targetContext).use { ocr ->
            val words = ocr.read(image)
            val bounds = LabelPhoto.region(4000, 3000, words)
            assertTrue("Missing label $bounds $words", bounds.width() < 3000 &&
                bounds.contains(1350, 790) && bounds.contains(1500, 1450))
            val crop = LabelPhoto.detail(image, bounds)
            assertTrue(crop.width > bounds.width())
            val corrected = LabelPhoto.enhance(crop, false)
            val text = NutritionTable.read(ocr.read(corrected)).replace(" ", "")
            assertTrue(text, "175" in text && "단백질7g" in text && "나트륨240mg" in text)
            android.util.Log.i("FoodCameraTest", "12MP two passes: " +
                (android.os.SystemClock.elapsedRealtime() - start) + " ms")
            corrected.recycle()
            crop.recycle()
        }
        image.recycle()
        assertTrue(LabelPhoto.region(4000, 3000, emptyList()).width() == 4000)
    }

    @Test fun warnsOnlyForLocalizedGlareAndSoftEdges() {
        val image = Bitmap.createBitmap(500, 500, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image)
        val paint = Paint().apply { color = Color.WHITE }
        canvas.drawColor(Color.WHITE)
        assertTrue(LabelPhoto.quality(image) == null)
        canvas.drawColor(Color.DKGRAY)
        canvas.drawRect(200f, 100f, 250f, 400f, paint)
        assertTrue(LabelPhoto.quality(image) == "glare")
        val gradient = IntArray(500) { x ->
            val v = 40 + kotlin.math.abs(x%40 - 20) * 8
            Color.rgb(v, v, v)
        }
        for (y in 0..499) image.setPixels(gradient, 0, 500, 0, y, 500, 1)
        val warning = LabelPhoto.quality(image)
        assertTrue("Gradient returned $warning", warning == "blur")
        image.recycle()
    }

    @Test fun missingColumnDoesNotShiftRemainingValues() {
        val cells = listOf(
            NutritionTable.Cell("나트륨", 90f, 50f, 30f),
            NutritionTable.Cell("당류", 250f, 50f, 30f),
            NutritionTable.Cell("단백질", 410f, 51f, 30f),
            NutritionTable.Cell("220", 72f, 104f, 30f),
            NutritionTable.Cell("mg", 122f, 104f, 30f),
            NutritionTable.Cell("7g", 411f, 103f, 30f),
        )
        val text = NutritionTable.rows(cells.shuffled())
        assertTrue(text, text == "나트륨 220mg\n단백질 7g")
    }

    @Test fun readsHorizontalAndVerticalTables() {
        val image = Bitmap.createBitmap(1280, 800, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image)
        canvas.drawColor(Color.WHITE)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = 46f; color = Color.BLACK; textAlign = Paint.Align.CENTER
        }
        listOf("나트륨", "탄수화물", "당류", "단백질").forEachIndexed { i, label ->
            val x = 180f + i * 300f
            canvas.drawText(label, x, 115f, paint)
            canvas.drawText(listOf("320 mg", "23 g", "12 g", "7 g")[i], x, 205f, paint)
        }
        listOf("지방", "포화지방", "콜레스테롤").forEachIndexed { i, label ->
            val y = 410f + i * 102f
            canvas.drawText(label, 200f, y, paint)
            canvas.drawText(listOf("5 g", "2 g", "15 mg")[i], 635f, y, paint)
            canvas.drawText(listOf("9%", "13%", "5%")[i], 1000f, y, paint)
        }
        val ocr = PaddleLabelOcr(InstrumentationRegistry.getInstrumentation().targetContext)
        try {
            val result = ocr.read(image)
            val text = NutritionTable.read(result).replace(" ", "")
            val expected = listOf("나트륨320mg", "탄수화물23g", "당류12g", "단백질7g",
                "지방5g", "포화지방2g", "콜레스테롤15mg")
            android.util.Log.i("FoodCameraTest", "Table pairs: raw=" +
                expected.count { result.joinToString("") { it.text }.replace(" ", "").contains(it) } +
                ", by position=" + expected.count { text.contains(it) })
            assertTrue("$text / $result", expected.all { text.contains(it) })
        } finally {
            ocr.close()
            image.recycle()
        }
    }

    @Test fun keepsRealTrailingNines() {
        val image = Bitmap.createBitmap(1024, 300, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image)
        canvas.drawColor(Color.WHITE)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 46f; color = Color.BLACK }
        val numbers = listOf("19", "79", "239", "129")
        numbers.forEachIndexed { i, number -> canvas.drawText(number, 65f + i * 230f, 150f, paint) }
        val ocr = PaddleLabelOcr(InstrumentationRegistry.getInstrumentation().targetContext)
        try {
            val result = ocr.read(image)
            val text = NutritionTable.read(result)
            assertTrue(text, numbers.all { it in text } && !text.contains('g'))
        } finally {
            ocr.close()
            image.recycle()
        }
    }

    @Test fun readsEanOnPaddedAndRotatedCameraFrames() {
        val reader = ProductBarcode()
        val code = "8801234567893"
        val bars = com.google.zxing.oned.EAN13Writer().encode(code,
            com.google.zxing.BarcodeFormat.EAN_13, 660, 240)
        for (vertical in listOf(false, true)) {
            val w = if (vertical) bars.height else bars.width
            val h = if (vertical) bars.width else bars.height
            val buffer = java.nio.ByteBuffer.allocate((w + 12) * h)
            for (y in 0 until h) for (x in 0 until w) {
                val black = if (vertical) bars[y, x] else bars[x, y]
                buffer.put(y * (w + 12) + x, (if (black) 0 else 255).toByte())
            }
            assertTrue(reader.decode(buffer, w, h, w + 12, 1,
                if (vertical) 90 else 0) == code)
        }
    }

    @Test fun correctsCurvedLowContrastPhotoOffline() {
        val original = Bitmap.createBitmap(1280, 960, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(original)
        canvas.drawColor(Color.rgb(111, 77, 67))
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = 56f
            color = Color.rgb(116, 80, 165)
        }
        listOf("영양정보", "총 내용량 250 ml", "열량 135 kcal", "단백질 12 g",
            "나트륨 180 mg", "탄수화물 15 g", "지방 3 g").forEachIndexed { i, text ->
            canvas.drawText(text, 162f, 116f + i * 106f, paint)
        }
        val projection = Bitmap.createBitmap(1000, original.height, Bitmap.Config.ARGB_8888)
        val row = IntArray(original.width)
        val warped = IntArray(projection.width)
        for (y in 0 until original.height) {
            original.getPixels(row, 0, row.size, 0, y, row.size, 1)
            for (x in warped.indices) {
                val offset = (x * 2.0 / warped.lastIndex - 1.0) * kotlin.math.sin(1.15)
                val u = (kotlin.math.asin(offset) / 1.15 + 1.0) / 2
                warped[x] = row[(u * row.lastIndex).toInt().coerceIn(row.indices)]
            }
            projection.setPixels(warped, 0, warped.size, 0, y, warped.size, 1)
        }
        val enhanced = LabelPhoto.enhance(projection, true)
        val ocr = PaddleLabelOcr(InstrumentationRegistry.getInstrumentation().targetContext)
        try {
            val expected = listOf("단백질12g", "나트륨180mg", "탄수화물15g", "지방3g")
            val raw = NutritionTable.read(ocr.read(projection)).replace(" ", "")
            val corrected = NutritionTable.read(ocr.read(enhanced)).replace(" ", "")
            val count = expected.count { corrected.contains(it) }
            android.util.Log.i("FoodCameraTest", "Synthetic label before=" +
                expected.count { raw.contains(it) } + ", corrected=" + count)
            assertTrue(corrected, count >= 3 && corrected.contains("135"))
            assertTrue(LabelPhoto.preview(original).isNotEmpty())
            val rotated = LabelPhoto.upright(original, 90)
            assertTrue(rotated.width == original.height && rotated.height == original.width)
            rotated.recycle()
        } finally {
            ocr.close()
            original.recycle()
            projection.recycle()
            enhanced.recycle()
        }
    }

    @Test fun readsKoreanAndNumbersOffline() {
        val image = Bitmap.createBitmap(960, 460, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image)
        canvas.drawColor(Color.WHITE)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 56f; color = Color.BLACK }
        listOf("영양정보", "총 내용량 200 g", "열량 240 kcal", "단백질 12 g").forEachIndexed { i, text ->
            canvas.drawText(text, 45f, 85f + i * 92f, paint)
        }
        val ocr = PaddleLabelOcr(InstrumentationRegistry.getInstrumentation().targetContext)
        try {
            val result = ocr.read(image)
            val text = result.joinToString("") { it.text }.replace(" ", "")
            assertTrue(text, text.contains("단백질") && text.contains("240"))
        } finally {
            ocr.close()
            image.recycle()
        }
    }
}
