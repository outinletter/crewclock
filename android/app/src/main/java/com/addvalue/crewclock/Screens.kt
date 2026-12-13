package com.addvalue.crewclock

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Hotel
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import java.time.LocalTime
import java.time.YearMonth
import java.time.ZoneId

@Composable
private fun Screen(title: String, modifier: Modifier, content: androidx.compose.foundation.lazy.LazyListScope.() -> Unit) {
    LazyColumn(modifier.fillMaxSize().padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp),
        contentPadding = PaddingValues(vertical = 12.dp)) {
        item { Text(L(title), fontSize = 34.sp, fontWeight = FontWeight.Bold) }
        content()
    }
}

/** One ticking clock for countdowns. */
@Composable
private fun rememberNow(): Long {
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) { while (true) { kotlinx.coroutines.delay(30_000); now = System.currentTimeMillis() } }
    return now
}

@Composable
private fun FlightCard(store: AppStore, f: Flight, onClick: (() -> Unit)? = null) {
    val c = LocalCrew.current
    CrewCard(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(f.number, fontWeight = FontWeight.Bold, fontSize = 18.sp)
            Text(Fmt.format(f.departure, "MM/dd EEE", store.zone(f.from)), color = c.muted)
        }
        HorizontalDivider(Modifier.padding(vertical = 8.dp))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Column {
                Text(f.from, fontSize = 40.sp, fontWeight = FontWeight.Black)
                Text(Fmt.time(f.departure, store.shown(f.from)), fontSize = 30.sp, fontWeight = FontWeight.Bold, color = c.blue)
            }
            Text(f.arrival?.let { Fmt.span(((it - f.departure) / AppStore.MINUTE).toInt()) } ?: "—", color = c.muted, modifier = Modifier.align(Alignment.CenterVertically))
            Column(horizontalAlignment = Alignment.End) {
                Text(f.to, fontSize = 40.sp, fontWeight = FontWeight.Black)
                Text(f.arrival?.let { Fmt.time(it, store.shown(f.to)) } ?: "—", fontSize = 30.sp, fontWeight = FontWeight.Bold, color = c.blue)
            }
        }
    }
}

