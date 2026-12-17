package com.addvalue.crewclock

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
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
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** The large widget's card, at the top of the Briefing. */
@Composable
fun HeroCard(payload: SurfacePayload, now: Long, badge: String?) {
    val context = LocalContext.current
    val spoken = "${payload.flightNumber} ${payload.departureAirport} ${payload.departureTime} → ${payload.arrivalAirport} ${payload.arrivalTime ?: ""} ${badge ?: ""}"
    Canvas(Modifier.fillMaxWidth().height(310.dp).semantics { contentDescription = spoken }) {
        drawIntoCanvas {
            val c = it.nativeCanvas
            c.save()
            c.scale(density, density)
            CardRenderer.large(context, c, size.width / density, size.height / density, payload, now, badge)
            c.restore()
        }
    }
}

private fun badge(store: AppStore, f: Flight, now: Long): String {
    val minutes = ((f.departure - now) / AppStore.MINUTE).toInt()
    val text = when {
        minutes <= 0 -> L("Departed")
        minutes >= 1440 -> LF("in %dd %dh", minutes / 1440, minutes % 1440 / 60)
        else -> LF("in %dh %dm", minutes / 60, minutes % 60)
    }
    return if (store.settings.displayUTC) "$text · UTC" else text
}

/** Duty ribbon: preparation, flight and the home-base body-clock low, with a time axis per zone. */
@Composable
private fun DutyRibbonCard(r: DutyRibbon) {
    val c = LocalCrew.current
    val measurer = rememberTextMeasurer()
    CrewCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) { SectionLabel(L("Time zones")) }
            r.woclFlightMinutes?.let {
                Text(if (it > 0) LF("WOCL %@", Fmt.short(it)) else L("No WOCL in flight"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = c.muted)
            }
        }
        Spacer(Modifier.height(8.dp))
        val rows = 1 + r.axes.size
        Canvas(Modifier.fillMaxWidth().height((rows * 18 + 4).dp).semantics {
            contentDescription = r.axes.joinToString("; ") { a -> a.label + " " + a.ticks.joinToString(" ") { it.second } }
        }) {
            val label = 40.dp.toPx()
            val width = size.width - label
            fun x(f: Float) = label + width * f
            val top = 4.dp.toPx()
            val h = 14.dp.toPx()
            val round = CornerRadius(4.dp.toPx())
            fun segment(a: Float, b: Float, color: Color) = drawRoundRect(color, Offset(x(a), top), Size(maxOf(0f, x(b) - x(a)), h), round)
            segment(0f, 1f, c.blueSoft)
            segment(r.prep, r.dep, c.ground)
            r.arr?.let { segment(r.dep, it, c.blue) }
            r.wocl.forEach { (a, b) -> drawRect(Sand.copy(alpha = 0.35f), Offset(x(a), 0f), Size(x(b) - x(a), size.height)) }
            r.steps.forEach {
                val center = Offset(x(it), top + h / 2)
                drawCircle(Color.White, 4.5.dp.toPx(), center)
                drawCircle(c.blue, 4.5.dp.toPx(), center, style = Stroke(1.5.dp.toPx()))
            }
            r.now?.let { drawLine(Color.Red, Offset(x(it), 0f), Offset(x(it), size.height), 1.5.dp.toPx()) }
            r.axes.forEachIndexed { i, axis ->
                val y = (18 * (i + 1) + 4).dp.toPx()
                drawText(measurer, axis.label, Offset(0f, y), TextStyle(fontSize = 11.sp, fontWeight = FontWeight.Bold, color = c.muted))
                axis.ticks.forEach { (at, text) ->
                    val layout = measurer.measure(text, TextStyle(fontSize = 11.sp, color = c.ink))
                    val left = (x(at) - layout.size.width / 2).coerceIn(label, size.width - layout.size.width)
                    drawText(layout, topLeft = Offset(left, y))
                }
            }
        }
        Spacer(Modifier.height(8.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            listOf(c.ground to L("Preparation"), c.blue to L("Flight"), Sand.copy(alpha = 0.6f) to LF("WOCL · %@ 02–06", r.home)).forEach { (color, text) ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(10.dp).clip(RoundedCornerShape(2.dp)).background(color))
                    Spacer(Modifier.width(4.dp))
                    Text(text, fontSize = 11.sp, color = c.muted)
                }
            }
        }
        Text(L("Home-base body-clock low, for reference only."), fontSize = 11.sp, color = c.muted, modifier = Modifier.padding(top = 4.dp))
    }
}

