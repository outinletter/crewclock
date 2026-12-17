package com.addvalue.crewclock

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.serialization.json.Json
import java.io.File
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.temporal.ChronoUnit

data class RestPlan(val periods: List<Pair<Long, Long>>, val alarms: List<AlarmRecord>)
data class RibbonAxis(val label: String, val ticks: List<Pair<Float, String>>)
data class DutyRibbon(
    val dep: Float, val arr: Float?, val prep: Float, val steps: List<Float>, val axes: List<RibbonAxis>,
    val wocl: List<Pair<Float, Float>>, val home: String, val woclFlightMinutes: Int?, val now: Float?,
)

/** Port of Store.swift. One instance per process, shared by the screens, the alarm receivers and the widgets. */
class AppStore private constructor(private val context: Context) {
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    private val file = File(context.filesDir, "crewclock_state.json")

    var state by mutableStateOf(load())
        private set
    var selectedFlightID by mutableStateOf<String?>(null)
    var notice by mutableStateOf<String?>(null)
    var tab by mutableIntStateOf(0)
    var rosterDay by mutableStateOf(LocalDate.now().toString())
    var followUpcoming = true
    /** Bumped when the saved iFlight data changes, so screens that show it redraw. */
    var iflightRevision by mutableIntStateOf(0)

    private fun load() = runCatching { json.decodeFromString<PersistedState>(file.readText()) }.getOrDefault(PersistedState())

    private fun commit(next: PersistedState) {
        state = next
        Lang.code = next.settings.language
        runCatching { file.writeText(json.encodeToString(PersistedState.serializer(), next)) }
        publish()
    }

    /** Books the alarms and redraws the widgets and the ongoing notification. */
    fun publish() {
        Alarms.sync(context, this)
        Surfaces.publish(context, this)
    }

    val settings get() = state.settings
    val flights get() = state.flights.sortedBy { it.departure }
    val alarms get() = state.alarms
    val intervals get() = state.intervals
    fun flight(id: String?) = state.flights.firstOrNull { it.id == id }
    fun newID() = "${System.currentTimeMillis()}${(0..999).random()}"

    val deviceZone: String get() = java.time.ZoneId.systemDefault().id
    val home get() = settings.codes(false)[0]
    val homeZone get() = zone(home) ?: "UTC"
    fun zone(code: String): String? = settings.airportZones[code] ?: Airports.zone(code)
    /** Zone used to display flight times: UTC when the Z switch is on. */
    fun shown(code: String) = if (settings.displayUTC) "UTC" else zone(code)
    val suffix get() = if (settings.displayUTC) "Z" else "L"

    // MARK: Lookup

    fun groundGap(f: Flight): Pair<Int, Flight>? {
        val previous = flights.lastOrNull { it.departure < f.departure } ?: return null
        val arrival = previous.arrival ?: return null
        val minutes = ((f.departure - arrival) / MINUTE).toInt()
        return if (minutes >= 0) minutes to previous else null
    }

    /** Layover at an outstation until the next flight leaves from there. */
    fun layover(f: Flight): Pair<Int, Flight>? {
        val arrival = f.arrival ?: return null
        if (f.to in settings.codes(false) + settings.codes(true)) return null
        val next = flights.firstOrNull { it.departure > f.departure } ?: return null
        val minutes = ((next.departure - arrival) / MINUTE).toInt()
        return if (next.from == f.to && minutes >= MIN_LAYOVER) minutes to next else null
    }

    /** Calendar days between departure and arrival in the shown time (the "+1" next to the arrival time). */
    fun arrivalDays(f: Flight): Int {
        val arrival = f.arrival ?: return 0
        val dep = Fmt.date(Fmt.ymd(f.departure, shown(f.from))) ?: return 0
        val arr = Fmt.date(Fmt.ymd(arrival, shown(f.to))) ?: return 0
        return java.time.temporal.ChronoUnit.DAYS.between(dep, arr).toInt()
    }