@Composable
fun BriefingScreen(store: AppStore, modifier: Modifier) {
    val c = LocalCrew.current
    val now = rememberNow()
    val f = store.briefingFlight
    Screen("Briefing", modifier) {
        if (f == null) {
            item { Text(L("No upcoming flights"), color = c.muted) }
            return@Screen
        }
        val list = store.flights
        val index = list.indexOfFirst { it.id == f.id }
        item {
            CrewCard {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    IconButton(enabled = index > 0, onClick = { store.selectedFlightID = list[index - 1].id }) { Icon(Icons.AutoMirrored.Filled.KeyboardArrowLeft, L("Previous flight")) }
                    Text("${Fmt.ymd(f.departure, store.zone(f.from))} ${f.number} ${f.from} → ${f.to}", Modifier.weight(1f), textAlign = TextAlign.Center, fontWeight = FontWeight.SemiBold)
                    IconButton(enabled = index in 0 until list.lastIndex, onClick = { store.selectedFlightID = list[index + 1].id }) { Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, L("Next flight")) }
                }
            }
        }
        item { FlightCard(store, f) }
        item { SectionLabel(L("Preparation reminders")) }
        val steps = store.flightAlarms(f)
        val showUp = if (store.settings.reportMinutes > 0) f.departure - store.settings.reportMinutes * AppStore.MINUTE else null
        val rows: List<Pair<Long, AlarmRecord?>> = (steps.map { it.time to it } + listOfNotNull(showUp?.let { it to null })).sortedBy { it.first }
        items(rows) { (time, a) ->
            CrewCard {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text("${Fmt.time(time, store.shown(f.from))} (${store.suffix})", fontWeight = FontWeight.Bold, color = if (time > now) c.ink else c.muted)
                        Text(L(a?.label ?: "Show-Up"), color = c.muted)
                    }
                    if (a != null) Switch(checked = a.armed, onCheckedChange = { store.toggle(a, it) })
                }
            }
        }
        if (f.arrival != null && f.arrival > now) item(key = "rest_${f.id}") { RestCard(store, f) }
        item { SectionLabel(L("Personal preparation")) }
        item {
            val tasks = store.tasks(f)
            CrewCard {
                tasks.forEach { task ->
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.heightIn(min = 48.dp)) {
                        Checkbox(checked = task.checkedAt != null, onCheckedChange = { on ->
                            store.setTasks(f, tasks.map { if (it.id == task.id) it.copy(checkedAt = if (on) System.currentTimeMillis() else null) else it })
                        })
                        Text(L(task.label))
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun RestCard(store: AppStore, f: Flight) {
    val c = LocalCrew.current
    val saved = store.settings.restPlans[f.id]
    var config by remember(f.id) { mutableStateOf(saved ?: RestConfig()) }
    CrewCard {
        SectionLabel(L("In-flight rest"))
        @Composable
        fun Pick(title: String, values: List<Int>, selected: Int, text: (Int) -> String, pick: (Int) -> Unit) {
            Text(L(title), color = c.muted, fontSize = 13.sp)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                values.forEach { v -> FilterChip(v == selected, { pick(v) }, { Text(text(v)) }) }
            }
        }
        Pick("Periods", listOf(2, 3, 4), config.periods, { "$it" }) { config = config.copy(periods = it, mine = 0) }
        Pick("After departure (min)", listOf(30, 45, 60, 90), config.after, { "$it" }) { config = config.copy(after = it) }
        Pick("Before arrival (min)", listOf(60, 90, 120), config.before, { "$it" }) { config = config.copy(before = it) }
        Pick("My turn", (0 until config.periods).toList(), config.mine, { "${it + 1}" }) { config = config.copy(mine = it) }
        runCatching { store.restPeriods(f, config) }.getOrNull()?.forEachIndexed { i, (from, to) ->
            Text("${i + 1}. ${Fmt.time(from, store.shown(f.from))}–${Fmt.time(to, store.shown(f.from))} (${store.suffix})",
                fontWeight = if (i == config.mine) FontWeight.Bold else FontWeight.Normal)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(onClick = { store.saveRest(f, config) }) { Text(L("Save rest alarms")) }
            if (saved != null) TextButton(onClick = { store.saveRest(f, null) }) { Text(L("Remove rest plan")) }
        }
    }
}

@Composable
fun RosterScreen(store: AppStore, modifier: Modifier, openBriefing: (Flight) -> Unit) {
    val c = LocalCrew.current
    val start = store.activeFlight?.let { LocalDate.parse(Fmt.ymd(it.departure, store.zone(it.from))) } ?: LocalDate.now()
    var day by remember { mutableStateOf(start) }
    var month by remember { mutableStateOf(YearMonth.from(start)) }
    val byDay = store.flights.groupBy { Fmt.ymd(it.departure, store.zone(it.from)) }
    Screen("Roster", modifier) {
        item {
            CrewCard {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    IconButton(onClick = { month = month.minusMonths(1) }) { Icon(Icons.AutoMirrored.Filled.KeyboardArrowLeft, L("Previous month")) }
                    Text("${month.year}-${"%02d".format(month.monthValue)}", Modifier.weight(1f), textAlign = TextAlign.Center, fontWeight = FontWeight.Bold)
                    IconButton(onClick = { month = month.plusMonths(1) }) { Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, L("Next month")) }
                }
                val lead = month.atDay(1).dayOfWeek.value % 7
                (List(lead) { 0 } + (1..month.lengthOfMonth())).chunked(7).forEach { week ->
                    Row {
                        for (i in 0 until 7) {
                            val d = week.getOrElse(i) { 0 }
                            Column(Modifier.weight(1f).height(52.dp).clickable(enabled = d > 0) { day = month.atDay(d) }, horizontalAlignment = Alignment.CenterHorizontally) {
                                if (d > 0) {
                                    val date = month.atDay(d)
                                    val flight = byDay[date.toString()]?.firstOrNull()
                                    val duty = store.state.duties.firstOrNull { it.date == date.toString() }
                                    Text("$d", fontWeight = if (date == day) FontWeight.Black else FontWeight.Normal, color = if (date == day) c.blue else c.ink)
                                    Text(flight?.to ?: duty?.code ?: "", fontSize = 11.sp, color = if (flight != null) c.blue else c.muted, maxLines = 1)
                                }
                            }
                        }
                    }
                }
            }
        }
        val flights = byDay[day.toString()].orEmpty()
        items(store.state.duties.filter { it.date == day.toString() }) { duty ->
            CrewCard { Text(L(duty.category)); Text(duty.label, color = c.muted, fontSize = 13.sp) }
        }
        if (flights.isEmpty()) item { Text(L("No flights on this day. Choose another date or import your roster."), color = c.muted) }
        items(flights) { f ->
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                FlightCard(store, f) { openBriefing(f) }
                store.layover(f)?.let { (minutes, next) ->
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Icon(Icons.Filled.Hotel, null, tint = c.mint)
                        Text(LF("Layover %@ · %@ until %@", f.to, Fmt.gap(minutes), next.number), color = c.mint, fontSize = 13.sp)
                    }
                }
                TextButton(onClick = { store.deleteFlight(f) }) { Text(L("Delete flight")) }
            }
        }
    }
}

