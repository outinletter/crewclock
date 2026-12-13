package com.addvalue.crewclock

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Flight
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import java.io.File
import java.util.Locale
import kotlin.math.*

private class Stats(list: List<Flight>) {
    val flights = list.size
    val destinations = list.flatMap { listOf(it.from, it.to) }.toSet().size
    val km = list.sumOf { Airports.km(it.from, it.to) }.toInt()
    private val minutes = list.sumOf { maxOf(0L, (it.arrival ?: it.departure) - it.departure) / 60_000 }
    val block = "%dh %02dm".format(minutes / 60, minutes % 60)
    val kmText: String get() = String.format(Locale.US, "%,d", km)
}

/** Route map: Pacific-centred equirectangular projection and great-circle arcs over Natural Earth land. */
private object RouteMap {
    private const val TOP = 80.0
    private const val BOTTOM = -58.0
    private fun x(lon: Double) = ((lon - (150.0 - 180)) % 360 + 360) % 360 / 360
    private fun y(lat: Double) = (TOP - lat) / (TOP - BOTTOM)
    private fun unwrap(xs: List<Double>): List<Double> {
        val out = mutableListOf<Double>()
        for (value in xs) {
            var v = value
            val last = out.lastOrNull()
            if (last != null) { while (v - last > 0.5) v -= 1; while (last - v > 0.5) v += 1 }
            out.add(v)
        }
        return out
    }
    private fun greatCircle(a: Pair<Double, Double>, b: Pair<Double, Double>, steps: Int = 32): List<Pair<Double, Double>> {
        fun vec(p: Pair<Double, Double>): DoubleArray {
            val la = Math.toRadians(p.first); val lo = Math.toRadians(p.second)
            return doubleArrayOf(cos(la) * cos(lo), cos(la) * sin(lo), sin(la))
        }
        val u = vec(a); val v = vec(b)
        val d = acos((u[0] * v[0] + u[1] * v[1] + u[2] * v[2]).coerceIn(-1.0, 1.0))
        if (d <= 1e-6) return listOf(a, b)
        return (0..steps).map { i ->
            val f = i.toDouble() / steps
            val s = sin((1 - f) * d) / sin(d); val t = sin(f * d) / sin(d)
            val px = s * u[0] + t * v[0]; val py = s * u[1] + t * v[1]; val pz = s * u[2] + t * v[2]
            Math.toDegrees(atan2(pz, sqrt(px * px + py * py))) to Math.toDegrees(atan2(py, px))
        }
    }
    private val land: List<List<Pair<Double, Double>>> by lazy {
        Airports.land.map { polygon -> unwrap(polygon.map { x(it.first) }).zip(polygon.map { y(it.second) }) }
    }

    private const val ACCENT = 0xFFE0C8A8.toInt()

