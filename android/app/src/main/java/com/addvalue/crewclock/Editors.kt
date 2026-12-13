package com.addvalue.crewclock

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import java.time.LocalDateTime

@Composable
private fun Field(label: String, value: String, caps: Boolean = false, onChange: (String) -> Unit) =
    OutlinedTextField(value, onChange, Modifier.fillMaxWidth(), label = { Text(label) }, singleLine = true,
        keyboardOptions = KeyboardOptions(capitalization = if (caps) KeyboardCapitalization.Characters else KeyboardCapitalization.Sentences, autoCorrectEnabled = !caps))

@Composable
fun FlightEditorSheet(store: AppStore, existing: Flight?, onDismiss: () -> Unit) {
    var number by remember { mutableStateOf(existing?.number ?: "") }
    var from by remember { mutableStateOf(existing?.from ?: store.home) }
    var to by remember { mutableStateOf(existing?.to ?: "") }
    var fromZone by remember { mutableStateOf("") }
    var toZone by remember { mutableStateOf("") }
    var departure by remember {
        mutableStateOf(existing?.let { local(it.departure, store.zone(it.from)) } ?: LocalDateTime.of(today().plusDays(1), java.time.LocalTime.of(10, 0)))
    }
    var hasArrival by remember { mutableStateOf(existing?.arrival != null) }
    var arrival by remember { mutableStateOf(existing?.arrival?.let { local(it, store.zone(existing.to)) } ?: departure.plusHours(10)) }
    val origin = from.trim().uppercase()
    val destination = to.trim().uppercase()
    EditorSheet(L(if (existing == null) "Add flight" else "Edit flight"), onDismiss, onSave = {
        val flight = number.replace(" ", "").uppercase()
        if (!Regex("^[A-Z0-9]{2,10}$").matches(flight) || !Regex("^[A-Z]{3}$").matches(origin) || !Regex("^[A-Z]{3}$").matches(destination))
            throw AppError("Use a flight number and three-letter IATA airport codes.")
        val departureZone = store.zone(origin) ?: fromZone.trim().takeIf { runCatching { java.time.ZoneId.of(it) }.isSuccess }
            ?: throw AppError("Enter a valid departure time zone, for example Asia/Seoul.")
        val arrivalZone = store.zone(destination) ?: toZone.trim().takeIf { runCatching { java.time.ZoneId.of(it) }.isSuccess }
            ?: if (hasArrival) throw AppError("Enter a valid arrival time zone, for example Europe/Prague.") else null
        val dep = departure.millis(departureZone)
        val arr = if (hasArrival) arrival.millis(arrivalZone) else null
        if (arr != null && arr <= dep) throw AppError("Arrival must be after departure.")
        val record = Flight(existing?.id ?: "$flight|$origin|${dep / 1000}", flight, origin, destination, dep, arr, departureZone, arrivalZone)
        if (existing == null) store.importFlights(listOf(record)) else {
            // Editing keeps the id, so its alarms and checklist stay with it.
            val shift = dep - existing.departure
            if (shift != 0L) store.shiftFlight(existing, (shift / AppStore.MINUTE).toInt())
            store.importFlights(listOf(record))
        }
    }) {
        Field(L("Flight number"), number, caps = true) { number = it }
        Field(L("Departure airport (IATA)"), from, caps = true) { from = it.take(3) }
        if (origin.length == 3 && store.zone(origin) == null) Field(L("Departure time zone (e.g. Asia/Seoul)"), fromZone) { fromZone = it }
        Field(L("Arrival airport (IATA)"), to, caps = true) { to = it.take(3) }
        if (destination.length == 3 && store.zone(destination) == null) Field(L("Arrival time zone (e.g. Europe/Prague)"), toZone) { toZone = it }
        DateTimeField(L("Departure"), departure) { departure = it }
        Footer(L("Departure airport local time."))
        SwitchRow(L("Arrival time"), hasArrival) { hasArrival = it }
        if (hasArrival) DateTimeField(L("Arrival"), arrival) { arrival = it }
        Footer(L("Arrival is optional and uses the arrival airport local time. It is needed for the in-flight rest planner."))
    }
}

@Composable
fun ReminderSheet(store: AppStore, flight: Flight, existing: AlarmRecord?, onDismiss: () -> Unit) {
    var label by remember { mutableStateOf(existing?.let { L(it.label) } ?: "") }
    var minutes by remember { mutableIntStateOf(existing?.let { ((flight.departure - it.time) / AppStore.MINUTE).toInt().coerceIn(0, 167 * 60 + 59) } ?: 60) }
    val at = flight.departure - minutes * AppStore.MINUTE
    EditorSheet(L(if (existing == null) "Add reminder" else "Edit reminder"), onDismiss, onSave = {
        // A built-in name left untouched keeps its key, so it still follows the language.
        val name = if (existing != null && label == L(existing.label)) existing.label else label
        store.saveFlightReminder(flight, existing, name, minutes)
    }) {
        Field(L("Reminder label"), label) { label = it.take(100) }
        DurationPicker(L("Before departure"), minutes, 167) { minutes = it }
        Footer(LF("Rings %@ %@ (L)", Fmt.stamp(at, store.zone(flight.from)), flight.from))
    }
}

