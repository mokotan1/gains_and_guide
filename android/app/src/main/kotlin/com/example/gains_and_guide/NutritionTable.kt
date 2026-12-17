package com.example.gains_and_guide

import kotlin.math.tan
import kotlin.math.abs
import kotlin.math.min

/** Preserve row and column positions across rotated text boxes. */
internal object NutritionTable {
    data class Cell(val text: String, val x: Float, val y: Float, val height: Float)
    private val nutrient = Regex("나트륨|탄수화물|당류|지방|트랜스지방|포화지방|콜레스테롤|단백질|식이섬유|칼슘|철|칼륨")
    private val header = Regex("영양정보|영양성분|내용량|총중량|제공량|분량|제품명|상품명|식품명|열량|kcal|[0-9](?:g|ml)당", RegexOption.IGNORE_CASE)
    private val amount = Regex("""\d+(?:[.,]\d+)?(?:mg|㎎|g)(?:미만)?""", RegexOption.IGNORE_CASE)

    fun read(words: List<PaddleLabelOcr.Word>): String {
        val angles = words.filter { it.box.width >= it.box.height * 2 }
            .map { it.box.angle }.sorted()
        val slope = tan(angles.getOrNull(angles.size / 2) ?: 0f)
        val result = rows(words.map { (text, box) ->
            Cell(text.replace(Regex("""(?<=\d)\s+(?=(?:m?g|ml|kcal|%)\b)""", RegexOption.IGNORE_CASE), ""),
                box.x, box.y - slope * box.x, box.height)
        })
        // Keep units, simple number rows and footnotes with their context,
        // but do not display the keyboard or storage instructions as nutrients.
        val lines = result.lines()
        val relevant = lines.filter { line ->
            val compact = line.replace(" ", "")
            header.containsMatchIn(compact) || nutrient.containsMatchIn(compact) ||
                amount.containsMatchIn(compact) || "기준" in compact || "필요열량" in compact
        }
        return (if (relevant.isEmpty()) lines else relevant).joinToString("\n").take(3500)
    }

    fun rows(cells: List<Cell>): String {
        val rows = mutableListOf<MutableList<Cell>>()
        for (word in cells.sortedBy { it.y }) {
            val row = rows.lastOrNull()
            if (row == null || word.y - row.first().y > min(row.first().height, word.height) * .62f) {
                rows.add(mutableListOf(word))
            } else {
                row.add(word)
            }
        }
        rows.forEach { it.sortBy(Cell::x) }
        val result = mutableListOf<String>()
        var i = 0
        while (i < rows.size) {
            val row = rows[i++]
            val labels = row.filter { nutrient.matches(it.text.replace(" ", "")) }
            val below = rows.getOrNull(i)
            if (labels.size >= 2 && row.none { it.text.any(Char::isDigit) } && below != null &&
                below.first().y - row.first().y < row.first().height * 3.5f &&
                below.none { nutrient.matches(it.text.replace(" ", "")) }) {
                // Pair each numeric cell with the closest column. A missing
                // value must never shift subsequent values onto other names.
                val columns = labels.associateWith { mutableListOf<String>() }
                for (cell in below) {
                    val key = labels.minBy { abs(it.x - cell.x) }
                    val gap = labels.filter { it != key }.minOf { abs(it.x - key.x) }
                    if (abs(key.x - cell.x) < gap * .49f) columns.getValue(key).add(cell.text)
                }
                val pairs = columns.mapNotNull { (label, words) ->
                    val value = words.joinToString("").replace(" ", "").replace(Regex("""\(?\d+(?:\.\d+)?%\)?$"""), "")
                    if (amount.matches(value)) label.text + " " + value else null
                }
                if (pairs.isNotEmpty()) {
                    result.addAll(pairs)
                    i++
                    continue
                }
            }
            result.add(row.joinToString(" ") { it.text })
        }
        return result.joinToString("\n")
    }
}
