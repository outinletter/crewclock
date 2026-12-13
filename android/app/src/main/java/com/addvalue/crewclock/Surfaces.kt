package com.addvalue.crewclock

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.os.Bundle
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import java.time.LocalTime

data class SurfaceAlarm(val id: String, val label: String, val at: Long, val zone: String, val flightDeparture: Long? = null, val totalSeconds: Int? = null)

data class SurfacePayload(
    val alarms: List<SurfaceAlarm>, val paused: List<SurfaceAlarm>, val aircraft: String?, val flight: String, val flightNumber: String?,
    val departureDate: String?, val departureAirport: String?, val arrivalAirport: String?, val departureTime: String?, val arrivalTime: String?,
    val departureCity: String?, val arrivalCity: String?, val departureAt: Long?, val arrivalAt: Long?,
    val departureZone: String?, val arrivalZone: String?, val homeZone: String, val homeCode: String, val reportAt: Long?,
    val restLine: String? = null, val crewLines: List<List<String>> = emptyList(),
)

private fun AppStore.header(f: Flight?, alarms: List<SurfaceAlarm>, paused: List<SurfaceAlarm>) = SurfacePayload(
    alarms, paused, f?.let { IFlightStore.savedAircraft(it) }, f?.let { flightLabel(it) } ?: "", f?.number,
    f?.let { Fmt.ymd(it.departure, zone(it.from)) }, f?.from, f?.to,
    f?.let { Fmt.time(it.departure, shown(it.from)) }, f?.arrival?.let { Fmt.time(it, shown(f.to)) },
    f?.let { Airports.city(it.from) }, f?.let { Airports.city(it.to) }, f?.departure, f?.arrival,
    f?.let { shown(it.from) }, f?.let { shown(it.to) }, homeZone, home,
    if (settings.reportMinutes > 0 && f != null) f.departure - settings.reportMinutes * AppStore.MINUTE else null,
)

/** The card of one flight, for the Briefing screen. */
fun AppStore.cardPayload(f: Flight): SurfacePayload {
    val z = shown(f.from) ?: homeZone
    val steps = flightAlarms(f).map { it.active to SurfaceAlarm(it.id, L(it.label), it.time, z, f.departure) }
    return header(f, steps.filter { it.first }.map { it.second }, steps.filter { !it.first }.map { it.second })
}

/** Operating pilots from the iFlight cache: captains (P1/P2) and first officers (F1/F2). */
fun AppStore.crewLines(f: Flight): List<List<String>> {
    val crew = IFlightStore.savedCrew(f).filter { it.workType == "FLY" }
    return listOf("P", "F").map { prefix ->
        crew.filter { it.pic.startsWith(prefix) }.sortedBy { it.pic }
            .map { "${it.pic} ${it.name}" + if (Lang.isKo && !it.localName.isNullOrEmpty()) " (${it.localName})" else "" }
    }.filter { it.isNotEmpty() }
}

/** The next alarms of everything, for the widgets and the ongoing notification. */
fun AppStore.surfacePayload(): SurfacePayload {
    val now = System.currentTimeMillis()
    val upcoming = mutableListOf<SurfaceAlarm>()
    for (a in alarms.filter { it.active && it.time > now }) {
        val f = flight(a.flightID)
        upcoming.add(SurfaceAlarm(a.id, L(a.label.ifEmpty { "Personal alarm" }), a.time, f?.let { shown(it.from) } ?: a.zone ?: homeZone,
            if (a.kind == AlarmKind.flight) f?.departure else null, a.durationMinutes?.times(60)))
    }
    for (r in intervals.filter { it.enabled }) upcoming.add(SurfaceAlarm(r.id, L(r.label), r.next(now), homeZone, totalSeconds = r.minutes * 60))
    upcoming.sortBy { it.at }
    val ids = upcoming.map { it.id }.toSet()
    val paused = alarms.filter { it.kind == AlarmKind.flight && it.id !in ids }.map { a ->
        val f = flight(a.flightID)
        SurfaceAlarm(a.id, L(a.label), a.time, f?.let { shown(it.from) } ?: homeZone, f?.departure)
    }
    val next = activeFlight
    return header(next, upcoming, paused).copy(restLine = next?.let { restLine(it) }, crewLines = next?.let { crewLines(it) } ?: emptyList())
}

object Surfaces {
    private const val LIVE = 7001
    const val REFRESH = "refresh"
    var error: String? = null
        private set

    fun publish(context: Context, store: AppStore) {
        val payload = store.surfacePayload()
        updateWidgets(context, store, payload)
        updateLive(context, store, payload)
        scheduleRefresh(context, store, payload)
    }