    fun hotel(f: Flight): String? {
        val arrival = f.arrival ?: return null
        val lay = layover(f) ?: return null
        val hotels = IFlightStore.cache.hotels
        var day = Fmt.date(Fmt.ymd(arrival, zone(f.to))) ?: return null
        val last = Fmt.ymd(lay.second.departure, zone(lay.second.from))
        val days = mutableListOf<String>()
        for (i in 0..14) { if (day.toString() > last) break; days.add(day.toString()); day = day.plusDays(1) }
        Fmt.date(Fmt.ymd(arrival, zone(f.to)))?.let { days.add(it.minusDays(1).toString()) }
        return days.firstNotNullOfOrNull { hotels["${f.to}|$it"] }
    }

    /** The hotel stay a flight belongs to: the one it leaves from, or else the one after its arrival. */
    fun stayContext(f: Flight): Triple<Flight, Int, Flight>? {
        val previous = flights.lastOrNull { it.departure < f.departure }
        val before = previous?.let { layover(it) }
        if (previous != null && before != null && before.second.id == f.id) return Triple(previous, before.first, f)
        return layover(f)?.let { Triple(f, it.first, it.second) }
    }

    /** The outstation stay that covers a roster day. */
    fun stay(day: String) = flights.lastOrNull { f ->
        val arrival = f.arrival
        val lay = layover(f)
        arrival != null && lay != null && Fmt.ymd(arrival, zone(f.to)) <= day && day <= Fmt.ymd(lay.second.departure, zone(lay.second.from))
    }

    val expiringDocuments get() = state.documents.filter { it.daysLeft <= 90 }.sortedBy { it.expiry }

    /** A flight stays on the cards until one hour after it arrives. */
    fun isShown(f: Flight) = Airports.estimatedEnd(f) + HOUR > System.currentTimeMillis()

    val upcomingFlight get() = flights.firstOrNull { it.departure > System.currentTimeMillis() }

    /** The flight on the Briefing card, the widgets and the ongoing notification when none is chosen. */
    val activeFlight: Flight?
        get() {
            val now = System.currentTimeMillis()
            val keep = flights.lastOrNull { f ->
                isShown(f) && (f.departure <= now || alarms.any { it.kind == AlarmKind.flight && it.flightID == f.id && it.time <= now })
            } ?: return upcomingFlight
            val ringing = alarms.filter { it.kind == AlarmKind.flight && it.active && it.time > now }.minByOrNull { it.time }
            if (ringing != null && ringing.flightID != keep.id && ringing.time < Airports.estimatedEnd(keep) + HOUR) return flight(ringing.flightID) ?: keep
            return keep
        }
    val briefingFlight get() = flight(selectedFlightID) ?: activeFlight

    fun flightAlarms(f: Flight) = alarms.filter { it.kind == AlarmKind.flight && it.flightID == f.id }.sortedBy { it.time }
    fun flightLabel(f: Flight) = "${Fmt.ymd(f.departure, zone(f.from))} ${f.number} ${f.from} → ${f.to}"

    fun group(f: Flight, s: AppSettings = settings) = when (f.from) {
        in s.codes(true) -> PresetGroup.dom
        in s.codes(false) -> PresetGroup.base
        else -> PresetGroup.intl
    }

    /** Reminders that would ring before the previous flight lands at this station are left out. */
    private fun buildFlightAlarms(f: Flight, all: List<Flight>, s: AppSettings): List<AlarmRecord> {
        val landing = all.filter { it.id != f.id && it.departure < f.departure }.maxByOrNull { it.departure }?.takeIf { it.to == f.from }?.arrival
        return s.presetList(group(f, s)).map { it to f.departure - it.minutes * MINUTE }
            .filter { (_, at) -> landing == null || at >= landing }
            .map { (p, at) -> AlarmRecord("${f.id}_${p.id}", p.label, at, AlarmKind.flight, armed = p.enabled, flightID = f.id) }
    }

    fun status(a: AlarmRecord) = when {
        a.dismissed -> "Done"
        !a.armed -> "Paused"
        a.time < System.currentTimeMillis() -> "Time passed"
        !Alarms.authorized(context) -> "Alarm permission required"
        else -> "Scheduled"
    }

