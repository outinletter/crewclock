package com.addvalue.crewclock

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.serialization.json.Json
import java.io.File

/** Port of the flight, reminder and layover rules in Store.swift. */
class AppStore(private val context: Context) {
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    private val file = File(context.filesDir, "crewclock_state.json")

    var state by mutableStateOf(load())
        private set
    var selectedFlightID by mutableStateOf<String?>(null)
    var notice by mutableStateOf<String?>(null)

    init { Lang.code = state.settings.language }

    private fun load() = runCatching { json.decodeFromString<PersistedState>(file.readText()) }.getOrDefault(PersistedState())

    private fun commit(next: PersistedState) {
        val previous = state.alarms
        state = next
        Lang.code = next.settings.language
        runCatching { file.writeText(json.encodeToString(PersistedState.serializer(), next)) }
        Alarms.sync(context, previous, next.alarms)
    }

    val settings get() = state.settings
    val flights get() = state.flights.sortedBy { it.departure }
    fun flight(id: String?) = state.flights.firstOrNull { it.id == id }
    fun zone(code: String) = Airports.zone(code)
    /** Zone used to display flight times: UTC when the Z switch is on. */
    fun shown(code: String) = if (settings.displayUTC) "UTC" else zone(code)
    val suffix get() = if (settings.displayUTC) "Z" else "L"

    /** A flight stays on the cards until one hour after it arrives. */
    fun isShown(f: Flight) = Airports.estimatedEnd(f) + HOUR > System.currentTimeMillis()

    val activeFlight: Flight?
        get() {
            val now = System.currentTimeMillis()
            val upcoming = flights.firstOrNull { it.departure > now }
            val keep = flights.lastOrNull { f ->
                isShown(f) && (f.departure <= now || state.alarms.any { it.kind == AlarmKind.flight && it.flightID == f.id && it.time <= now })
            } ?: return upcoming
            val ringing = state.alarms.filter { it.kind == AlarmKind.flight && it.active && it.time > now }.minByOrNull { it.time }
            if (ringing != null && ringing.flightID != keep.id && ringing.time < Airports.estimatedEnd(keep) + HOUR) return flight(ringing.flightID) ?: keep
            return keep
        }
    val briefingFlight get() = flight(selectedFlightID) ?: activeFlight

    fun flightAlarms(f: Flight) = state.alarms.filter { it.kind == AlarmKind.flight && it.flightID == f.id }.sortedBy { it.time }

    fun group(f: Flight) = when (f.from) {
        in settings.codes(true) -> PresetGroup.dom
        in settings.codes(false) -> PresetGroup.base
        else -> PresetGroup.intl
    }

    /** Reminders that would ring before the previous flight lands at this station are left out. */
    private fun buildFlightAlarms(f: Flight, all: List<Flight>): List<AlarmRecord> {
        val landing = all.filter { it.id != f.id && it.departure < f.departure }.maxByOrNull { it.departure }?.takeIf { it.to == f.from }?.arrival
        return settings.presetList(group(f)).map { it to f.departure - it.minutes * MINUTE }
            .filter { (_, at) -> landing == null || at >= landing }
            .map { (p, at) -> AlarmRecord("${f.id}_${p.id}", p.label, at, AlarmKind.flight, armed = p.enabled, flightID = f.id) }
    }

    /** Layover at an outstation until the next flight leaves from there. */
    fun layover(f: Flight): Pair<Int, Flight>? {
        val arrival = f.arrival ?: return null
        if (f.to in settings.codes(false) + settings.codes(true)) return null
        val next = flights.firstOrNull { it.departure > f.departure } ?: return null
        val minutes = ((next.departure - arrival) / MINUTE).toInt()
        return if (next.from == f.to && minutes >= 0) minutes to next else null
    }

    fun importText(text: String) = run {
        val imported = RosterParser.parse(text)
        var list = state.flights
        var alarms = state.alarms
        val now = System.currentTimeMillis()
        for (f in imported) {
            val day = Fmt.ymd(f.departure, zone(f.from))
            val old = list.firstOrNull { it.id == f.id } ?: list.firstOrNull { it.number == f.number && it.from == f.from && it.to == f.to && Fmt.ymd(it.departure, zone(it.from)) == day }
            val next = if (old == null) f else f.copy(id = old.id, arrival = f.arrival ?: old.arrival?.plus(f.departure - old.departure))
            list = list.filter { it.id != next.id } + next
            if (old == null) {
                if (next.departure > now) alarms = alarms + buildFlightAlarms(next, list)
            } else {
                val shift = next.departure - old.departure
                alarms = alarms.map { if (it.flightID == old.id) it.copy(time = it.time + shift) else it }
            }
        }
        commit(state.copy(flights = list, alarms = alarms))
    }