@Composable
fun DelaySheet(store: AppStore, flight: Flight, onDismiss: () -> Unit) {
    var delay by remember { mutableIntStateOf(0) }
    EditorSheet(L("Departure delay"), onDismiss, "Apply", { store.shiftFlight(flight, delay) }) {
        Stepper(L("Departure delay"), (if (delay > 0) "+" else if (delay < 0) "−" else "") + Fmt.short(delay), delay > -120, delay < 720) { delay += it * 5 }
        Footer(LF("New departure %@ %@ (L). The arrival time and every alarm of this flight, including rest alarms, move by the same amount.",
            Fmt.stamp(flight.departure + delay * AppStore.MINUTE, store.zone(flight.from)), flight.from))
    }
}

@Composable
fun PersonalAlarmSheet(store: AppStore, existing: AlarmRecord?, onDismiss: () -> Unit) {
    val zone = store.deviceZone
    var time by remember { mutableStateOf(local(existing?.time ?: (System.currentTimeMillis() + AppStore.HOUR), zone).withSecond(0).withNano(0)) }
    var label by remember { mutableStateOf(existing?.label ?: "") }
    EditorSheet(L(if (existing == null) "Add alarm" else "Edit alarm"), onDismiss, onSave = { store.savePersonal(existing, label, time.millis(zone)) }) {
        DateTimeField(L("Time"), time, showDate = false) { time = it }
        DateTimeField(L("Date"), time, showTime = false) { time = it }
        Footer(LF("Device local time · %@", zone))
        Field(L("Label (optional)"), label) { label = it.take(100) }
    }
}

@Composable
fun TimerSheet(store: AppStore, onDismiss: () -> Unit) {
    var minutes by remember { mutableIntStateOf(60) }
    var label by remember { mutableStateOf("") }
    EditorSheet(L("New timer"), onDismiss, "Start", { store.addTimer(label, minutes) }) {
        DurationPicker(L("Rings after"), minutes, 23) { minutes = it }
        Field(L("Label (optional)"), label) { label = it.take(100) }
    }
}

@Composable
fun IntervalSheet(store: AppStore, existing: IntervalReminder?, onDismiss: () -> Unit) {
    var label by remember { mutableStateOf(existing?.label?.takeUnless { it == "Repeating reminder" } ?: "") }
    var minutes by remember { mutableIntStateOf(existing?.minutes ?: 60) }
    var work by remember { mutableIntStateOf(existing?.workMinutes ?: 0) }
    var count by remember { mutableIntStateOf(existing?.repeatCount ?: 0) }
    EditorSheet(L("Repeating reminder"), onDismiss, onSave = {
        val record = IntervalReminder(existing?.id ?: "interval_${store.newID()}", label.trim().ifEmpty { "Repeating reminder" }, minutes, true,
            System.currentTimeMillis(), work, count)
        store.saveIntervals(store.intervals.filter { it.id != record.id } + record)
    }) {
        Field(L("Label (optional)"), label) { label = it.take(100) }
        DurationPicker(L("Repeat every"), minutes, 167) { minutes = it }
        Footer(L("After Stop, the next reminder is scheduled for the selected interval."))
        DurationPicker(L("Work time after Stop"), work, 23) { work = it }
        Footer(L("Time spent on the activity (e.g. reading). The interval starts counting after this time. 0 = start immediately."))
        Stepper(if (count == 0) L("Repeat: unlimited") else LF("Repeat %d time(s)", count), "$count", count > 0, count < 99) { count += it }
        Footer(L("The reminder turns itself off after it has been stopped this many times. 0 = repeat until you turn it off."))
    }
}

@Composable
fun PresetSheet(store: AppStore, group: PresetGroup, preset: Preset, onDismiss: () -> Unit) {
    var label by remember { mutableStateOf(L(preset.label)) }
    var minutes by remember { mutableIntStateOf(preset.minutes) }
    EditorSheet(L(group.title), onDismiss, onSave = {
        val name = if (label == L(preset.label)) preset.label else label.trim()
        if (name.isEmpty()) throw AppError("Enter a reminder label and a valid hours/minutes offset.")
        store.updateSettings { s ->
            val list = s.presets[group.name] ?: group.defaults
            s.copy(presets = s.presets + (group.name to (list.filter { it.id != preset.id } + preset.copy(label = name, minutes = minutes))))
        }
    }) {
        Field(L("Reminder label"), label) { label = it.take(100) }
        DurationPicker(L("Before departure"), minutes, 47) { minutes = it }
    }
}

@Composable
fun DocumentSheet(store: AppStore, existing: DocumentItem, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(existing.name) }
    var expiry by remember { mutableStateOf(local(existing.expiry, store.deviceZone)) }
    EditorSheet(L("Document"), onDismiss, onSave = {
        if (name.isBlank()) throw AppError("Enter a document name.")
        store.saveDocument(existing.copy(name = name.trim(), expiry = expiry.millis(store.deviceZone)))
    }) {
        Field(L("Name"), name) { name = it.take(60) }
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            listOf("Passport", "Visa", "Medical certificate", "Licence", "Crew ID").take(3).forEach { SuggestionChip(onClick = { name = it }, label = { Text(it) }) }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf("Licence", "Crew ID").forEach { SuggestionChip(onClick = { name = it }, label = { Text(it) }) }
        }
        DateTimeField(L("Expiry date"), expiry, showTime = false) { expiry = it }
        Footer(L("Briefing shows a warning from 90 days before expiry. This is an in-app reminder, not an alarm."))
    }
}
