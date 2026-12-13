package com.addvalue.crewclock

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** Opens the system screen where alarms and notifications are allowed. */
fun openAlarmSettings(context: android.content.Context) {
    val notifications = androidx.core.app.NotificationManagerCompat.from(context).areNotificationsEnabled()
    val intent = if (notifications && Build.VERSION.SDK_INT >= 31)
        Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:${context.packageName}"))
    else Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
    runCatching { context.startActivity(intent) }
}

/** Splits a flight into equal (or entered) rest periods and books the changeover alarms. */
@Composable
private fun RestPlanner(store: AppStore) {
    val c = LocalCrew.current
    val flights = store.restFlights
    var flightID by remember { mutableStateOf<String?>(null) }
    var draft by remember { mutableStateOf<RestConfig?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var picking by remember { mutableStateOf(false) }
    var advanced by remember { mutableStateOf(false) }
    var addingArrival by remember { mutableStateOf<Flight?>(null) }
    val f = flights.firstOrNull { it.id == flightID } ?: flights.firstOrNull()

    CrewCard {
        if (f == null) {
            SectionLabel(L("In-flight rest"), c.mint)
            Text(L("Add a flight with an arrival time to split its rest periods."), fontSize = 14.sp, color = c.muted)
            store.flights.firstOrNull { it.arrival == null && it.departure > System.currentTimeMillis() }?.let { missing ->
                TextButton(onClick = { addingArrival = missing }) { Text(LF("Add arrival time to %@ %@ → %@", missing.number, missing.from, missing.to)) }
            }
        } else {
            val cfg = (if (flightID == f.id) draft else null) ?: store.settings.restPlans[f.id] ?: RestConfig()
            fun set(change: (RestConfig) -> RestConfig) {
                val next = change(cfg)
                val n = next.manual?.size?.takeIf { it > 0 } ?: next.periods
                flightID = f.id
                draft = next.copy(mine = next.mine.coerceIn(0, maxOf(n, 1) - 1))
                error = null
            }
            val saved = store.restAlarms(f)
            val result = runCatching { store.restPlan(f, cfg) }
            val plan = result.getOrNull()
            val problem = error ?: result.exceptionOrNull()?.message?.let { L(it) }
            val dep = f.departure + cfg.delay * AppStore.MINUTE
            val arr = (f.arrival ?: f.departure) + cfg.delay * AppStore.MINUTE

            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) { SectionLabel(L("In-flight rest"), c.mint) }
                if (saved.isNotEmpty()) Text(LF("%d alarm(s) set", saved.size), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = c.muted)
            }
            Box {
                Row(Modifier.fillMaxWidth().clickable(enabled = flights.size > 1) { picking = true }.heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("${f.number}  ${f.from} → ${f.to}", Modifier.weight(1f), fontSize = 20.sp, fontWeight = FontWeight.Bold, color = c.ink)
                    if (flights.size > 1) Icon(Icons.Filled.UnfoldMore, null, tint = c.muted)
                }
                DropdownMenu(picking, { picking = false }) {
                    flights.take(12).forEach { option ->
                        DropdownMenuItem(text = { Text(store.flightLabel(option)) }, onClick = { flightID = option.id; draft = null; error = null; picking = false })
                    }
                }
            }
            Text(LF("Block %@–%@ Z · %@", Fmt.time(dep, "UTC"), Fmt.time(arr, "UTC"), Fmt.span(((arr - dep) / AppStore.MINUTE).toInt())), fontSize = 14.sp, color = c.muted)
            Spacer(Modifier.height(8.dp))
            if (plan != null) {
                // Lead, periods (mine highlighted), tail.
                val total = maxOf(1f, (arr - dep).toFloat())
                Row(Modifier.fillMaxWidth().height(14.dp).clip(RoundedCornerShape(6.dp)), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    Box(Modifier.weight(maxOf(0.01f, (plan.periods.first().first - dep) / total)).fillMaxHeight().background(c.blueSoft))
                    plan.periods.forEachIndexed { i, p ->
                        Box(Modifier.weight(maxOf(0.01f, (p.second - p.first) / total)).fillMaxHeight().background(if (i == cfg.mine) c.mint else c.mint.copy(alpha = 0.3f)))
                    }
                    Box(Modifier.weight(maxOf(0.01f, (arr - plan.periods.last().second) / total)).fillMaxHeight().background(c.blueSoft))
                }
                Spacer(Modifier.height(8.dp))
                val zone = store.zone(f.from)
                plan.periods.forEachIndexed { i, p ->
                    val mine = i == cfg.mine
                    Row(Modifier.fillMaxWidth().padding(vertical = 3.dp).clip(RoundedCornerShape(14.dp))
                        .background(Brush.linearGradient(if (mine) listOf(c.mint.copy(alpha = 0.34f), c.mintSoft, c.card) else listOf(c.blue.copy(alpha = 0.34f), c.blueSoft, c.card)))
                        .padding(horizontal = 10.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(if (mine) L("MINE") else LF("Rest %d", i + 1), Modifier.width(52.dp), fontSize = 12.sp, fontWeight = FontWeight.Bold, color = if (mine) c.mint else c.muted)
                        Column(Modifier.weight(1f)) {
                            Text("${Fmt.time(p.first, "UTC")}–${Fmt.time(p.second, "UTC")} Z", fontWeight = FontWeight.SemiBold, color = c.ink)
                            Text(LF("%@–%@ %@ time", Fmt.time(p.first, zone), Fmt.time(p.second, zone), f.from), fontSize = 12.sp, color = c.muted)
                        }
                        Text(Fmt.span(((p.second - p.first) / AppStore.MINUTE).toInt()), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.ink)
                    }
                }
            }
            val manual = cfg.manual
            Text(L("Rest input"), color = c.ink, modifier = Modifier.padding(top = 6.dp))
            Segmented(listOf(L("Even split"), L("Enter times")), if (manual == null) 0 else 1) { i ->
                if ((i == 1) != (manual != null)) set { it.copy(manual = if (i == 1) plan?.periods?.map { p -> ManualRest(p.first, p.second) } ?: emptyList() else null) }
            }
            if (manual != null) {
                Footer(L("Times are in Z (UTC). Enter each group's rest as given at the briefing."))
                manual.forEachIndexed { i, rest ->
                    fun replace(next: ManualRest) = set { it.copy(manual = manual.toMutableList().also { list -> list[i] = next }) }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(LF("Group %@", "${'A' + minOf(i, 25)}"), Modifier.weight(1f), fontWeight = FontWeight.Bold, color = c.ink)
                        IconButton(onClick = { set { it.copy(manual = manual.filterIndexed { j, _ -> j != i }) } }) { Icon(Icons.Filled.RemoveCircleOutline, L("Remove group")) }
                    }
                    DateTimeField(L("Start"), local(rest.start, "UTC")) { replace(rest.copy(start = it.millis("UTC"))) }
                    DateTimeField("–", local(rest.end, "UTC")) { replace(rest.copy(end = it.millis("UTC"))) }
                }
                if (manual.size < 6) TextButton(onClick = {
                    val start = manual.lastOrNull()?.end ?: (dep + 30 * AppStore.MINUTE)
                    set { it.copy(manual = manual + ManualRest(start, minOf(start + AppStore.HOUR, arr))) }
                }) { Icon(Icons.Filled.AddCircleOutline, null); Spacer(Modifier.width(6.dp)); Text(L("Add group")) }
            } else {
                Text(L("Rest periods"), color = c.ink)
                Segmented(listOf("2", "3", "4"), cfg.periods - 2) { i -> set { it.copy(periods = i + 2) } }
            }
            val count = manual?.size?.takeIf { it > 0 } ?: cfg.periods
            Text(L("My rest"), color = c.ink)
            Segmented((1..maxOf(count, 1)).map { "$it" }, cfg.mine) { i -> set { it.copy(mine = i) } }
            Row(Modifier.fillMaxWidth().padding(top = 8.dp).clip(RoundedCornerShape(12.dp)).background(c.blueSoft.copy(alpha = 0.6f))
                .clickable { advanced = !advanced }.heightIn(min = 48.dp).padding(horizontal = 12.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Tune, null, tint = c.blue)
                Spacer(Modifier.width(10.dp))
                Column(Modifier.weight(1f)) {
                    Text(L("Advanced options"), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.blue)
                    Text(LF("Start +%dm · End −%dm · Service %dm", cfg.after, cfg.before, cfg.service), fontSize = 12.sp, color = c.muted)
                }
                Icon(if (advanced) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null, tint = c.blue)
            }
            if (advanced) {
                @Composable
                fun step(label: String, value: Int, range: IntRange, signed: Boolean = false, change: (Int) -> RestConfig) =
                    Stepper(L(label), (if (signed && value > 0) "+" else if (value < 0) "−" else "") + Fmt.short(value),
                        value - 5 >= range.first, value + 5 <= range.last) { d -> set { change(value + d * 5) } }
                step("Start after departure", cfg.after, 0..180) { cfg.copy(after = it) }
                step("End before arrival", cfg.before, 0..180) { cfg.copy(before = it) }
                step("Service gap", cfg.service, 0..60) { cfg.copy(service = it) }
                Text(L("Crew rest group"), color = c.ink)
                val groups = listOf("", "A", "B", "C")
                Segmented(listOf(L("None"), "A", "B", "C"), groups.indexOf(cfg.group)) { i -> set { it.copy(group = groups[i]) } }
                step("Departure delay", cfg.delay, -60..600, true) { cfg.copy(delay = it) }
            }
            SwitchRow(L("Alarm at every changeover"), cfg.all) { v -> set { it.copy(all = v) } }
            problem?.let { Text(it, fontSize = 13.sp, color = MaterialTheme.colorScheme.error) }
            val planned = plan?.alarms?.size ?: 0
            Row(verticalAlignment = Alignment.CenterVertically) {
                Button(onClick = {
                    try { store.saveRestPlan(f, cfg); error = null } catch (e: Exception) { error = L(e.message ?: "Error") }
                }, enabled = planned > 0, modifier = Modifier.weight(1f).heightIn(min = 52.dp)) {
                    Text(if (saved.isEmpty()) LF("Set %d rest alarm(s)", planned) else L("Update rest alarms"), fontWeight = FontWeight.SemiBold)
                }
                if (saved.isNotEmpty()) TextButton(onClick = { store.saveRestPlan(f, null); draft = null }) { Text(L("Clear")) }
            }
            Footer(L("Uses roster block times. Adjust the delay after the actual departure. Personal reminder only."))
        }
    }
    addingArrival?.let { FlightEditorSheet(store, it) { addingArrival = null } }
}