    /** Drops finished one-shot records, as the iOS app does on refresh. */
    fun refresh() {
        val now = System.currentTimeMillis()
        val kept = alarms.filterNot {
            (it.kind != AlarmKind.flight && it.dismissed) || (it.kind == AlarmKind.personal && it.time < now - 10 * MINUTE)
        }
        if (kept.size != alarms.size) commit(state.copy(alarms = kept)) else publish()
    }

    /** Runs a change and reports failures in an alert. */
    fun run(work: () -> Unit) {
        try { work() } catch (e: Exception) { notice = L(e.message ?: "Error") }
    }

    // MARK: Roster import

    fun matchingFlight(p: Flight, list: List<Flight> = state.flights): Flight? {
        list.firstOrNull { it.id == p.id }?.let { return it }
        val day = Fmt.ymd(p.departure, zone(p.from) ?: p.departureZone)
        val matches = list.filter { it.number == p.number && it.from == p.from && it.to == p.to && Fmt.ymd(it.departure, zone(it.from)) == day }
        if (matches.size > 1) throw AppError("Multiple flights match. Edit those flights individually.")
        return matches.firstOrNull()
    }

    fun importChange(p: Flight): String {
        val old = runCatching { matchingFlight(p) }.getOrNull() ?: return "New"
        return if (old.departure == p.departure && old.arrival == p.arrival) "Unchanged" else "Changed"
    }

    fun timesText(f: Flight): String {
        val dep = "${Fmt.stamp(f.departure, zone(f.from))} ${f.from} (L)"
        val arr = f.arrival?.let { "${Fmt.stamp(it, zone(f.to))} ${f.to} (L)" } ?: L("arrival unknown")
        return "$dep → $arr"
    }

    fun importFlights(imported: List<Flight>, duties: List<Duty>? = null) {
        var s = settings
        for (p in imported) {
            for ((airport, z) in listOf(p.from to p.departureZone, p.to to p.arrivalZone)) {
                if (z.isNullOrEmpty()) continue
                if (runCatching { java.time.ZoneId.of(z) }.isFailure) throw AppError("Unknown time zone $z.")
                if (Airports.zone(airport) != z) s = s.copy(airportZones = s.airportZones + (airport to z))
            }
            if (s.airportZones[p.from] == null && Airports.zone(p.from) == null)
                throw AppError("Confirm the departure airport time zone for ${p.from} using manual entry.")
        }
        var days = state.duties
        if (duties != null) {
            val dates = duties.map { it.date }.toSet()
            days = days.filter { it.date !in dates } + duties
        }
        var list = state.flights
        var records = alarms
        val now = System.currentTimeMillis()
        for (p in imported) {
            var f = p.copy(departureZone = null, arrivalZone = null)
            val old = matchingFlight(p, list)
            if (old != null) {
                val shift = f.departure - old.departure
                f = f.copy(id = old.id, arrival = f.arrival ?: old.arrival?.plus(shift))
                val had = records.any { it.kind == AlarmKind.flight && it.flightID == old.id }
                list = list.map { if (it.id == old.id) f else it }
                records = records.map { if (it.kind == AlarmKind.flight && it.flightID == old.id) it.copy(time = it.time + shift) else it }
                if (shift != 0L || old.arrival != f.arrival) records = records.filterNot { it.kind == AlarmKind.rest && it.flightID == old.id }
                if (!had && f.departure > now) records = records + buildFlightAlarms(f, list, s)
            } else {
                list = list + f
                // Imported history gets no reminders.
                if (f.departure > now) records = records + buildFlightAlarms(f, list, s)
            }
        }
        commit(state.copy(flights = list, alarms = records, duties = days, settings = s))
    }

    /** Moves a flight and every alarm linked to it by the same amount. */
    fun shiftFlight(f: Flight, minutes: Int) {
        if (minutes == 0) return
        val shift = minutes * MINUTE
        commit(state.copy(
            flights = state.flights.map { if (it.id == f.id) it.copy(departure = it.departure + shift, arrival = it.arrival?.plus(shift)) else it },
            alarms = alarms.map { if (it.flightID == f.id) it.copy(time = it.time + shift) else it }))
    }

