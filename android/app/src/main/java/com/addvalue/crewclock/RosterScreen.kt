package com.addvalue.crewclock

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle

private data class Cell(val top: String, val bottom: String? = null)

/** Month grid: flights and duty days at a glance; tapping a day shows it below. */
@Composable
private fun MonthCard(store: AppStore, month: YearMonth, onMonth: (YearMonth) -> Unit) {
    val c = LocalCrew.current
    val flights = store.flights.groupBy { Fmt.ymd(it.departure, store.zone(it.from)) }
    val arrivals = store.flights.filter { Fmt.ymd(Airports.estimatedEnd(it), store.zone(it.to)) != Fmt.ymd(it.departure, store.zone(it.from)) }
        .groupBy { Fmt.ymd(Airports.estimatedEnd(it), store.zone(it.to)) }
    val duties = store.state.duties.groupBy { it.date }
    val layovers = HashMap<String, String>()
    val bases = store.settings.codes(false) + store.settings.codes(true)
    store.flights.zipWithNext().forEach { (a, b) ->
        val arr = a.arrival ?: return@forEach
        if (a.to != b.from || a.to in bases) return@forEach
        var day = Fmt.date(Fmt.ymd(arr, store.zone(a.to))) ?: return@forEach
        val last = Fmt.ymd(b.departure, store.zone(b.from))
        for (i in 0..40) {
            day = day.plusDays(1)
            if (day.toString() >= last) break
            if (duties[day.toString()] == null) layovers[day.toString()] = a.to
        }
    }
    fun time(f: Flight) = Fmt.time(f.departure, store.shown(f.from))
    fun span(f: Flight): String {
        val arrival = f.arrival ?: return time(f)
        return if (Fmt.ymd(arrival, store.zone(f.to)) == Fmt.ymd(f.departure, store.zone(f.from))) "${time(f)}\n${Fmt.time(arrival, store.shown(f.to))}" else time(f)
    }
    fun mark(out: List<Flight>, inbound: List<Flight>, days: List<Duty>, layover: String?): Cell {
        if (out.size == 2 && inbound.isEmpty() && out[0].from == out[1].to && out[0].to == out[1].from) return Cell("${out[0].from}·${out[0].to}", span(out[0]))
        val events = (out.map { Triple(it.departure, it.from, time(it)) } + inbound.map { f ->
            val end = Airports.estimatedEnd(f)
            Triple(end, f.to, (if (f.arrival == null) "~" else "") + Fmt.time(end, store.shown(f.to)))
        }).sortedBy { it.first }
        events.firstOrNull()?.let { first ->
            val text = if (out.firstOrNull()?.departure == first.first) span(out[0]) else first.third
            return Cell(first.second, text + if (events.size > 1) "+${events.size - 1}" else "")
        }
        days.firstOrNull()?.let { return Cell(it.code + if (days.size > 1) "+" else "") }
        return Cell(layover ?: " ")
    }
    val today = today().toString()
    val first = month.atDay(1)
    val sunday = java.time.DayOfWeek.SUNDAY
    val lead = first.dayOfWeek.value % 7
    val cells: List<LocalDate?> = List(lead) { null } + (1..month.lengthOfMonth()).map { month.atDay(it) }
    CrewCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = { onMonth(month.minusMonths(1)) }) { Icon(Icons.Filled.ChevronLeft, L("Previous month")) }
            Text(first.format(DateTimeFormatter.ofPattern(if (Lang.isKo) "yyyy년 M월" else "MMMM yyyy", Lang.locale)), Modifier.weight(1f),
                textAlign = TextAlign.Center, fontWeight = FontWeight.SemiBold, color = c.ink)
            TextButton(onClick = { store.followUpcoming = false; store.rosterDay = today }) { Text(L("Today")) }
            IconButton(onClick = { onMonth(month.plusMonths(1)) }) { Icon(Icons.Filled.ChevronRight, L("Next month")) }
        }
        Row {
            (0L..6L).forEach {
                Text(sunday.plus(it).getDisplayName(TextStyle.SHORT, Lang.locale), Modifier.weight(1f), textAlign = TextAlign.Center,
                    fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = c.muted)
            }
        }
        cells.chunked(7).forEach { week ->
            Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                week.forEach { date ->
                    if (date == null) Spacer(Modifier.weight(1f)) else {
                        val key = date.toString()
                        val out = flights[key] ?: emptyList()
                        val inbound = arrivals[key] ?: emptyList()
                        val days = duties[key] ?: emptyList()
                        val layover = layovers[key]
                        val hasFlight = out.isNotEmpty() || inbound.isNotEmpty()
                        val selected = key == store.rosterDay
                        val off = !hasFlight && days.firstOrNull()?.category == "Off / leave"
                        val spoken = (listOf(Fmt.displayDate(date.atStartOfDay(java.time.ZoneOffset.UTC).toInstant().toEpochMilli(), "UTC")) +
                            out.map { "${it.number} ${it.from} ${it.to} ${time(it)}" } + inbound.map { "${it.number} ${it.to}" } + days.map { it.label } +
                            listOfNotNull(layover?.let { "${L("Layover")} $it" })).joinToString(", ")
                        Column(Modifier.weight(1f).fillMaxHeight().heightIn(min = 62.dp).padding(vertical = 1.dp).clip(RoundedCornerShape(12.dp))
                            .background(if (selected) c.blue else if (hasFlight) c.blueSoft else Color.Transparent)
                            .then(if (key == today && !selected) Modifier.border(1.5.dp, c.blue, RoundedCornerShape(12.dp)) else Modifier)
                            .clickable { store.followUpcoming = false; store.rosterDay = key }
                            .semantics(mergeDescendants = true) { contentDescription = spoken; this.selected = selected },
                            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                            val main = if (selected) Color.White else if (off) c.muted else c.ink
                            Text("${date.dayOfMonth}", fontSize = 15.sp, fontWeight = if (key == today || selected) FontWeight.Bold else FontWeight.Normal, color = main)
                            if (out.size >= 3 && inbound.isEmpty()) out.forEach {
                                // Three or more departures: one row each.
                                Text("${it.from} ${time(it)}", fontSize = 8.sp, lineHeight = 10.sp, fontFamily = FontFamily.Monospace, color = if (selected) Color.White else c.blue, maxLines = 1)
                            } else {
                                val m = mark(out, inbound, days, layover)
                                Text(m.top, fontSize = 10.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace, maxLines = 1,
                                    color = if (selected) Color.White else if (hasFlight) c.blue else if (layover != null && days.isEmpty()) c.blue.copy(alpha = 0.6f)
                                    else if (off || days.isEmpty()) c.muted else Orange)
                                m.bottom?.let { Text(it, fontSize = 9.sp, lineHeight = 10.sp, textAlign = TextAlign.Center, maxLines = 2, color = if (selected) Color.White else c.muted) }
                            }
                        }
                    }
                }
                repeat(7 - week.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/** All flights by month; tapping one shows it in the calendar. */
@Composable
private fun FlightListSheet(store: AppStore, onDismiss: () -> Unit) {
    val c = LocalCrew.current
    FullSheet(L("All flights"), onDismiss) {
        if (store.flights.isEmpty()) Text(L("No flights yet. Add your roster first."), Modifier.padding(16.dp), color = c.muted)
        val groups = store.flights.groupBy { Fmt.format(it.departure, if (Lang.isKo) "yyyy년 M월" else "MMMM yyyy", store.zone(it.from)) }
        LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            groups.forEach { (month, flights) ->
                item(key = month) { SectionLabel(month) }
                items(flights, key = { it.id }) { f ->
                    Surface(onClick = { store.showInRoster(f); onDismiss() }, color = c.card, shape = RoundedCornerShape(16.dp)) {
                        Row(Modifier.fillMaxWidth().padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Badge(Fmt.badge(f.departure, store.zone(f.from)), if (f.departure < System.currentTimeMillis()) c.ground else c.blue)
                            Spacer(Modifier.width(12.dp))
                            Column {
                                Text("${f.number} · ${f.from} → ${f.to}", fontWeight = FontWeight.SemiBold, color = c.ink)
                                val dep = "${Fmt.stamp(f.departure, store.shown(f.from))} ${f.from} (${store.suffix})"
                                val arr = f.arrival?.let { "${Fmt.stamp(it, store.shown(f.to))} ${f.to} (${store.suffix})" } ?: L("arrival unknown")
                                Text("$dep → $arr", fontSize = 12.sp, color = c.muted)
                                store.layover(f)?.let { Text(LF("Layover %@ %@", f.to, Fmt.gap(it.first)), fontSize = 12.sp, color = c.mint) }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun Badge(text: String, color: Color) = Text(text, Modifier.clip(RoundedCornerShape(10.dp)).background(color).padding(horizontal = 9.dp, vertical = 5.dp),
    color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)

@Composable
private fun InfoRow(icon: androidx.compose.ui.graphics.vector.ImageVector, tint: Color, title: String, detail: String?, onClick: (() -> Unit)? = null) {
    val c = LocalCrew.current
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
        .heightIn(min = 48.dp).padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = tint)
        Spacer(Modifier.width(12.dp))
        Column {
            Text(title, color = c.ink)
            detail?.let { Text(it, fontSize = 12.sp, color = c.muted) }
        }
    }
}

@Composable
fun RosterScreen(store: AppStore, importer: Importer, modifier: Modifier) {
    val c = LocalCrew.current
    val now = rememberNow(60_000)
    var month by remember { mutableStateOf(YearMonth.now()) }
    var listing by remember { mutableStateOf(false) }
    var stats by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf<Pair<Flight, AlarmRecord?>?>(null) }
    var editingFlight by remember { mutableStateOf<Flight?>(null) }
    var deleting by remember { mutableStateOf<Flight?>(null) }
    var delaying by remember { mutableStateOf<Flight?>(null) }
    LaunchedEffect(store.state.flights) { store.followUpcomingDay() }
    LaunchedEffect(store.rosterDay) { Fmt.date(store.rosterDay)?.let { month = YearMonth.from(it) } }

    val day = store.rosterDay
    val dayFlights = store.flightsOn(day)
    val dayArrivals = store.flightsArriving(day)
    // The day of the inbound flight already shows the stay under that flight.
    val stay = store.stay(day)?.takeIf { s -> dayFlights.none { it.id == s.id } }
    val duties = store.state.duties.filter { it.date == day }.filter { stay == null || it.code != "LO" }

    Screen(L("Roster"), modifier, store, actions = {
        IconButton(onClick = { stats = true }) { Icon(Icons.Filled.BarChart, L("Flight statistics")) }
        IconButton(onClick = { listing = true }) { Icon(Icons.Filled.List, L("All flights")) }
        AddRosterMenu(importer)
    }) {
        item { MonthCard(store, month) { month = it } }
        stay?.let { s ->
            store.layover(s)?.let { lay ->
                item {
                    CrewCard {
                        InfoRow(Icons.Filled.Hotel, c.mint, LF("Layover %@ %@", s.to, Fmt.gap(lay.first)), null)
                        store.hotel(s)?.let { HotelLine(it, s.to) }
                    }
                }
            }
        }
        if ((dayFlights.isEmpty() && stay == null) || duties.isNotEmpty()) item {
            CrewCard {
                duties.forEach { InfoRow(if (it.category == "Off / leave") Icons.Filled.Hotel else Icons.Filled.Description, c.blue, L(it.category), it.label) }
                if (dayFlights.isEmpty() && dayArrivals.isEmpty()) Text(L("No flights on this day. Choose another date or import your roster."), color = c.muted)
            }
        }
        if (dayArrivals.isNotEmpty()) {
            item { SectionLabel(L("Arrivals")) }
            item {
                CrewCard {
                    dayArrivals.forEach { f ->
                        InfoRow(Icons.Filled.FlightLand, c.blue, "${f.number} · ${f.from} → ${f.to}",
                            LF("Arrives %@ %@ (%@)", f.to, f.arrival?.let { Fmt.time(it, store.shown(f.to)) } ?: "—", store.suffix)) { store.showInRoster(f) }
                    }
                }
            }
        }
        items(dayFlights, key = { it.id }) { f ->
            var menu by remember { mutableStateOf(false) }
            Surface(Modifier.fillMaxWidth(), shape = RoundedCornerShape(24.dp), color = c.card) {
                Column {
                    Row(Modifier.fillMaxWidth().background(c.blueSoft).padding(start = 14.dp, top = 8.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Badge(Fmt.badge(f.departure, store.zone(f.from)), c.blue)
                        Column(Modifier.weight(1f).padding(start = 12.dp)) {
                            Text("${f.number} · ${f.from} → ${f.to}", fontWeight = FontWeight.Bold, color = c.ink)
                            val dep = "${f.from} ${Fmt.time(f.departure, store.shown(f.from))}"
                            Text(dep + (f.arrival?.let {
                                val days = store.arrivalDays(f)
                                " → ${f.to} ${Fmt.time(it, store.shown(f.to))}" + if (days == 0) "" else if (days > 0) " +$days" else " $days"
                            } ?: "") + " (${store.suffix})", fontSize = 12.sp, color = c.muted)
                            // Base-station times, only where they differ from the airport's local time.
                            if (!store.settings.displayUTC) {
                                fun differs(airport: String, at: Long) = Fmt.time(at, store.homeZone) != Fmt.time(at, store.zone(airport))
                                val parts = listOfNotNull(
                                    if (differs(f.from, f.departure)) LF("DEP %@", "${store.home} ${Fmt.time(f.departure, store.homeZone)}") else null,
                                    f.arrival?.takeIf { differs(f.to, it) }?.let { LF("ARR %@", "${store.home} ${Fmt.time(it, store.homeZone)}") })
                                if (parts.isNotEmpty()) Text("${L("Base")} · ${parts.joinToString(" · ")}", fontSize = 12.sp, color = c.muted)
                            }
                        }
                        Box {
                            IconButton(onClick = { menu = true }) { Icon(Icons.Filled.MoreVert, L("More")) }
                            DropdownMenu(menu, { menu = false }) {
                                fun item(label: String, icon: androidx.compose.ui.graphics.vector.ImageVector, run: () -> Unit): @Composable () -> Unit = {
                                    DropdownMenuItem(text = { Text(L(label)) }, leadingIcon = { Icon(icon, null) }, onClick = { menu = false; run() })
                                }
                                item("Add reminder", Icons.Filled.Add) { editing = f to null }()
                                item("Departure delayed…", Icons.Filled.Update) { delaying = f }()
                                item("Edit flight", Icons.Filled.Edit) { editingFlight = f }()
                                item("Show in Briefing", Icons.Filled.Flight) { store.selectedFlightID = f.id; store.tab = 0 }()
                                item("Delete flight", Icons.Filled.Delete) { deleting = f }()
                            }
                        }
                    }
                    Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        StepBar(store.barNodes(f, now), now, store.silentTimes(f))
                        store.groundGap(f)?.let { (minutes, previous) ->
                            Text(LF("Ground time · %@ after %@ arrival", Fmt.gap(minutes), previous.number), fontSize = 13.sp, color = c.muted)
                        }
                        store.layover(f)?.let { (minutes, next) ->
                            Row {
                                Icon(Icons.Filled.Hotel, null, tint = c.mint, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(8.dp))
                                Column {
                                    Text(LF("Layover %@ · %@ until %@", f.to, Fmt.gap(minutes), next.number), fontSize = 13.sp, color = c.mint)
                                    store.hotel(f)?.let { HotelLine(it, f.to) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    if (listing) FlightListSheet(store) { listing = false }
    if (stats) StatsSheet(store) { stats = false }
    editing?.let { (f, a) -> ReminderSheet(store, f, a) { editing = null } }
    editingFlight?.let { FlightEditorSheet(store, it) { editingFlight = null } }
    delaying?.let { DelaySheet(store, it) { delaying = null } }
    deleting?.let { f -> ConfirmDialog(L("Delete this flight?"), "${f.number} ${f.from} → ${f.to}", L("Delete flight and its alarms"), { deleting = null }) { store.deleteFlight(f) } }
}