@Composable
fun AlarmsScreen(store: AppStore, modifier: Modifier) {
    val c = LocalCrew.current
    val context = LocalContext.current
    var personalSheet by remember { mutableStateOf<Pair<Boolean, AlarmRecord?>?>(null) }
    var timer by remember { mutableStateOf(false) }
    var interval by remember { mutableStateOf<Pair<Boolean, IntervalReminder?>?>(null) }
    val personal = store.alarms.filter { it.kind == AlarmKind.personal }.sortedBy { it.time }
    val timers = store.alarms.filter { it.kind == AlarmKind.timer || it.kind == AlarmKind.rest }.sortedBy { it.time }
    val now = rememberNow()
    val zone = store.deviceZone

    Screen(L("Alarms"), modifier, store) {
        if (!Alarms.authorized(context)) item {
            CrewCard {
                Row { Icon(Icons.Filled.Warning, null, tint = Orange); Spacer(Modifier.width(8.dp)); Text(L("System alarms are disabled"), fontWeight = FontWeight.Bold, color = Orange) }
                Text(L("Allow notifications so reminders can ring."), fontSize = 13.sp, color = c.muted)
                TextButton(onClick = { openAlarmSettings(context) }) { Text(L("Open Settings")) }
            }
        }
        item { RestPlanner(store) }

        item { SectionHeader(L("Personal alarms"), L("New personal alarm")) { personalSheet = true to null } }
        if (personal.isEmpty()) item { Footer(L("No personal alarms. Tap + to set a time.")) }
        items(personal, key = { it.id }) { a ->
            val z = a.zone ?: zone
            val status = store.status(a)
            SwipeRow(onDelete = { store.deleteAlarm(a.id) }) {
                CrewCard(Modifier.alpha(if (!a.dismissed && a.time < now) 0.5f else 1f)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f).clickable { personalSheet = true to a }) {
                            Text(Fmt.time(a.time, z) + " (L)", fontSize = 28.sp, fontWeight = FontWeight.SemiBold, color = if (a.active) c.blue else c.muted)
                            Text(Fmt.displayDate(a.time, z) + if (a.label.isEmpty()) "" else " · ${L(a.label)}", fontSize = 13.sp, color = c.muted, maxLines = 1)
                            if (status !in listOf("Scheduled", "Paused", "Done")) Text(L(status), fontSize = 12.sp, color = Orange)
                        }
                        Switch(a.armed, { store.run { store.toggleAlarm(a.id, it) } }, Modifier.semantics { contentDescription = L("Armed") })
                    }
                }
            }
        }

        item { SectionHeader(L("Timers"), L("New timer")) { timer = true } }
        if (timers.isEmpty()) item { Footer(L("No timers.")) }
        items(timers, key = { it.id }) { a ->
            SwipeRow(onDelete = { store.deleteAlarm(a.id) }) {
                CrewCard {
                    Text(Fmt.time(a.time, zone) + " (L)", fontSize = 22.sp, fontWeight = FontWeight.SemiBold, color = c.blue)
                    Text(Fmt.displayDate(a.time, zone) + " · ${L(a.label)}", fontSize = 13.sp, color = c.muted, maxLines = 1)
                    if (a.kind == AlarmKind.timer) CountdownBar(a.time, a.durationMinutes ?: 60, a.active)
                }
            }
        }

        item { SectionHeader(L("Repeating reminders"), L("New repeating reminder")) { interval = true to null } }
        if (store.intervals.isEmpty()) item { Footer(L("No repeating reminders.")) }
        items(store.intervals, key = { it.id }) { r ->
            SwipeRow(onDelete = { store.saveIntervals(store.intervals.filter { it.id != r.id }) }) {
                CrewCard {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f).clickable { interval = true to r }) {
                            Text(if (r.label in listOf("Repeating reminder", "Repeating reminders", "")) LF("Every %dh %dm", r.minutes / 60, r.minutes % 60) else r.label,
                                fontWeight = FontWeight.SemiBold, color = c.blue, maxLines = 1)
                            CountdownBar(if (r.enabled) r.next() else null, r.minutes, r.enabled)
                        }
                        Spacer(Modifier.width(8.dp))
                        Switch(r.enabled, { on -> store.run { store.saveIntervals(store.intervals.map { if (it.id == r.id) it.copy(enabled = on) else it }) } },
                            Modifier.semantics { contentDescription = L("Enabled") })
                    }
                }
            }
        }
        item { Footer(L("After Stop, the next reminder is scheduled for the selected interval.")) }
    }
    personalSheet?.let { PersonalAlarmSheet(store, it.second) { personalSheet = null } }
    if (timer) TimerSheet(store) { timer = false }
    interval?.let { IntervalSheet(store, it.second) { interval = null } }
}