    private fun openApp(context: Context, tab: Int) = PendingIntent.getActivity(context, 10 + tab,
        Intent(context, MainActivity::class.java).putExtra("tab", tab).setData(Uri.parse("crewclock://tab/$tab")),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    /** 09:00 at the departure airport on the day before an alarm. */
    private fun displayStart(store: AppStore, alarm: SurfaceAlarm): Long {
        val flight = store.flights.firstOrNull { it.departure == alarm.flightDeparture }
        val zone = Fmt.zoneId(flight?.let { store.zone(it.from) } ?: alarm.zone)
        return java.time.Instant.ofEpochMilli(alarm.at).atZone(zone).toLocalDate().minusDays(1).atTime(LocalTime.of(9, 0)).atZone(zone).toInstant().toEpochMilli()
    }

    /** A flight whose reminders have all passed stays until one hour after arrival. */
    private fun held(store: AppStore, p: SurfacePayload): Flight? {
        val now = System.currentTimeMillis()
        return store.flights.lastOrNull { f ->
            val own = store.flightAlarms(f)
            own.any { it.time <= now } && Airports.estimatedEnd(f) + AppStore.HOUR > now && p.alarms.none { it.flightDeparture == f.departure }
        }
    }

    private fun scheduleRefresh(context: Context, store: AppStore, p: SurfacePayload) {
        val now = System.currentTimeMillis()
        val moments = mutableListOf<Long>()
        p.alarms.forEach { moments.add(it.at); if (it.flightDeparture != null) moments.add(displayStart(store, it)) }
        store.flights.filter { store.isShown(it) }.take(3).forEach { f ->
            moments.add(f.departure); moments.add(Airports.estimatedEnd(f)); moments.add(Airports.estimatedEnd(f) + AppStore.HOUR)
            p.reportAt?.let { moments.add(it) }
        }
        val next = moments.filter { it > now }.minOrNull() ?: return
        val intent = Alarms.intent(context, REFRESH, "surface_refresh", "")
        runCatching { context.getSystemService(AlarmManager::class.java).setExactAndAllowWhileIdle(AlarmManager.RTC, next + 1000, intent) }
    }

    // MARK: Ongoing notification (the Live Activity's counterpart)

    private fun night(context: Context) = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES

    fun bitmap(context: Context, width: Float, height: Float, draw: (Canvas) -> Unit): Bitmap {
        val density = minOf(context.resources.displayMetrics.density, 2.5f)
        val bitmap = Bitmap.createBitmap((width * density).toInt().coerceAtLeast(1), (height * density).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
        Canvas(bitmap).apply { scale(density, density); draw(this) }
        return bitmap
    }

    private fun updateLive(context: Context, store: AppStore, p: SurfacePayload) {
        val notifications = NotificationManagerCompat.from(context)
        val now = System.currentTimeMillis()
        error = if (store.settings.liveActivity && !notifications.areNotificationsEnabled()) "Allow notifications so reminders can ring." else null
        val upcoming = p.alarms.filter { it.at > now }
        val flightCandidate = upcoming.filter { it.flightDeparture != null }.minByOrNull { it.at }
        val flightShown = flightCandidate != null && now >= displayStart(store, flightCandidate)
        var next = if (flightShown) flightCandidate else upcoming.filter { it.flightDeparture == null }.minByOrNull { it.at }
        var held = held(store, p)
        if (held != null && next != null && next.at < Airports.estimatedEnd(held) + AppStore.HOUR) held = null
        if (held != null) next = null
        if (!store.settings.liveActivity || (held == null && next == null) || !notifications.areNotificationsEnabled()) {
            notifications.cancel(LIVE)
            return
        }
        context.getSystemService(NotificationManager::class.java)
            .createNotificationChannel(NotificationChannel("live", L("Live Activity"), NotificationManager.IMPORTANCE_LOW))
        val flight = held ?: next?.flightDeparture?.let { dep -> store.flights.firstOrNull { it.departure == dep } }
        val label: String
        val target: Long
        val zone: String
        if (held != null) { label = L("Arrival"); target = Airports.estimatedEnd(held); zone = store.shown(held.to) ?: store.homeZone }
        else { label = next!!.label; target = next.at; zone = next.zone }
        val ahead = target > now
        val until = if (ahead) LF("Until %@", label) else label
        val clock = Fmt.time(target, zone)
        val title = flight?.let { "✈ ${it.number}  ${it.from} → ${it.to}" } ?: label
        val builder = NotificationCompat.Builder(context, "live")
            .setSmallIcon(R.drawable.ic_stat_alarm).setContentTitle(title).setContentText("$until · $clock")
            .setOngoing(true).setOnlyAlertOnce(true).setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC).setContentIntent(openApp(context, if (flight != null) 0 else 2))
        if (ahead) builder.setWhen(target).setShowWhen(true).setUsesChronometer(true).setChronometerCountDown(true)
        if (flight != null) {
            val card = store.cardPayload(flight)
            val nodes = CardRenderer.barNodes(card, now)
            val height = CardRenderer.stepBarHeight(nodes, 15f, 12f, 3f)
            val tint = if (night(context)) -1 else 0xFF1C2B45.toInt()
            val accent = if (night(context)) CardRenderer.ACCENT else CardRenderer.BLUE
            val views = RemoteViews(context.packageName, R.layout.live_flight)
            views.setTextViewText(R.id.title, title)
            views.setTextViewText(R.id.date, Fmt.cardDay(Fmt.ymd(flight.departure, store.zone(flight.from))))
            views.setTextViewText(R.id.label, until)
            views.setViewVisibility(R.id.countdown, if (ahead) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.clock, if (ahead) View.GONE else View.VISIBLE)
            views.setTextViewText(R.id.clock, if (held != null) card.arrivalTime ?: "—" else clock)
            if (ahead) {
                views.setChronometerCountDown(R.id.countdown, true)
                views.setChronometer(R.id.countdown, SystemClock.elapsedRealtime() + target - now, null, true)
            }
            views.setImageViewBitmap(R.id.bar, bitmap(context, 320f, height) {
                CardRenderer.stepBar(it, 0f, 0f, 320f, nodes, now, card.paused.map { a -> a.at }.toSet(), tint, accent, 15f, 12f, 3f)
            })
            views.setContentDescription(R.id.bar, nodes.joinToString { "${it.time} ${it.label}" })
            builder.setStyle(NotificationCompat.DecoratedCustomViewStyle()).setCustomBigContentView(views)
        } else {
            builder.setContentText("${L("Alarm")} $clock")
            val total = (next?.totalSeconds ?: 3600) * 1000L
            builder.setProgress(1000, ((target - now) * 1000 / total).toInt().coerceIn(0, 1000), false)
        }
        runCatching { notifications.notify(LIVE, builder.build()) }
    }

    // MARK: Widgets

    private val providers = listOf(SmallWidget::class.java, MediumWidget::class.java, LargeWidget::class.java)

    fun updateWidgets(context: Context, store: AppStore, payload: SurfacePayload = store.surfacePayload()) {
        val manager = AppWidgetManager.getInstance(context)
        providers.forEachIndexed { size, type ->
            for (id in manager.getAppWidgetIds(ComponentName(context, type))) widget(context, store, payload, manager, id, size)
        }
    }

    private fun widget(context: Context, store: AppStore, p: SurfacePayload, manager: AppWidgetManager, id: Int, size: Int) {
        val options = manager.getAppWidgetOptions(id)
        val w = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).takeIf { it > 0 }?.toFloat() ?: listOf(150f, 320f, 320f)[size]
        val h = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT).takeIf { it > 0 }?.toFloat() ?: listOf(150f, 150f, 320f)[size]
        val now = System.currentTimeMillis()
        val views = RemoteViews(context.packageName, if (size == 0) R.layout.widget_small else R.layout.widget_medium)
        val departure = p.departureAt
        // Another flight's reminder under this flight's header would read as this flight's.
        fun own(a: SurfaceAlarm) = a.flightDeparture == null || departure == null || Math.abs(a.flightDeparture - departure) < 60_000
        val upcoming = p.alarms.filter { it.at > now && own(it) }
        val primary = upcoming.firstOrNull { it.flightDeparture != null } ?: upcoming.firstOrNull()
        var countdown: Long? = null
        val description: String
        val image = bitmap(context, w, h) { c ->
            when {
                size == 2 && p.departureAirport != null -> CardRenderer.large(context, c, w, h, p, now)
                size == 1 && primary != null && p.departureAirport != null -> { CardRenderer.medium(context, c, w, h, p, primary); countdown = primary.at }
                size == 0 && p.departureAirport != null -> {
                    val alarm = p.alarms.firstOrNull { it.flightDeparture != null && it.at > now && own(it) }
                    val arrival = p.arrivalAt
                    val info = when {
                        alarm != null -> Triple(alarm.label, Fmt.time(alarm.at, alarm.zone), alarm.at)
                        departure != null && departure > now -> Triple(L("Departure"), p.departureTime ?: "—", departure)
                        arrival != null -> Triple(L("Arrival"), p.arrivalTime ?: "—", arrival)
                        else -> Triple(L("Departure"), p.departureTime ?: "—", 0L)
                    }
                    CardRenderer.small(context, c, w, h, p, info.first, info.second)
                    countdown = info.third.takeIf { it > now }
                }
                else -> CardRenderer.empty(context, c, w, h, L(if (p.departureAirport == null) "No upcoming flights" else "No upcoming alarm"))
            }
        }
        description = if (p.departureAirport == null) L("No upcoming flights")
        else "${p.flightNumber} ${p.departureAirport} ${p.departureTime} → ${p.arrivalAirport} ${p.arrivalTime ?: ""}" + (primary?.let { ", ${it.label} ${Fmt.time(it.at, it.zone)}" } ?: "")
        views.setImageViewBitmap(R.id.card, image)
        views.setContentDescription(R.id.card, description)
        val target = countdown
        views.setViewVisibility(R.id.countdown, if (target != null) View.VISIBLE else View.GONE)
        if (target != null) {
            views.setChronometerCountDown(R.id.countdown, true)
            views.setChronometer(R.id.countdown, SystemClock.elapsedRealtime() + target - now, null, true)
        }
        views.setOnClickPendingIntent(R.id.root, openApp(context, 0))
        manager.updateAppWidget(id, views)
    }
}

abstract class CrewWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = Surfaces.updateWidgets(context, AppStore.get(context))
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) =
        Surfaces.updateWidgets(context, AppStore.get(context))
}
class SmallWidget : CrewWidget()
class MediumWidget : CrewWidget()
class LargeWidget : CrewWidget()