@Composable
private fun Checklist(store: AppStore, f: Flight) {
    val c = LocalCrew.current
    val tasks = store.briefing(f)
    var editing by remember(f.id) { mutableStateOf(false) }
    var draft by remember(f.id) { mutableStateOf("") }
    CrewCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) { SectionLabel(LF("Personal preparation · %lld / %lld checked", tasks.count { it.checkedAt != null }, tasks.size)) }
            TextButton(onClick = { editing = !editing }) { Text(L(if (editing) "Done" else "Edit")) }
        }
        fun save(list: List<PrepTask>) = store.setTasks(f, list)
        tasks.forEachIndexed { i, task ->
            if (editing) Row(verticalAlignment = Alignment.CenterVertically) {
                OutlinedTextField(task.label.let { L(it) }, { v -> save(tasks.map { if (it.id == task.id) it.copy(label = v.take(100)) else it }) },
                    Modifier.weight(1f), singleLine = true)
                IconButton(onClick = { save(tasks.toMutableList().also { it.add(i - 1, it.removeAt(i)) }) }, enabled = i > 0) { Icon(Icons.Filled.KeyboardArrowUp, L("Move up")) }
                IconButton(onClick = { save(tasks.toMutableList().also { it.add(i + 1, it.removeAt(i)) }) }, enabled = i < tasks.size - 1) { Icon(Icons.Filled.KeyboardArrowDown, L("Move down")) }
                IconButton(onClick = { save(tasks.filter { it.id != task.id }) }) { Icon(Icons.Filled.Delete, L("Delete")) }
            } else Tappable(onClick = { save(tasks.map { if (it.id == task.id) it.copy(checkedAt = if (it.checkedAt == null) System.currentTimeMillis() else null) else it }) }) {
                Icon(if (task.checkedAt != null) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked, null,
                    tint = if (task.checkedAt != null) c.mint else c.muted)
                Spacer(Modifier.width(10.dp))
                Column {
                    Text(L(task.label), color = c.ink)
                    task.checkedAt?.let { Text(LF("Checked %@ %@", Fmt.stamp(it, store.zone(f.from)), f.from), fontSize = 11.sp, color = c.muted) }
                }
            }
        }
        if (tasks.size < 12) Row(verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(draft, { draft = it.take(100) }, Modifier.weight(1f), placeholder = { Text(L("New preparation item")) }, singleLine = true)
            TextButton(onClick = {
                if (draft.isNotBlank()) { store.setTasks(f, tasks + PrepTask("task_${store.newID()}", draft.trim())); draft = "" }
            }) { Text(L("Add")) }
        }
    }
    Footer(L("Personal organization only. Use your airline’s official operational procedures and roster."))
}