    fun deleteFlight(f: Flight) = commit(state.copy(flights = state.flights.filter { it.id != f.id }, alarms = alarms.filter { it.flightID != f.id },
        briefings = state.briefings - f.id, settings = settings.copy(restPlans = settings.restPlans - f.id)))

    fun clearRoster() {
        IFlightStore.erase()
        IFlightPortal.signOut()
        iflightRevision++
        selectedFlightID = null
        commit(state.copy(flights = emptyList(), duties = emptyList(), briefings = emptyMap(), settings = settings.copy(restPlans = emptyMap()),
            alarms = alarms.filterNot { it.kind == AlarmKind.flight || it.kind == AlarmKind.rest }))
    }

    // MARK: Alarms

    fun saveAlarm(record: AlarmRecord) = commit(state.copy(alarms = alarms.filter { it.id != record.id } + record))
    fun toggleAlarm(id: String, armed: Boolean) =
        commit(state.copy(alarms = alarms.map { if (it.id == id) it.copy(armed = armed, dismissed = if (armed) false else it.dismissed) else it }))
    fun deleteAlarm(id: String) = commit(state.copy(alarms = alarms.filter { it.id != id }))

    fun savePersonal(existing: AlarmRecord?, label: String, time: Long) {
        if (time <= System.currentTimeMillis()) throw AppError("Choose a future reminder time.")
        if (label.length > 100) throw AppError("Use a label within 100 characters.")
        val base = existing ?: AlarmRecord(newID(), "", time, AlarmKind.personal)
        saveAlarm(base.copy(label = label.trim(), time = time, zone = deviceZone, armed = true, dismissed = false))
    }

    fun addTimer(label: String, minutes: Int) {
        if (minutes !in 1..10080) throw AppError("Choose 1 minute to 7 days.")
        saveAlarm(AlarmRecord("timer_${newID()}", label.trim().ifEmpty { "Timer" }, System.currentTimeMillis() + minutes * MINUTE, AlarmKind.timer, durationMinutes = minutes))
    }

    fun saveFlightReminder(f: Flight, existing: AlarmRecord?, label: String, minutesBefore: Int) {
        val name = label.trim()
        if (name.isEmpty() || name.length > 100 || minutesBefore !in 0..10080) throw AppError("Enter a reminder label and a valid hours/minutes offset.")
        val at = f.departure - minutesBefore * MINUTE
        if (at <= System.currentTimeMillis()) throw AppError("Choose a future reminder time.")
        val base = existing ?: AlarmRecord("${f.id}_${newID()}", name, at, AlarmKind.flight, flightID = f.id)
        saveAlarm(base.copy(label = name, time = at, dismissed = false))
    }

    /** Stop on a ringing alarm. A repeating reminder books its next turn or turns itself off. */
    fun stopped(id: String) {
        val interval = intervals.firstOrNull { it.id == id }
        if (interval != null) {
            val count = interval.firedCount + 1
            val next = if (interval.repeatCount > 0 && count >= interval.repeatCount) interval.copy(enabled = false, firedCount = count)
            else interval.copy(anchor = System.currentTimeMillis() + interval.workMinutes * MINUTE, firedCount = count)
            commit(state.copy(intervals = intervals.map { if (it.id == id) next else it }))
            return
        }
        commit(state.copy(alarms = alarms.mapNotNull {
            if (it.id != id) it else if (it.kind == AlarmKind.flight) it.copy(dismissed = true) else null
        }))
    }

    fun saveIntervals(next: List<IntervalReminder>) {
        if (next.size > 16) throw AppError("Up to 16 repeating reminders are allowed.")
        if (next.any { it.label.isBlank() || it.label.length > 100 || it.minutes !in 1..10080 }) throw AppError("Invalid repeating reminder.")
        val now = System.currentTimeMillis()
        commit(state.copy(intervals = next.map { r ->
            val old = intervals.firstOrNull { it.id == r.id }
            val unchanged = old != null && old.enabled && old.minutes == r.minutes && old.workMinutes == r.workMinutes && old.repeatCount == r.repeatCount && old.label == r.label
            if (unchanged && r.enabled) r.copy(anchor = old!!.anchor, firedCount = old.firedCount) else r.copy(anchor = now, firedCount = 0)
        }))
    }

