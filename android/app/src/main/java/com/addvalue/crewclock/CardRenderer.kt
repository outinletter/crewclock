package com.addvalue.crewclock

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import androidx.core.graphics.PathParser

data class BarNode(val time: String, val label: String, val date: Long) {
    private val isBoarding get() = label.contains("탑승") || label.contains("boarding", ignoreCase = true)

    companion object {
        /**
         * Four slots shared by the widget, Briefing and Roster: two of the user's reminders, show-up and departure.
         * Boarding joins once show-up has passed; without a show-up time a third reminder takes its place.
         */
        fun slots(reminders: List<BarNode>, showUp: BarNode?, departure: BarNode?, now: Long): List<BarNode> {
            val mine = reminders.filter { !it.isBoarding }.sortedBy { it.date }
            val reported = showUp != null && showUp.date <= now
            val boarding = if (reported) reminders.filter { it.isBoarding }.minByOrNull { it.date } else null
            val count = (if (showUp == null) 3 else 2) - (if (boarding == null) 0 else 1)
            val ahead = mine.filter { it.date > now }.take(count)
            val behind = mine.filter { it.date <= now }.takeLast(count - ahead.size)
            return (behind + ahead + listOfNotNull(showUp, boarding, departure)).sortedBy { it.date }
        }
    }
}

/**
 * The flight card and the time bar, drawn once and used by the app, the home-screen widgets and the
 * ongoing notification so they cannot differ. All sizes are in dp; the caller scales the canvas.
 */
object CardRenderer {
    const val ACCENT = 0xFF73B8FF.toInt()
    const val BLUE = 0xFF2F86F6.toInt()
    private const val WHITE = -1
    private var sky: Bitmap? = null
    private var skyWide: Bitmap? = null

    private val plane: Path by lazy {
        // Material "flight", turned to point right like the iOS airplane symbol; fits a 24×24 box.
        PathParser.createPathFromPathData("M21,16v-2l-8,-5V3.5C13,2.67 12.33,2 11.5,2S10,2.67 10,3.5V9l-8,5v2l8,-2.5V19l-2,1.5V22l3.5,-1 3.5,1v-1.5L13,19v-5.5l8,2.5z")
            .also { it.transform(Matrix().apply { setRotate(90f, 12f, 12f) }) }
    }

    fun drawPlane(c: Canvas, cx: Float, cy: Float, size: Float, color: Int) {
        val p = Path(plane)
        p.transform(Matrix().apply { setScale(size / 20f, size / 20f); preTranslate(-12f, -12f); postTranslate(cx, cy) })
        c.drawPath(p, fill(color))
    }

    private fun fill(color: Int) = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
    fun alpha(color: Int, a: Float) = (color and 0x00FFFFFF) or ((a * 255).toInt().coerceIn(0, 255) shl 24)

    private fun face(weight: Int, mono: Boolean = false): Typeface {
        val family = if (mono) Typeface.MONOSPACE else Typeface.DEFAULT
        return if (Build.VERSION.SDK_INT >= 28) Typeface.create(family, weight, false)
        else Typeface.create(family, if (weight >= 600) Typeface.BOLD else Typeface.NORMAL)
    }