    fun draw(c: Canvas, area: RectF, flights: List<Flight>, home: String) {
        val w = area.width().toDouble(); val h = area.height().toDouble()
        c.save()
        c.clipPath(Path().apply { addRoundRect(area, 14f, 14f, Path.Direction.CW) })
        c.translate(area.left, area.top)
        c.drawRect(0f, 0f, w.toFloat(), h.toFloat(), Paint().apply { color = 0xFF13264A.toInt() })
        val homeX = Airports.point(home)?.let { x(it.second) } ?: 0.5
        fun unit(code: String): Pair<Double, Double>? = Airports.point(code)?.let { val px = x(it.second); px + Math.round(homeX - px) to y(it.first) }
        fun arc(from: String, to: String): List<Pair<Double, Double>>? {
            val a = Airports.point(from) ?: return null
            val b = Airports.point(to) ?: return null
            val start = unit(from) ?: return null
            val points = greatCircle(a, b)
            return unwrap(listOf(start.first) + points.drop(1).map { x(it.second) }).zip(points.map { y(it.first) })
        }
        val seen = HashSet<String>()
        val routes = flights.filter { seen.add(listOf(it.from, it.to).sorted().joinToString("-")) }.mapNotNull { arc(it.from, it.to) }
        val visits = HashMap<String, Int>()
        flights.forEach { visits.merge(it.from, 1, Int::plus); visits.merge(it.to, 1, Int::plus) }
        val next = flights.filter { it.departure > System.currentTimeMillis() }.minByOrNull { it.departure }
        // Fit every route with the same scale in degrees on both axes.
        val all = routes.flatten() + listOfNotNull(unit(home))
        val minX = all.minOfOrNull { it.first } ?: homeX; val maxX = all.maxOfOrNull { it.first } ?: homeX
        val minY = all.minOfOrNull { it.second } ?: 0.3; val maxY = all.maxOfOrNull { it.second } ?: 0.3
        val height = TOP - BOTTOM
        val perDegree = max(min(w / max(45.0, (maxX - minX) * 360 * 1.18), h / max(30.0, (maxY - minY) * height * 1.3)), w / 360)
        val kx = perDegree * 360; val ky = perDegree * height
        val midX = (minX + maxX) / 2
        val half = h / 2 / ky
        val midY = if (half < 0.5) ((minY + maxY) / 2).coerceIn(half, 1 - half) else 0.5
        fun project(u: Pair<Double, Double>) = ((w / 2 + (u.first - midX) * kx).toFloat()) to ((h / 2 + (u.second - midY) * ky).toFloat())
        fun path(points: List<Pair<Double, Double>>, shift: Double, close: Boolean) = Path().apply {
            points.forEachIndexed { i, p ->
                val (px, py) = project(p.first + shift to p.second)
                if (i == 0) moveTo(px, py) else lineTo(px, py)
            }
            if (close) close()
        }
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF24416E.toInt() }
        land.filter { shape -> shape.any { it.second < 1 } }.forEach { shape -> listOf(-1.0, 0.0, 1.0).forEach { c.drawPath(path(shape, it, true), fill) } }
        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; color = CardRenderer.alpha(ACCENT, 0.55f); strokeWidth = 1.2f }
        routes.forEach { c.drawPath(path(it, 0.0, false), stroke) }
        next?.let { f -> arc(f.from, f.to)?.let { c.drawPath(path(it, 0.0, false), Paint(stroke).apply { color = ACCENT; strokeWidth = 2.8f }) } }
        val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = ACCENT }
        val highlighted = next?.let { if (it.to == home) it.from else it.to }
        visits.keys.filter { it != home }.forEach { code -> unit(code)?.let { val (px, py) = project(it); c.drawCircle(px, py, if (code == highlighted) 4f else 2.8f, dot) } }
        // Names where they fit: the next destination first, then the most visited.
        val text = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = -1; textSize = 10f; typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD); textAlign = Paint.Align.CENTER }
        val taken = mutableListOf<RectF>()
        unit(home)?.let { val (px, py) = project(it); taken.add(RectF(px - 20, py - 10, px + 20, py + 24)) }
        val order = listOfNotNull(highlighted) + visits.entries.sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key }).map { it.key }
        val bounds = RectF(0f, 0f, w.toFloat(), h.toFloat())
        for (code in order.distinct().filter { it != home }) {
            val (px, py) = project(unit(code) ?: continue)
            val label = code.length * 7 + 4f
            val spots = listOf(0f to -10f, -label / 2 - 6 to 0f, label / 2 + 6 to 0f, 0f to 11f).map { px + it.first to py + it.second }
            fun box(p: Pair<Float, Float>) = RectF(p.first - label / 2, p.second - 6.5f, p.first + label / 2, p.second + 6.5f)
            val spot = spots.firstOrNull { s -> bounds.contains(box(s)) && taken.none { RectF.intersects(it, box(s)) } } ?: continue
            taken.add(box(spot))
            c.drawText(code, spot.first, spot.second + 3.5f, text)
        }
        unit(home)?.let {
            val (px, py) = project(it)
            c.drawCircle(px, py, 5.5f, dot)
            c.drawCircle(px, py, 8.5f, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1.5f; color = CardRenderer.alpha(ACCENT, 0.6f) })
            c.drawText(home, px, py + 21, Paint(text).apply { textSize = 12f })
        }
        c.restore()
    }
}

private fun cardHeight(width: Float) = 18 + 22 + 10 + 38 + 10 + 20 + 10 + (width - 36) / 1.7f + 10 + 52 + 18

/** The shareable map card: title, route map and a stat strip. */
private fun drawCard(c: Canvas, w: Float, flights: List<Flight>, title: String, home: String) {
    val h = cardHeight(w)
    val stats = Stats(flights)
    c.drawRoundRect(RectF(0f, 0f, w, h), 24f, 24f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
        shader = LinearGradient(0f, 0f, 0f, h, 0xFF213366.toInt(), 0xFF0D1733.toInt(), Shader.TileMode.CLAMP)
    })
    fun paint(size: Float, color: Int, bold: Boolean, center: Boolean = false) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size; this.color = color; typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        textAlign = if (center) Paint.Align.CENTER else Paint.Align.LEFT
    }
    c.drawText("CrewClock", 18f, 34f, paint(16f, -1, true))
    c.drawText(title, 18f, 74f, paint(30f, -1, true))
    c.drawText(L("My flights"), 18f, 100f, paint(14f, 0x99FFFFFF.toInt(), false))
    val map = RectF(18f, 110f, w - 18, 110 + (w - 36) / 1.7f)
    RouteMap.draw(c, map, flights, home)
    val top = map.bottom + 10
    c.drawRoundRect(RectF(18f, top, w - 18, top + 52), 14f, 14f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE; strokeWidth = 1.5f; color = 0x9966A6FF.toInt()
    })
    listOf("${stats.flights}" to L("FLIGHTS"), "${stats.destinations}" to L("AIRPORTS"), stats.kmText to L("KM"), stats.block to L("BLOCK")).forEachIndexed { i, (value, label) ->
        val x = 18 + (w - 36) / 4 * (i + 0.5f)
        val p = paint(17f, -1, true, true)
        val room = (w - 36) / 4 - 4
        if (p.measureText(value) > room) p.textSize *= room / p.measureText(value)
        c.drawText(value, x, top + 26, p)
        c.drawText(label, x, top + 42, paint(9f, 0x99FFFFFF.toInt(), false, true))
    }
}