    // MARK: Documents

    fun saveDocument(item: DocumentItem) = commit(state.copy(documents = (state.documents.filter { it.id != item.id } + item).sortedBy { it.expiry }))
    fun deleteDocument(id: String) = commit(state.copy(documents = state.documents.filter { it.id != id }))

    // MARK: Settings

    fun updateSettings(mutate: (AppSettings) -> AppSettings) {
        val previous = settings
        val next = mutate(previous)
        if (next == previous) return
        val basesChanged = previous.baseApt != next.baseApt || previous.domesticBaseApt != next.domesticBaseApt
        var records = alarms
        val now = System.currentTimeMillis()
        for (f in state.flights) {
            val g = group(f, next); val oldGroup = group(f, previous)
            if (previous.presetList(g) == next.presetList(g) && !basesChanged) continue
            val generated = buildFlightAlarms(f, state.flights, next)
            val ids = generated.map { it.id }.toSet()
            val oldPresets = previous.presetList(oldGroup).associateBy { "${f.id}_${it.id}" }
            for (updated in generated) {
                val i = records.indexOfFirst { it.id == updated.id }
                if (i >= 0) {
                    var r = records[i]
                    // A moved reminder that is in the future again must ring again.
                    if (r.time != updated.time && updated.time > now) r = r.copy(dismissed = false)
                    r = r.copy(time = updated.time, label = updated.label)
                    val old = oldPresets[updated.id]
                    if (old != null && old.enabled != updated.armed) r = r.copy(armed = updated.armed, dismissed = if (updated.armed) false else r.dismissed)
                    records = records.toMutableList().also { it[i] = r }
                } else if (f.departure > now) records = records + updated
            }
            records = records.filterNot { it.id in oldPresets.keys && it.id !in ids }
        }
        commit(state.copy(settings = next, alarms = records))
    }

    // MARK: Briefing

    fun briefing(f: Flight) = state.briefings[f.id]
        ?: listOf("Roster and departure time", "Crew documents packed", "Passport & VISA", "Personal bag ready").mapIndexed { i, s -> PrepTask("task_$i", s) }

    fun setTasks(f: Flight, tasks: List<PrepTask>) = commit(state.copy(briefings = state.briefings + (f.id to tasks)))

    // MARK: In-flight rest

    val restFlights get() = flights.filter { (it.arrival ?: 0L) > System.currentTimeMillis() }
    fun restAlarms(f: Flight) = alarms.filter { it.kind == AlarmKind.rest && it.flightID == f.id }

    fun restPlan(f: Flight, c: RestConfig): RestPlan {
        val arrival = f.arrival ?: throw AppError("This flight has no arrival time.")
        val delay = c.delay * MINUTE
        val manual = c.manual?.sortedBy { it.start }
        val periods: List<Pair<Long, Long>> = if (!manual.isNullOrEmpty()) {
            for (p in manual) {
                if (p.end <= p.start) throw AppError("A rest must end after it starts.")
                if (p.start < f.departure || p.end > arrival + maxOf(delay, 0)) throw AppError("Rest times must be within the flight.")
            }
            for (i in 1 until manual.size) if (manual[i].start < manual[i - 1].end) throw AppError("Rest periods overlap.")
            manual.map { it.start to it.end }
        } else restPeriods(f.departure + delay, arrival + delay, c)
        val count = periods.size
        val mine = c.mine.coerceIn(0, count - 1)
        val marks = LinkedHashMap<Long, String>()
        if (c.all) {
            for (i in 0 until count) marks[periods[i].first] = "Rest ${i + 1}/$count starts"
            marks[periods[count - 1].second] = "Rest $count/$count ends"
        }
        val tag = if (!manual.isNullOrEmpty()) " · Group ${'A' + minOf(mine, 25)}" else if (c.group.isEmpty()) "" else " · Group ${c.group}"
        marks[periods[mine].first] = "My rest starts (${mine + 1}/$count)$tag"
        marks[periods[mine].second] = "My rest ends (${mine + 1}/$count)$tag"
        val now = System.currentTimeMillis()
        return RestPlan(periods, marks.keys.filter { it > now }.sorted().map { t ->
            AlarmRecord("rest_${f.id}_${t / MINUTE}", "${f.number} · ${marks[t]}", t, AlarmKind.rest, flightID = f.id)
        })
    }