@Composable
fun BriefingScreen(store: AppStore, importer: Importer, modifier: Modifier) {
    val c = LocalCrew.current
    val now = rememberNow()
    var editing by remember { mutableStateOf<Pair<Flight, AlarmRecord?>?>(null) }
    var delaying by remember { mutableStateOf<Flight?>(null) }
    var picking by remember { mutableStateOf(false) }
    val flight = store.briefingFlight
    // The last ten finished flights plus everything still shown.
    val choices = store.flights.filter { !store.isShown(it) }.takeLast(10) + store.flights.filter { store.isShown(it) }
    Screen(L("Briefing"), modifier, store, actions = { AddRosterMenu(importer) }) {
        items(store.expiringDocuments, key = { it.id }) { d ->
            Row(Modifier.padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Warning, null, tint = Orange)
                Spacer(Modifier.width(8.dp))
                val date = Fmt.ymd(d.expiry, store.deviceZone)
                Text(if (d.daysLeft < 0) LF("%@ expired on %@", d.name, date) else LF("%@ expires in %lld days · %@", d.name, d.daysLeft, date),
                    fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = Orange)
            }
        }
        if (flight == null) {
            item {
                CrewCard {
                    Text(L("No upcoming flights"), fontSize = 20.sp, fontWeight = FontWeight.Bold, color = c.ink)
                    Text(L("Add your roster to see the briefing, preparation reminders and in-flight rest."), color = c.muted)
                    Spacer(Modifier.height(10.dp))
                    AddRosterMenu(importer, button = true)
                }
            }
            return@Screen
        }
        val index = choices.indexOfFirst { it.id == flight.id }
        item {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = { store.selectedFlightID = choices[index - 1].id }, enabled = index > 0) { Icon(Icons.Filled.ChevronLeft, L("Previous flight")) }
                Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                    TextButton(onClick = { picking = true }) {
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            Text(store.flightLabel(flight), fontSize = 14.sp, fontWeight = FontWeight.Bold, color = c.ink, maxLines = 1)
                            Text(L("Tap to choose a flight"), fontSize = 11.sp, color = c.muted)
                        }
                    }
                    DropdownMenu(picking, { picking = false }, Modifier.heightIn(max = 360.dp)) {
                        choices.forEach { f ->
                            DropdownMenuItem(text = { Text(store.flightLabel(f)) }, onClick = { store.selectedFlightID = f.id; picking = false },
                                leadingIcon = { if (f.id == flight.id) Icon(Icons.Filled.Check, null) })
                        }
                    }
                }
                IconButton(onClick = { store.selectedFlightID = choices[index + 1].id }, enabled = index in 0 until choices.size - 1) { Icon(Icons.Filled.ChevronRight, L("Next flight")) }
            }
        }
        val alarms = store.flightAlarms(flight)
        val next = alarms.firstOrNull { it.active && it.time > now }
        item {
            store.iflightRevision
            HeroCard(store.cardPayload(flight), now, badge(store, flight, now))
            if (next == null) Text(L("No upcoming alarm for this flight"), fontSize = 13.sp, color = c.muted, modifier = Modifier.padding(8.dp))
            else {
                val status = store.status(next)
                if (status != "Scheduled") Text(LF("Next alarm %@ (%@) · %@", Fmt.time(next.time, store.shown(flight.from)), store.suffix, L(status)),
                    fontSize = 13.sp, color = Orange, modifier = Modifier.padding(8.dp))
            }
        }
        store.stayContext(flight)?.let { (arriving, minutes, next) ->
            item {
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(c.mint.copy(alpha = 0.12f)).padding(horizontal = 16.dp, vertical = 8.dp)) {
                    Icon(Icons.Filled.Hotel, null, tint = c.mint, modifier = Modifier.padding(top = 4.dp).size(20.dp))
                    Spacer(Modifier.width(12.dp))
                    Column {
                        Text(LF("Layover %@ · %@ until %@", arriving.to, Fmt.gap(minutes), next.number), fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = c.mint,
                            modifier = Modifier.padding(vertical = 4.dp))
                        store.hotel(arriving)?.let { HotelLine(it, arriving.to) }
                    }
                }
            }
        }
        item { DutyRibbonCard(store.dutyRibbon(flight)) }
        item {
            val zone = store.zone(flight.to)
            if (zone != null) Footer(LF("%@ local time now %@ · %@", flight.to, Fmt.time(now, zone), Fmt.displayDate(now, zone)))
        }
        item { FlightCrewCard(store, flight) }
        item {
            CrewCard {
                SectionLabel(L("Preparation reminders"))
                Spacer(Modifier.height(6.dp))
                val zone = store.shown(flight.from)
                val showUp = if (store.settings.reportMinutes > 0) flight.departure - store.settings.reportMinutes * AppStore.MINUTE else null
                val rows: List<Pair<Long, AlarmRecord?>> = (alarms.map { it.time to it as AlarmRecord? } + listOfNotNull(showUp?.let { it to null })).sortedBy { it.first }
                if (alarms.isEmpty()) Text(L("No preparation reminders. Configure them in Settings."), color = c.muted, fontSize = 14.sp)
                rows.forEach { (time, alarm) ->
                    val offset = Fmt.offset(((flight.departure - time) / AppStore.MINUTE).toInt())
                    if (alarm == null) Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text("◆", color = c.muted, modifier = Modifier.width(20.dp))
                        Text("${Fmt.time(time, zone)} (${store.suffix})", fontWeight = FontWeight.Bold, color = c.ink)
                        Spacer(Modifier.width(10.dp))
                        Text(L("Show-Up"), Modifier.weight(1f), color = c.ink)
                        Text(offset, fontSize = 13.sp, color = c.muted)
                    } else key(alarm.id) {
                        val isNext = alarm.id == next?.id
                        val status = store.status(alarm)
                        SwipeRow(onDelete = { store.deleteAlarm(alarm.id) },
                            leading = L(if (alarm.armed) "Pause" else "Resume") to { store.toggleAlarm(alarm.id, !alarm.armed) }) {
                            Tappable(onClick = { editing = flight to alarm },
                                modifier = Modifier.background(if (isNext) c.blueSoft else c.card).alpha(if (alarm.armed) 1f else 0.4f)) {
                                Text(if (isNext) "●" else "○", color = if (isNext) c.blue else c.muted, modifier = Modifier.width(20.dp))
                                Text("${Fmt.time(time, zone)} (${store.suffix})", fontWeight = FontWeight.Bold, color = c.blue)
                                Spacer(Modifier.width(10.dp))
                                Text(L(alarm.label), Modifier.weight(1f), color = c.ink)
                                if (status !in listOf("Scheduled", "Done", "Paused")) Icon(Icons.Filled.Info, L(status), tint = Orange, modifier = Modifier.size(16.dp))
                                Text(offset, fontSize = 13.sp, color = c.muted, textAlign = TextAlign.End)
                            }
                        }
                    }
                }
                TextButton(onClick = { editing = flight to null }) { Icon(Icons.Filled.Add, null); Spacer(Modifier.width(6.dp)); Text(L("Add reminder")) }
                if (store.isShown(flight)) TextButton(onClick = { delaying = flight }) {
                    Icon(Icons.Filled.Update, null); Spacer(Modifier.width(6.dp)); Text(L("Departure delayed…"))
                }
            }
        }
        item { Checklist(store, flight) }
    }
    editing?.let { (f, alarm) -> ReminderSheet(store, f, alarm) { editing = null } }
    delaying?.let { DelaySheet(store, it) { delaying = null } }
}