@Composable
fun AlarmsScreen(store: AppStore, modifier: Modifier) {
    val c = LocalCrew.current
    val now = rememberNow()
    var label by remember { mutableStateOf("") }
    var time by remember { mutableStateOf("") }
    var minutes by remember { mutableStateOf("") }
    Screen("Alarms", modifier) {
        item {
            CrewCard {
                SectionLabel(L("Timer"))
                OutlinedTextField(minutes, { minutes = it.filter(Char::isDigit).take(5) }, label = { Text(L("Minutes")) }, modifier = Modifier.fillMaxWidth())
                Button(enabled = minutes.isNotEmpty(), onClick = { store.addTimer("", minutes.toInt()); minutes = "" }) { Text(L("Start")) }
            }
        }
        item {
            CrewCard {
                SectionLabel(L("Personal alarms"))
                OutlinedTextField(label, { label = it }, label = { Text(L("Label")) }, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(time, { time = it }, label = { Text("HH:mm") }, modifier = Modifier.fillMaxWidth())
                Button(onClick = {
                    val at = runCatching { LocalTime.parse(time.padStart(5, '0')) }.getOrNull()
                    if (at == null) store.notice = L("Enter a valid date and 24-hour time.")
                    else {
                        var next = LocalDate.now().atTime(at).atZone(ZoneId.systemDefault())
                        if (next.toInstant().toEpochMilli() <= System.currentTimeMillis()) next = next.plusDays(1)
                        store.addPersonal(label, next.toInstant().toEpochMilli()); label = ""; time = ""
                    }
                }) { Text(L("Add")) }
            }
        }
        items(store.state.alarms.filter { it.time > now }.sortedBy { it.time }, key = { it.id }) { a ->
            val zone = store.flight(a.flightID)?.let { store.shown(it.from) } ?: ZoneId.systemDefault().id
            CrewCard {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text("${Fmt.format(a.time, "MM/dd EEE HH:mm", zone)}", fontWeight = FontWeight.Bold)
                        Text(L(a.label.ifEmpty { "Personal alarm" }), color = c.muted)
                    }
                    if (a.kind != AlarmKind.flight) IconButton(onClick = { store.delete(a) }) { Icon(Icons.Filled.Delete, L("Delete")) }
                    Switch(checked = a.armed, onCheckedChange = { store.toggle(a, it) })
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SettingsScreen(store: AppStore, modifier: Modifier) {
    val s = store.settings
    val context = LocalContext.current
    var paste by remember { mutableStateOf("") }
    val focus = LocalFocusManager.current
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) context.contentResolver.openInputStream(uri)?.use { store.importText(it.bufferedReader().readText()) }
    }
    @Composable
    fun Choice(title: String, options: List<Pair<String, String>>, selected: String, pick: (String) -> Unit) {
        SectionLabel(L(title))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            options.forEach { (value, name) -> FilterChip(selected == value, { pick(value) }, { Text(name) }) }
        }
    }
    Screen("Settings", modifier) {
        item {
            CrewCard {
                SectionLabel(L("Add Roster"))
                OutlinedTextField(paste, { paste = it }, label = { Text("2027-06-15 KE969 ICN PRG 10:50") }, modifier = Modifier.fillMaxWidth(), minLines = 3)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(enabled = paste.isNotBlank(), onClick = { store.importText(paste); paste = ""; focus.clearFocus() }) { Text(L("Import")) }
                    OutlinedButton(onClick = { picker.launch(arrayOf("text/*", "application/octet-stream")) }) { Text("ICS") }
                }
            }
        }
        item {
            CrewCard {
                Choice("Language", listOf("ko" to "한국어", "en" to "English"), s.language) { store.update(s.copy(language = it)) }
                Choice("Appearance", listOf("System", "Light", "Dark").map { it to L(it) }, s.appearance) { store.update(s.copy(appearance = it)) }
                Choice("Show-up before departure", listOf(0, 60, 95, 120).map { "$it" to if (it == 0) L("Off") else Fmt.span(it) }, "${s.reportMinutes}") { store.update(s.copy(reportMinutes = it.toInt())) }
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(L("Show times in UTC"), Modifier.weight(1f))
                    Switch(s.displayUTC, { store.update(s.copy(displayUTC = it)) })
                }
            }
        }
        item {
            CrewCard {
                SectionLabel(L("Home bases"))
                OutlinedTextField(s.baseApt, { store.update(s.copy(baseApt = it.uppercase())) }, label = { Text(L("International")) })
                OutlinedTextField(s.domesticBaseApt, { store.update(s.copy(domesticBaseApt = it.uppercase())) }, label = { Text(L("Domestic")) })
            }
        }
        items(PresetGroup.entries.toList()) { group ->
            CrewCard {
                SectionLabel("${L("Reminder presets")} · ${L(group.title)}")
                val list = s.presetList(group)
                fun save(p: Preset) = store.update(s.copy(presets = s.presets + (group.name to list.map { if (it.id == p.id) p else it })))
                list.forEach { p ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(L(p.label))
                            Text(Fmt.span(p.minutes), color = LocalCrew.current.muted, fontSize = 13.sp)
                        }
                        TextButton(onClick = { save(p.copy(minutes = maxOf(0, p.minutes - 5))) }) { Text("−5") }
                        TextButton(onClick = { save(p.copy(minutes = minOf(10080, p.minutes + 5))) }) { Text("+5") }
                        Switch(p.enabled, { save(p.copy(enabled = it)) })
                    }
                }
            }
        }
    }
}