    private fun restPeriods(dep: Long, arr: Long, c: RestConfig): List<Pair<Long, Long>> {
        val five = 5 * MINUTE
        val start = Math.floorDiv(dep + c.after * MINUTE + five - 1, five) * five
        val end = Math.floorDiv(arr - c.before * MINUTE, five) * five
        val total = (end - start) / MINUTE
        if (c.periods !in 2..4) throw AppError("Choose 2 to 4 rest periods.")
        val gaps = c.service * (c.periods - 1)
        if (total - gaps < c.periods * 20) throw AppError("Not enough flight time for these rest periods.")
        val slot = (total - gaps).toDouble() / c.periods
        fun round5(minutes: Double) = Math.round((start + minutes * MINUTE) / five.toDouble()) * five
        return (0 until c.periods).map { i ->
            (if (i == 0) start else round5(slot * i + c.service * i)) to (if (i == c.periods - 1) end else round5(slot * (i + 1) + c.service * i))
        }
    }

    /** "My rest 11:35–18:35 (7h 00m)" from the saved rest plan, if any. */
    fun restLine(f: Flight): String? {
        val c = settings.restPlans[f.id] ?: return null
        val p = runCatching { restPlan(f, c) }.getOrNull()?.periods?.getOrNull(c.mine) ?: return null
        val z = shown(f.from)
        return "${L("My rest")} ${Fmt.time(p.first, z)}–${Fmt.time(p.second, z)} (${Fmt.span(((p.second - p.first) / MINUTE).toInt())})"
    }

    fun saveRestPlan(f: Flight, config: RestConfig?) {
        val next = config?.let { restPlan(f, it).alarms }
        if (next != null && next.isEmpty()) throw AppError("All rest changeovers have passed.")
        val live = state.flights.map { it.id }.toSet()
        var plans = settings.restPlans.filterKeys { it in live }
        plans = if (config == null) plans - f.id else plans + (f.id to config)
        commit(state.copy(alarms = alarms.filterNot { it.kind == AlarmKind.rest && it.flightID == f.id } + (next ?: emptyList()),
            settings = settings.copy(restPlans = plans)))
    }

    // MARK: Duty ribbon

    fun dutyRibbon(f: Flight): DutyRibbon {
        val dep = f.departure
        val arrival = f.arrival?.takeIf { it > dep }
        val stepTimes = flightAlarms(f).map { it.time }
        val first = minOf(dep - HOUR, stepTimes.minOrNull() ?: dep)
        val start = first - 30 * MINUTE
        val end = (arrival ?: (dep + 2 * HOUR)) + 30 * MINUTE
        val total = (end - start).toDouble()
        fun at(t: Long) = ((t - start) / total).coerceIn(0.0, 1.0).toFloat()
        val hours = total / HOUR
        val every = listOf(1, 2, 3, 4, 6, 12).firstOrNull { hours / it <= 7 } ?: 24
        val ticks = mutableListOf<Long>()
        zone(f.from)?.let { z ->
            var t = Fmt.zoneId(z).let { id -> java.time.Instant.ofEpochMilli(start).atZone(id).truncatedTo(ChronoUnit.HOURS) }
            if (t.toInstant().toEpochMilli() < start) t = t.plusHours(1)
            while (t.toInstant().toEpochMilli() <= end) {
                if (t.hour % every == 0) ticks.add(t.toInstant().toEpochMilli())
                t = t.plusHours(1)
            }
        }
        val seen = HashSet<String>()
        val axes = listOf(f.from to zone(f.from), f.to to zone(f.to), home to zone(home), "UTC" to "UTC").mapNotNull { (label, z) ->
            if (z == null || !seen.add(z)) null else RibbonAxis(label, ticks.map { t ->
                val minute = Fmt.format(t, "mm", z)
                at(t) to if (minute == "00") Fmt.format(t, "HH", z) else Fmt.time(t, z)
            })
        }
        val wocl = mutableListOf<Pair<Float, Float>>()
        var woclMinutes = 0L
        val homeId = Fmt.zoneId(homeZone)
        val day = java.time.Instant.ofEpochMilli(start).atZone(homeId).toLocalDate()
        for (i in -1L..(total / DAY).toLong() + 1) {
            val base = day.plusDays(i)
            val from = LocalDateTime.of(base, LocalTime.of(2, 0)).atZone(homeId).toInstant().toEpochMilli()
            val to = LocalDateTime.of(base, LocalTime.of(6, 0)).atZone(homeId).toInstant().toEpochMilli()
            if (to <= start || from >= end) continue
            wocl.add(at(from) to at(to))
            if (arrival != null) {
                val a = maxOf(from, dep); val b = minOf(to, arrival)
                if (b > a) woclMinutes += (b - a) / MINUTE
            }
        }
        val now = System.currentTimeMillis()
        return DutyRibbon(at(dep), arrival?.let { at(it) }, at(first), stepTimes.map { at(it) }, axes, wocl, home,
            if (arrival == null) null else woclMinutes.toInt(), if (now in (start + 1) until end) at(now) else null)
    }