    fun deleteFlight(f: Flight) = run {
        commit(state.copy(flights = state.flights - f, alarms = state.alarms.filter { it.flightID != f.id }, briefings = state.briefings - f.id))
    }

    fun toggle(a: AlarmRecord, armed: Boolean) = run {
        commit(state.copy(alarms = state.alarms.map { if (it.id == a.id) it.copy(armed = armed, dismissed = false) else it }))
    }

    fun addPersonal(label: String, time: Long) = run {
        require(time > System.currentTimeMillis()) { "Choose a future reminder time." }
        commit(state.copy(alarms = state.alarms + AlarmRecord("p_${System.currentTimeMillis()}", label.trim().take(100), time, AlarmKind.personal)))
    }

    fun delete(a: AlarmRecord) = run { commit(state.copy(alarms = state.alarms - a)) }

    /** Saves settings and, when presets or home bases changed, rebuilds the reminders of coming flights. */
    fun update(settings: AppSettings) = run {
        val previous = state.settings
        val changed = previous.presets != settings.presets || previous.baseApt != settings.baseApt || previous.domesticBaseApt != settings.domesticBaseApt
        state = state.copy(settings = settings)
        var alarms = state.alarms
        if (changed) {
            val now = System.currentTimeMillis()
            for (f in state.flights.filter { it.departure > now }) {
                val old = alarms.filter { it.kind == AlarmKind.flight && it.flightID == f.id }.associateBy { it.id }
                val rebuilt = buildFlightAlarms(f, state.flights).map { a -> old[a.id]?.let { a.copy(armed = it.armed) } ?: a }
                alarms = alarms.filterNot { it.kind == AlarmKind.flight && it.flightID == f.id } + rebuilt
            }
        }
        commit(state.copy(alarms = alarms))
    }

    fun addTimer(label: String, minutes: Int) = run {
        require(minutes in 1..10080) { "Choose 1 minute to 7 days." }
        val now = System.currentTimeMillis()
        commit(state.copy(alarms = state.alarms + AlarmRecord("timer_$now", label.trim().ifEmpty { "Timer" }, now + minutes * MINUTE, AlarmKind.timer)))
    }

    /** Splits the block into equal rest periods rounded to five minutes (same rule as Store.restPeriods). */
    fun restPeriods(f: Flight, c: RestConfig): List<Pair<Long, Long>> {
        val arrival = f.arrival ?: throw IllegalArgumentException("This flight has no arrival time.")
        val five = 5 * MINUTE
        val start = Math.floorDiv(f.departure + c.after * MINUTE + five - 1, five) * five
        val end = Math.floorDiv(arrival - c.before * MINUTE, five) * five
        require(c.periods in 2..4) { "Choose 2 to 4 rest periods." }
        require((end - start) / MINUTE >= c.periods * 20) { "Not enough flight time for these rest periods." }
        val slot = (end - start).toDouble() / c.periods
        fun round(t: Double) = Math.round(t / five) * five
        return (0 until c.periods).map { i ->
            (if (i == 0) start else round(start + slot * i)) to (if (i == c.periods - 1) end else round(start + slot * (i + 1)))
        }
    }

    /** Replaces this flight's rest alarms; null removes the plan. */
    fun saveRest(f: Flight, config: RestConfig?) = run {
        val rest = if (config == null) emptyList() else {
            val periods = restPeriods(f, config)
            val mine = config.mine.coerceIn(0, periods.lastIndex)
            val tag = "(${mine + 1}/${periods.size})"
            listOf(periods[mine].first to "My rest starts $tag", periods[mine].second to "My rest ends $tag")
                .filter { it.first > System.currentTimeMillis() }
                .map { (t, label) -> AlarmRecord("rest_${f.id}_${t / MINUTE}", "${f.number} · $label", t, AlarmKind.rest, flightID = f.id) }
        }
        require(config == null || rest.isNotEmpty()) { "All rest changeovers have passed." }
        val plans = if (config == null) settings.restPlans - f.id else settings.restPlans + (f.id to config)
        commit(state.copy(alarms = state.alarms.filterNot { it.kind == AlarmKind.rest && it.flightID == f.id } + rest,
            settings = settings.copy(restPlans = plans)))
    }

    fun tasks(f: Flight) = state.briefings[f.id]
        ?: listOf("Roster and departure time", "Crew documents packed", "Passport & VISA", "Personal bag ready").mapIndexed { i, s -> PrepTask("task_$i", s) }

    fun setTasks(f: Flight, tasks: List<PrepTask>) = run { commit(state.copy(briefings = state.briefings + (f.id to tasks))) }

    private fun run(work: () -> Unit) {
        try { work() } catch (e: Exception) { notice = L(e.message ?: "Error") }
    }

    companion object {
        const val MINUTE = 60_000L
        const val HOUR = 3_600_000L
    }
}