private fun share(context: Context, flights: List<Flight>, title: String, home: String) {
    val bitmap = Bitmap.createBitmap(1080, (cardHeight(360f) * 3).toInt(), Bitmap.Config.ARGB_8888)
    drawCard(Canvas(bitmap).apply { scale(3f, 3f) }, 360f, flights, title, home)
    val file = File(context.cacheDir, "share").apply { mkdirs() }.resolve("crewclock-map.png")
    file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    val send = Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    send.clipData = android.content.ClipData.newRawUri("CrewClock flight map", uri)
    context.startActivity(Intent.createChooser(send, L("Share picture")))
}

/** Statistics, opened from the Roster: month, year and all-time totals around the flight nearest to today. */
@Composable
fun StatsSheet(store: AppStore, onDismiss: () -> Unit) {
    val c = LocalCrew.current
    val context = LocalContext.current
    var period by remember { mutableIntStateOf(0) }
    var planned by remember { mutableStateOf(true) }
    val now = System.currentTimeMillis()
    val nearest = store.flights.minByOrNull { abs(it.departure - now) }
    val day = nearest?.departure ?: now
    val month = Fmt.format(day, "yyyy-MM", "UTC")
    fun within(f: Flight, p: Int) = (planned || f.departure <= now) && when (p) {
        0 -> Fmt.format(f.departure, "yyyy-MM", "UTC") == month
        1 -> Fmt.format(f.departure, "yyyy", "UTC") == month.take(4)
        else -> true
    }
    val scoped = store.flights.filter { within(it, period) }
    val title = when (period) {
        0 -> Fmt.format(day, if (Lang.isKo) "yyyy년 M월" else "MMMM yyyy", "UTC")
        1 -> month.take(4)
        else -> L("All time")
    }
    FullSheet(L("Flight statistics"), onDismiss, action = { TextButton(onClick = onDismiss) { Text(L("Done")) } }) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Segmented(listOf(L("Month"), L("Year"), L("All time")), period) { period = it }
            SwitchRow(L("Include planned flights"), planned) { planned = it }
            val stats = Stats(scoped)
            val spoken = LF("%@ flight map: %lld flights, %lld airports, %lld kilometres, block time %@", title, stats.flights, stats.destinations, stats.km, stats.block)
            BoxWithConstraints(Modifier.fillMaxWidth()) {
                val width = maxWidth.value
                androidx.compose.foundation.Canvas(Modifier.fillMaxWidth().height(cardHeight(width).dp).semantics { contentDescription = spoken }) {
                    drawIntoCanvas {
                        val canvas = it.nativeCanvas
                        canvas.save()
                        canvas.scale(density, density)
                        drawCard(canvas, width, scoped, title, store.home)
                        canvas.restore()
                    }
                }
                IconButton(onClick = { runCatching { share(context, scoped, title, store.home) } }, modifier = Modifier.align(Alignment.TopEnd).padding(8.dp)) {
                    Icon(Icons.Filled.Share, L("Share picture"), tint = androidx.compose.ui.graphics.Color.White)
                }
            }
            CrewCard {
                nearest?.let { f ->
                    val s = Stats(listOf(f))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.Flight, null, tint = c.blue)
                        Spacer(Modifier.width(8.dp))
                        Text("${f.number} · ${f.from} → ${f.to}", Modifier.weight(1f), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.ink)
                        Text("${s.block} · ${s.kmText} km", fontSize = 13.sp, color = c.muted)
                    }
                }
                listOf(0 to "This month", 1 to "This year").filter { it.first != period }.forEach { (p, label) ->
                    val s = Stats(store.flights.filter { within(it, p) })
                    Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(L(label), Modifier.weight(1f), fontSize = 14.sp, color = c.ink)
                        Text(s.block, fontWeight = FontWeight.Bold, color = c.ink)
                        Spacer(Modifier.width(8.dp))
                        Text(LF("%lld flights", s.flights), fontSize = 12.sp, color = c.muted)
                    }
                }
            }
        }
    }
}