    // MARK: Time bar

    /** Preparation reminders and departure (or departure and arrival once airborne). */
    fun barNodes(f: Flight, now: Long): List<BarNode> {
        val zone = shown(f.from) ?: deviceZone
        val arr = f.arrival
        if (f.departure <= now && arr != null && arr > f.departure)
            return listOf(BarNode(Fmt.time(f.departure, zone), L("Departure"), f.departure), BarNode(Fmt.time(arr, shown(f.to) ?: zone), L("Arrival"), arr))
        val report = if (settings.reportMinutes > 0) f.departure - settings.reportMinutes * MINUTE else null
        return BarNode.slots(
            flightAlarms(f).map { BarNode(Fmt.time(it.time, zone), L(it.label), it.time) },
            report?.let { BarNode(Fmt.time(it, zone), L("Show-Up"), it) },
            BarNode(Fmt.time(f.departure, zone), L("Departure"), f.departure), now)
    }

    /** Reminder times that will not ring, so the time bar's plane skips them. */
    fun silentTimes(f: Flight) = flightAlarms(f).filter { !it.active }.map { it.time }.toSet()

    // MARK: Roster day

    fun flightsOn(day: String) = flights.filter { Fmt.ymd(it.departure, zone(it.from)) == day }
    fun flightsArriving(day: String) = flights.filter { f ->
        f.arrival != null && Fmt.ymd(f.arrival, zone(f.to)) == day && Fmt.ymd(f.departure, zone(f.from)) != day
    }
    fun followUpcomingDay() {
        if (!followUpcoming) return
        val next = activeFlight ?: return
        rosterDay = Fmt.ymd(next.departure, zone(next.from))
    }
    fun showInRoster(f: Flight) {
        followUpcoming = false
        rosterDay = Fmt.ymd(f.departure, zone(f.from))
        tab = 1
    }

    // MARK: iFlight link

    private fun localInstant(day: String, time: String, zone: String, offset: Long = 0): Long? {
        val t = time.split(":").mapNotNull { it.toIntOrNull() }
        val d = Fmt.date(day) ?: return null
        if (t.size != 2 || t[0] !in 0..23 || t[1] !in 0..59) return null
        return LocalDateTime.of(d.plusDays(offset), LocalTime.of(t[0], t[1])).atZone(Fmt.zoneId(zone)).toInstant().toEpochMilli()
    }

    private fun seoulDay(millis: Long) = Fmt.ymd(millis, "Asia/Seoul")