    private fun paint(size: Float, color: Int, weight: Int, align: Paint.Align = Paint.Align.LEFT, mono: Boolean = false) =
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            textSize = size; this.color = color; typeface = face(weight, mono); textAlign = align; fontFeatureSettings = "tnum"
        }

    /** One line whose top is [top]; shrinks to [width] (down to 60 %), then ends with "…". */
    private fun text(c: Canvas, value: String, x: Float, top: Float, width: Float, p: Paint) {
        var shown = value
        val full = p.measureText(shown)
        if (full > width && width > 0) {
            p.textSize *= maxOf(0.6f, width / full)
            if (p.measureText(shown) > width) {
                while (shown.length > 1 && p.measureText("$shown…") > width) shown = shown.dropLast(1)
                shown += "…"
            }
        }
        c.drawText(shown, x, top - p.fontMetrics.ascent * 0.95f, p)
    }

    private fun line(size: Float) = size * 1.22f

    private val short = mapOf("Prepare for Duty" to "Prep", "Depart for Airport" to "To Airport", "Departure" to "Depart",
        "Boarding time" to "Boarding", "Arrival" to "Arrive", "Wake Up (Overseas)" to "Wake Up", "Hotel Checkout" to "Checkout")
    private fun short(label: String) = short[label] ?: label
    private fun wraps(nodes: List<BarNode>) = nodes.any { short(it.label).length > 10 && short(it.label).contains(" ") }

    fun stepBarHeight(nodes: List<BarNode>, timeSize: Float, labelSize: Float, gap: Float) =
        22f + gap + (timeSize + labelSize * (if (wraps(nodes)) 2 else 1)) * 1.27f

    /** Edge-to-edge time bar with the plane on the next time ahead. */
    fun stepBar(c: Canvas, left: Float, top: Float, w: Float, nodes: List<BarNode>, now: Long, silent: Set<Long>,
                tint: Int, accent: Int, timeSize: Float = 17f, labelSize: Float = 13f, gap: Float = 4f) {
        if (nodes.isEmpty()) return
        val next = nodes.indexOfFirst { it.date > now && it.date !in silent }.takeIf { it >= 0 }
            ?: nodes.indexOfFirst { it.date > now }.takeIf { it >= 0 } ?: (nodes.size - 1)
        val r = 11f
        val step = if (nodes.size > 1) (w - 2 * r) / (nodes.size - 1) else 0f
        fun x(i: Int) = left + if (nodes.size > 1) r + i * step else w / 2
        val slot = if (nodes.size > 1) step else w
        c.drawRoundRect(RectF(left + r, top + r - 1.25f, left + w - r, top + r + 1.25f), 1.25f, 1.25f, fill(alpha(accent, 0.45f)))
        c.drawRoundRect(RectF(left + r, top + r - 1.25f, x(next), top + r + 1.25f), 1.25f, 1.25f, fill(BLUE))
        nodes.forEachIndexed { i, node ->
            val first = i == 0 && nodes.size > 1
            val last = i == nodes.size - 1 && nodes.size > 1
            // First and last labels hug the margins; the others sit centred under their dot.
            val width = if (first || last) slot * 0.7f else slot - 6
            val boxLeft = if (first) left else if (last) left + w - width else x(i) - width / 2
            val align = if (first) Paint.Align.LEFT else if (last) Paint.Align.RIGHT else Paint.Align.CENTER
            val anchor = if (first) boxLeft else if (last) boxLeft + width else boxLeft + width / 2
            c.drawCircle(x(i), top + r, 4.5f, fill(tint))
            var color = if (i == next) accent else tint
            if (node.date < now) color = alpha(color, 0.6f)
            var y = top + 2 * r + gap
            text(c, node.time, anchor, y, width, paint(timeSize, color, 700, align))
            y += timeSize * 1.2f
            val label = short(node.label)
            val space = label.indices.filter { label[it] == ' ' }.minByOrNull { Math.abs(it - label.length / 2) }
            val parts = if (label.length > 10 && space != null) listOf(label.take(space), label.drop(space + 1)) else listOf(label)
            parts.forEach { text(c, it, anchor, y, width, paint(labelSize, color, 600, align)); y += labelSize * 1.2f }
        }
        c.drawCircle(x(next), top + r, r, fill(BLUE))
        c.drawCircle(x(next), top + r, r, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1.5f; color = accent })
        drawPlane(c, x(next), top + r, 12f, WHITE)
    }

    // MARK: Card pieces

    private val koreanCities = mapOf(
        "ICN" to "인천", "GMP" to "김포", "PUS" to "부산", "CJU" to "제주", "NRT" to "나리타", "HND" to "하네다", "KIX" to "오사카", "FUK" to "후쿠오카",
        "PEK" to "베이징", "PVG" to "상하이", "HKG" to "홍콩", "TPE" to "타이베이", "MNL" to "마닐라", "BKK" to "방콕", "SIN" to "싱가포르", "KUL" to "쿠알라룸푸르",
        "CGK" to "자카르타", "SGN" to "호찌민", "HAN" to "하노이", "DAD" to "다낭", "DEL" to "델리", "DXB" to "두바이", "DOH" to "도하", "IST" to "이스탄불",
        "CAI" to "카이로", "NBO" to "나이로비", "CPT" to "케이프타운", "MAD" to "마드리드", "BCN" to "바르셀로나", "LIS" to "리스본", "CDG" to "파리",
        "LHR" to "런던", "AMS" to "암스테르담", "FRA" to "프랑크푸르트", "ZRH" to "취리히", "MXP" to "밀라노", "FCO" to "로마", "VIE" to "빈", "PRG" to "프라하",
        "BUD" to "부다페스트", "ZAG" to "자그레브", "ATH" to "아테네", "WAW" to "바르샤바", "CPH" to "코펜하겐", "OSL" to "오슬로", "HEL" to "헬싱키",
        "JFK" to "뉴욕", "BOS" to "보스턴", "ATL" to "애틀랜타", "ORD" to "시카고", "DFW" to "댈러스", "LAS" to "라스베이거스", "LAX" to "로스앤젤레스",
        "SFO" to "샌프란시스코", "SEA" to "시애틀", "YVR" to "밴쿠버", "YYZ" to "토론토", "GRU" to "상파울루", "SYD" to "시드니", "MEL" to "멜버른", "AKL" to "오클랜드",
    )

    fun background(context: Context, c: Canvas, w: Float, h: Float, wide: Boolean = false, corner: Float = 24f) {
        val image = if (wide) skyWide ?: BitmapFactory.decodeResource(context.resources, R.drawable.sky_wide).also { skyWide = it }
        else sky ?: BitmapFactory.decodeResource(context.resources, R.drawable.sky_square).also { sky = it }
        c.save()
        c.clipPath(Path().apply { addRoundRect(RectF(0f, 0f, w, h), corner, corner, Path.Direction.CW) })
        val scale = maxOf(w / image.width, h / image.height)
        val dw = image.width * scale
        val dh = image.height * scale
        c.drawBitmap(image, null, RectF((w - dw) / 2, (h - dh) / 2, (w + dw) / 2, (h + dh) / 2), Paint(Paint.FILTER_BITMAP_FLAG))
        val navy = 0xFF05122B.toInt()
        c.drawRect(0f, 0f, w, h, Paint().apply {
            shader = LinearGradient(0f, 0f, 0f, h, intArrayOf(alpha(navy, 0.45f), alpha(navy, 0.55f), alpha(navy, 0.85f)), floatArrayOf(0f, 0.5f, 1f), Shader.TileMode.CLAMP)
        })
        c.restore()
    }

    private fun rule(c: Canvas, x: Float, y: Float, w: Float) = c.drawRect(x, y, x + w, y + 1, fill(alpha(ACCENT, 0.55f)))

    private fun header(c: Canvas, p: SurfacePayload, x: Float, y: Float, w: Float, size: Float) {
        text(c, p.flightNumber ?: p.flight, x, y, w * 0.6f, paint(size, WHITE, 700))
        text(c, p.departureDate?.let { Fmt.cardDay(it) } ?: "", x + w, y + size * 0.2f, w * 0.5f, paint(size * 0.8f, WHITE, 600, Paint.Align.RIGHT))
    }

    private fun routeMark(c: Canvas, p: SurfacePayload, cx: Float, top: Float, w: Float, k: Float) {
        val cy = top + 12 * k
        val line = fill(alpha(ACCENT, 0.8f))
        c.drawRect(cx - w / 2, cy - 0.75f, cx - 16 * k, cy + 0.75f, line)
        c.drawRect(cx + 16 * k, cy - 0.75f, cx + w / 2, cy + 0.75f, line)
        drawPlane(c, cx, cy, 24 * k, WHITE)
        var y = cy + 14 * k
        p.aircraft?.let {
            text(c, it, cx, y, w, paint(12 * k, WHITE, 600, Paint.Align.CENTER).apply { letterSpacing = 0.16f })
            y += line(12 * k)
        }
        val dep = p.departureAt
        val arr = p.arrivalAt
        if (dep != null && arr != null && arr > dep) {
            val m = (arr - dep) / 60_000
            text(c, "%d:%02d".format(m / 60, m % 60), cx, y, w, paint(15 * k, WHITE, 600, Paint.Align.CENTER))
        }
    }

    /** Base-airport clock time of a moment with a day offset; null when the airport is on base time. */
    private fun baseTime(p: SurfacePayload, at: Long?, zone: String?): String? {
        if (at == null || zone == null || zone == p.homeZone) return null
        val here = Fmt.date(Fmt.ymd(at, zone)) ?: return null
        val home = Fmt.date(Fmt.ymd(at, p.homeZone)) ?: return null
        val diff = java.time.temporal.ChronoUnit.DAYS.between(here, home)
        val off = if (diff == 0L) "" else if (diff > 0) " (+$diff)" else " ($diff)"
        return "${p.homeCode} ${Fmt.time(at, p.homeZone)}$off"
    }

    fun barNodes(p: SurfacePayload, now: Long): List<BarNode> {
        val dep = p.departureAt
        val arr = p.arrivalAt
        if (dep != null && dep <= now && arr != null && arr > dep)
            return listOf(BarNode(p.departureTime ?: "—", L("Departure"), dep), BarNode(p.arrivalTime ?: "—", L("Arrival"), arr))
        val zone = p.departureZone
        val mine = (p.alarms + p.paused).filter { it.flightDeparture != null && (dep == null || Math.abs(it.flightDeparture - dep) < 60_000) }
        return BarNode.slots(
            mine.map { BarNode(Fmt.time(it.at, zone ?: it.zone), it.label, it.at) },
            p.reportAt?.let { BarNode(Fmt.time(it, zone ?: p.homeZone), L("Show-Up"), it) },
            dep?.let { BarNode(p.departureTime ?: "—", L("Departure"), it) }, now)
    }

    private fun barHeight(p: SurfacePayload, now: Long, k: Float) = stepBarHeight(barNodes(p, now), 17 * k, 13 * k, 4 * k)

    private fun largeHeight(p: SurfacePayload, now: Long, level: Int, k: Float, badge: String?): Float {
        var h = 27.2f + line(20 * k) + 5 * k * 2 + 1
        h += maxOf(line(46 * k) + line(16 * k) + 4 * k + line(34 * k), 14 * k + 74 * k + if (badge != null) 26 * k else 0f)
        if (baseTime(p, p.departureAt, p.departureZone) != null || baseTime(p, p.arrivalAt, p.arrivalZone) != null) h += line(13 * k) + 5 * k
        h += barHeight(p, now, k) + 10 * k
        if (level <= 0 && p.restLine != null) h += line(12 * k) + 5 * k
        if (level <= 2 && p.crewLines.isNotEmpty()) h += 1 + 5 * k * 2 + p.crewLines.size * (line(12 * k) + 4 * k)
        return h
    }

    /** Large widget layout, also the flight card in the app. */
    fun large(context: Context, c: Canvas, w: Float, h: Float, p: SurfacePayload, now: Long, badge: String? = null) {
        background(context, c, w, h)
        val tries = listOf(0 to 1.06f, 1 to 1.06f, 2 to 1.06f, 2 to 1f, 2 to 0.9f, 2 to 0.8f, 3 to 0.72f)
        val (level, k) = tries.firstOrNull { largeHeight(p, now, it.first, it.second, badge) <= h } ?: tries.last()
        val x = 16f
        val width = w - 32
        // Spare height is shared by the three flexible gaps.
        val extra = maxOf(0f, h - largeHeight(p, now, level, k, badge)) / 3
        var y = 13.6f
        header(c, p, x, y, width, 20 * k); y += line(20 * k) + 5 * k
        rule(c, x, y, width); y += 1 + 5 * k + extra
        val column = 102 * k
        fun airport(code: String, city: String?, time: String?, left: Float, align: Paint.Align) {
            val at = if (align == Paint.Align.LEFT) left else left + column
            var top = y
            text(c, code, at, top, column, paint(46 * k, WHITE, 800, align, mono = true)); top += line(46 * k)
            val name = (if (Lang.isKo) koreanCities[code] else null) ?: city ?: ""
            text(c, name, at, top, column, paint(16 * k, WHITE, 600, align)); top += line(16 * k) + 4 * k
            text(c, time ?: "—", at, top, column, paint(34 * k, WHITE, 700, align))
        }
        airport(p.departureAirport ?: "—", p.departureCity, p.departureTime, x, Paint.Align.LEFT)
        airport(p.arrivalAirport ?: "—", p.arrivalCity, p.arrivalTime, x + width - column, Paint.Align.RIGHT)
        val middle = width - 2 * column - 12
        routeMark(c, p, w / 2, y + 14 * k, middle, k)
        if (badge != null) {
            val bp = paint(12 * k, WHITE, 700, Paint.Align.CENTER)
            val bw = minOf(middle, bp.measureText(badge) + 16)
            val top = y + 14 * k + 74 * k
            c.drawRoundRect(RectF(w / 2 - bw / 2, top, w / 2 + bw / 2, top + 20 * k), 10 * k, 10 * k, fill(alpha(ACCENT, 0.3f)))
            text(c, badge, w / 2, top + 3 * k, bw - 10, bp)
        }
        y += maxOf(line(46 * k) + line(16 * k) + 4 * k + line(34 * k), 14 * k + 74 * k + if (badge != null) 26 * k else 0f) + 5 * k
        val dep = baseTime(p, p.departureAt, p.departureZone)
        val arr = baseTime(p, p.arrivalAt, p.arrivalZone)
        if (dep != null || arr != null) {
            val color = alpha(WHITE, 0.9f)
            text(c, dep ?: "", x, y, width / 2, paint(13 * k, color, 600))
            text(c, arr ?: "", x + width, y, width / 2, paint(13 * k, color, 600, Paint.Align.RIGHT))
            y += line(13 * k) + 5 * k
        }
        y += extra
        stepBar(c, x, y, width, barNodes(p, now), now, p.paused.map { it.at }.toSet(), WHITE, ACCENT, 17 * k, 13 * k, 4 * k)
        y += barHeight(p, now, k) + 5 * k
        if (level <= 0) p.restLine?.let { text(c, it, w / 2, y, width, paint(12 * k, WHITE, 600, Paint.Align.CENTER)); y += line(12 * k) + 5 * k }
        y += extra
        if (level <= 2 && p.crewLines.isNotEmpty()) {
            rule(c, x, y, width); y += 1 + 5 * k
            val top = y
            val half = width / 2
            for (cells in p.crewLines) {
                cells.take(2).forEachIndexed { i, value ->
                    val left = x + i * (half + 8)
                    val parts = value.split(" ", limit = 2)
                    text(c, parts[0], left, y, 18 * k, paint(12 * k, ACCENT, 600))
                    text(c, parts.getOrElse(1) { "" }, left + 18 * k + 6, y, half - 8 - 18 * k - 6, paint(12 * k, WHITE, 600))
                }
                y += line(12 * k) + 4 * k
            }
            c.drawRect(x + half, top, x + half + 1, y - 4 * k, fill(alpha(ACCENT, 0.55f)))
        }
    }

    /** Medium widget: header, route and the next alarm line (the countdown is a native view over the right end). */
    fun medium(context: Context, c: Canvas, w: Float, h: Float, p: SurfacePayload, alarm: SurfaceAlarm) {
        background(context, c, w, h, wide = true)
        val x = 16f
        val width = w - 32
        header(c, p, x, 10f, width, 16f)
        rule(c, x, 33f, width)
        val bottom = h - 34
        rule(c, x, bottom, width)
        val room = bottom - 36
        val k = minOf(1f, room / 72f)
        fun airport(code: String, time: String?, at: Float, align: Paint.Align) {
            val top = 36 + (room - 72 * k) / 2
            text(c, code, at, top, width * 0.3f, paint(36 * k, WHITE, 800, align, mono = true))
            text(c, time ?: "—", at, top + line(36 * k), width * 0.3f, paint(22 * k, WHITE, 700, align))
        }
        airport(p.departureAirport ?: "—", p.departureTime, x, Paint.Align.LEFT)
        airport(p.arrivalAirport ?: "—", p.arrivalTime, x + width, Paint.Align.RIGHT)
        routeMark(c, p, w / 2, 36 + (room - 66 * k) / 2, width * 0.36f, 0.78f * k)
        c.drawCircle(x + 6, bottom + 17, 4f, fill(ACCENT))
        text(c, "${alarm.label} · ${Fmt.time(alarm.at, alarm.zone)}", x + 18, bottom + 9, width - 18 - 80, paint(14f, WHITE, 600))
    }

    /** Small widget: flight, airports and the next event (its countdown is a native view). */
    fun small(context: Context, c: Canvas, w: Float, h: Float, p: SurfacePayload, label: String, time: String) {
        background(context, c, w, h)
        val x = 12f
        val width = w - 24
        header(c, p, x, 9f, width, 14f)
        rule(c, x, 29f, width)
        fun airport(code: String, value: String?, at: Float, align: Paint.Align) {
            text(c, code, at, 34f, width * 0.45f, paint(26f, WHITE, 800, align, mono = true))
            text(c, value ?: "—", at, 34f + line(26f), width * 0.45f, paint(17f, WHITE, 700, align))
        }
        airport(p.departureAirport ?: "—", p.departureTime, x, Paint.Align.LEFT)
        airport(p.arrivalAirport ?: "—", p.arrivalTime, x + width, Paint.Align.RIGHT)
        drawPlane(c, w / 2, 48f, 12f, WHITE)
        rule(c, x, h - 45, width)
        text(c, label, x, h - 40, width, paint(11f, ACCENT, 500))
        text(c, time, x, h - 26, width * 0.55f, paint(16f, WHITE, 700))
    }

    /** A widget with nothing to show. */
    fun empty(context: Context, c: Canvas, w: Float, h: Float, message: String) {
        background(context, c, w, h)
        text(c, "CrewClock", 16f, 14f, w - 32, paint(13f, ACCENT, 700))
        text(c, message, 16f, h / 2 - 8, w - 32, paint(13f, WHITE, 500))
    }
}