    /** Local calendar days between departure and arrival (the "+1" next to the arrival time). */
    fun arrivalDayOffset(d: IFlightDuty): Int {
        val leg = d.legTimes ?: return 0
        val departs = leg.departs ?: return 0
        val arrives = leg.arrives ?: return 0
        val fromZone = zone(leg.from) ?: return 0
        val toZone = zone(leg.to) ?: return 0
        val dep = (-1L..1L).mapNotNull { localInstant(d.day, departs, fromZone, it) }.firstOrNull { seoulDay(it) == d.day } ?: return 0
        val arr = (-1L..2L).mapNotNull { localInstant(d.day, arrives, toZone, it) }.filter { it - dep >= 30 * MINUTE }.minOrNull() ?: return 0
        return ChronoUnit.DAYS.between(Fmt.date(Fmt.ymd(dep, fromZone)), Fmt.date(Fmt.ymd(arr, toZone))).toInt()
    }

    /** Brings flights and non-flight duties fetched from the iFlight portal into the roster. */
    fun importIFlight(list: List<IFlightDuty>) {
        val parsed = mutableListOf<Flight>()
        val days = mutableListOf<Duty>()
        for (d in list) {
            if (d.isFlight) {
                val number = d.code.replace(" ", "")
                val leg = d.legTimes ?: continue
                if (!Regex("^[A-Z0-9]{2}\\d{1,4}[A-Z]?$").matches(number)) continue
                val fromZone = zone(leg.from) ?: continue
                val toZone = zone(leg.to) ?: continue
                // The portal lists a flight on its local departure date at the departure airport.
                val dep = if (leg.departs != null) {
                    localInstant(d.day, leg.departs, fromZone)
                } else {
                    // Return sectors list only the arrival time: take the departure already in the roster.
                    state.flights.firstOrNull { it.number == number && it.from == leg.from && it.to == leg.to && Fmt.ymd(it.departure, fromZone) == d.day }?.departure
                } ?: continue
                val arrival = leg.arrives?.let { a -> (-1L..2L).mapNotNull { localInstant(d.day, a, toZone, it) }.filter { it - dep >= 30 * MINUTE }.minOrNull() }
                var p = Flight("$number|${leg.from}|${dep / 1000}", number, leg.from, leg.to, dep, arrival)
                if (p.arrival == null) runCatching { matchingFlight(p) }.getOrNull()?.takeIf { it.departure == dep }?.let { p = p.copy(arrival = it.arrival) }
                parsed.add(p)
            } else if (d.itemType == "ACY") {
                val up = d.code.uppercase()
                fun has(pattern: String) = Regex(pattern).containsMatchIn(up)
                days.add(Duty(d.day, d.code, when {
                    has("^(DO|RDO|ATDO|OFF|ALV|ALM|DONGBAN)$") -> "Off / leave"
                    has("RESERVE|STANDBY|SBY") -> "Reserve"
                    has("CRM|UPRT|EMER|SAFE_MT|SIM|TRAIN|REC|GS\\d|^COM") -> "Training"
                    else -> "Other duty"
                }))
            }
        }
        iflightRevision++
        if (parsed.isEmpty() && days.isEmpty()) return
        run {
            importFlights(parsed, days.ifEmpty { null })
            // A copy of a listed flight saved on another date (an older import or sync) is outdated: the portal is current.
            state.flights.filter { old ->
                val gaps = parsed.filter { it.number == old.number && it.from == old.from && it.to == old.to }.map { kotlin.math.abs(it.departure - old.departure) }
                gaps.isNotEmpty() && gaps.none { it < MINUTE } && gaps.any { it <= 36 * HOUR }
            }.forEach { deleteFlight(it) }
        }
    }

    companion object {
        const val MINUTE = 60_000L
        const val HOUR = 3_600_000L
        const val DAY = 86_400_000L
        /** Shorter waits at an outstation are a turnaround, not a hotel layover. */
        const val MIN_LAYOVER = 360
        @Volatile private var instance: AppStore? = null

        fun get(context: Context): AppStore = instance ?: synchronized(this) {
            instance ?: run {
                val app = context.applicationContext
                Lang.load(app); Airports.load(app); IFlightStore.load(app)
                AppStore(app).also { Lang.code = it.state.settings.language; instance = it }
            }
        }
    }
}
