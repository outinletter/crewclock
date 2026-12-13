package com.addvalue.crewclock

import android.content.Intent
import android.media.MediaPlayer
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

@Composable
private fun LinkRow(label: String, value: String? = null, valueColor: Color = LocalCrew.current.muted, onClick: (() -> Unit)? = null) {
    Row(Modifier.fillMaxWidth().then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier).heightIn(min = 52.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f), color = LocalCrew.current.ink)
        value?.let { Text(it, color = valueColor) }
    }
}

@Composable
private fun HomeBaseRow(store: AppStore, domestic: Boolean) {
    val focus = LocalFocusManager.current
    val saved = store.settings.codes(domestic).joinToString(", ")
    var text by remember(saved) { mutableStateOf(saved) }
    var error by remember { mutableStateOf<String?>(null) }
    fun save() {
        val codes = text.uppercase().split(",").map { it.trim() }.filter { it.isNotEmpty() }.distinct()
        if (codes.isEmpty() || !codes.all { it.length == 3 && store.zone(it) != null }) { error = L("Enter known airport codes separated by commas."); return }
        error = null
        focus.clearFocus()
        val value = codes.joinToString(", ")
        store.updateSettings { if (domestic) it.copy(domesticBaseApt = value) else it.copy(baseApt = value) }
        text = value
    }
    Column {
        Row(verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(text, { text = it }, Modifier.weight(1f), label = { Text(L(if (domestic) "Domestic" else "International")) }, singleLine = true,
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters, autoCorrectEnabled = false, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { save() }))
            if (text != saved) { Spacer(Modifier.width(8.dp)); Button(onClick = { save() }) { Text(L("Save")) } }
        }
        error?.let { Text(it, fontSize = 12.sp, color = MaterialTheme.colorScheme.error) }
    }
}

private val terms = listOf(
    "FT · Flight time" to "Total block time of the flight from the roster (departure to arrival), not an official flight-time calculation.",
    "FDP · Flight duty period" to "Time from the show-up (report) to the arrival of the flight, using the show-up minutes set in Settings. Check your operator's limits.",
    "Report · Show-up" to "The time duty starts: departure time minus the show-up setting.",
    "Block time" to "Scheduled time from departure to arrival.",
    "LT / L · Local time" to "Airport-local time. Z or UTC shows universal time instead (Settings > Flight duty).",
    "WOCL · Window of circadian low" to "The body-clock low, about 02:00–06:00 at your home base. Shown for reference only.",
    "FLY / TVL" to "FLY is operating crew; TVL is a crew member travelling as a passenger.",
    "P1 · P2 · F1 · F2" to "Position badges of the iFlight crew list: P1/P2 captains, F1/F2 first officers.",
    "My rest" to "The in-flight rest period you selected in the rest planner.",
)

@Composable
fun SettingsScreen(store: AppStore, modifier: Modifier) {
    val c = LocalCrew.current
    val context = LocalContext.current
    val s = store.settings
    var sync by remember { mutableStateOf(false) }
    var glossary by remember { mutableStateOf(false) }
    var sounds by remember { mutableStateOf(false) }
    var reset by remember { mutableStateOf(false) }
    var preset by remember { mutableStateOf<Pair<PresetGroup, Preset>?>(null) }
    var document by remember { mutableStateOf<DocumentItem?>(null) }
    fun open(url: String) = runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
    val soundName = if (s.sound == "beep") "CrewClock Beep" else "System Default"

    Screen(L("Settings"), modifier, store) {
        item {
            store.iflightRevision
            val at = IFlightStore.cache.syncedAt
            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(c.blueSoft.copy(alpha = 0.6f)).clickable { sync = true }.padding(16.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(44.dp).clip(RoundedCornerShape(10.dp)).background(c.blue), contentAlignment = Alignment.Center) {
                    Icon(Icons.Filled.Groups, null, tint = Color.White)
                }
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text(L("iFlight crew sync"), fontWeight = FontWeight.Bold, color = c.ink)
                    Text(if (at == null) L("Sign in") else LF("Saved %@ · offline ready", Fmt.stamp(at, store.deviceZone)), fontSize = 14.sp, color = c.muted)
                }
                Icon(Icons.Filled.ChevronRight, null, tint = c.muted)
            }
        }
        item { Footer(L("Sign in to the crew portal to save this and next month's crew lists. They appear on the Briefing flight card.")) }

        item { SectionHeader(L("Alarms")) }
        item {
            CrewCard {
                val allowed = Alarms.authorized(context)
                LinkRow(L("System alarms"), L(if (allowed) "Allowed" else "Not allowed"), if (allowed) c.mint else Orange) { openAlarmSettings(context) }
                if (!allowed) TextButton(onClick = { store.publish() }) { Text(L("Retry alarm scheduling")) }
                LinkRow(L("Alarm sound"), L(soundName)) { sounds = true }
                SwitchRow(L("Live Activity"), s.liveActivity) { v -> store.updateSettings { it.copy(liveActivity = v) } }
            }
        }
        item { Footer(Surfaces.error?.let { L(it) } ?: L("Live Activity shows the next alarm on the Lock Screen and in the notification shade.")) }

        item { SectionHeader(L("Home bases")) }
        item { CrewCard { HomeBaseRow(store, false); Spacer(Modifier.height(8.dp)); HomeBaseRow(store, true) } }
        item { Footer(L("Three-letter airport codes separated by commas. The first one is your home time zone.")) }

        item { SectionHeader(L("Flight duty")) }
        item {
            CrewCard {
                Stepper(L("Show-up before departure"), if (s.reportMinutes == 0) L("Off") else Fmt.short(s.reportMinutes), s.reportMinutes > 0, s.reportMinutes < 300) { d ->
                    store.updateSettings { it.copy(reportMinutes = (it.reportMinutes + d * 5).coerceIn(0, 300)) }
                }
                SwitchRow(L("Show times in UTC"), s.displayUTC) { v -> store.updateSettings { it.copy(displayUTC = v) } }
            }
        }
        item { Footer(L("Show-up (report) time appears on the flight time bar. UTC shows Z times instead of airport-local time. Check your operator's limits; this is not an official calculation.")) }

        PresetGroup.entries.forEach { group ->
            item(key = group.name) { SectionHeader(LF("Presets · %@", L(group.title))) }
            items(s.presetList(group), key = { group.name + it.id }) { p ->
                SwipeRow(onDelete = {
                    store.updateSettings { set -> set.copy(presets = set.presets + (group.name to (set.presets[group.name] ?: group.defaults).filter { it.id != p.id })) }
                }) {
                    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(c.card).heightIn(min = 52.dp).padding(horizontal = 16.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Row(Modifier.weight(1f).heightIn(min = 52.dp).clickable { preset = group to p }, verticalAlignment = Alignment.CenterVertically) {
                            Text(L(p.label), Modifier.weight(1f), color = if (p.enabled) c.ink else c.muted)
                            Text(Fmt.offset(p.minutes), color = c.muted)
                        }
                        Spacer(Modifier.width(16.dp))
                        Switch(p.enabled, { on ->
                            store.updateSettings { set ->
                                set.copy(presets = set.presets + (group.name to (set.presets[group.name] ?: group.defaults).map { if (it.id == p.id) it.copy(enabled = on) else it }))
                            }
                        }, Modifier.semantics { contentDescription = L(p.label) })
                    }
                }
            }
            item {
                TextButton(onClick = { preset = group to Preset("p${store.newID()}", "New reminder", 60) }) {
                    Icon(Icons.Filled.Add, null); Spacer(Modifier.width(6.dp)); Text(L("Add preparation preset"))
                }
                if (group == PresetGroup.intl) Footer(L("Changes apply to existing flights automatically. Swipe a preset to delete it."))
            }
        }

        item { SectionHeader(L("Display")) }
        item {
            CrewCard {
                Text(L("Language"), color = c.ink)
                Segmented(listOf("한국어", "English"), if (s.language == "ko") 0 else 1) { i -> store.updateSettings { it.copy(language = if (i == 0) "ko" else "en") } }
                Spacer(Modifier.height(12.dp))
                Text(L("Appearance"), color = c.ink)
                val modes = listOf("System", "Light", "Dark")
                Segmented(modes.map { L(it) }, modes.indexOf(s.appearance)) { i -> store.updateSettings { it.copy(appearance = modes[i]) } }
            }
        }

        item { SectionHeader(L("Document expiry")) }
        item {
            CrewCard {
                store.state.documents.forEach { d ->
                    SwipeRow(onDelete = { store.deleteDocument(d.id) }) {
                        Row(Modifier.fillMaxWidth().background(c.card).clickable { document = d }.heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(d.name, color = c.ink)
                                Text(Fmt.ymd(d.expiry, store.deviceZone), fontSize = 12.sp, color = c.muted)
                            }
                            Text(if (d.daysLeft < 0) L("Expired") else LF("%d days", d.daysLeft), color = if (d.daysLeft <= 90) Orange else c.muted)
                        }
                    }
                }
                TextButton(onClick = { document = DocumentItem(store.newID(), "", System.currentTimeMillis() + 365 * AppStore.DAY) }) {
                    Icon(Icons.Filled.Add, null); Spacer(Modifier.width(6.dp)); Text(L("Add document"))
                }
            }
        }
        item { Footer(L("Passport, visa, medical and licence dates. Briefing warns from 90 days before expiry.")) }

        item { SectionHeader(L("Reset roster data")) }
        item {
            CrewCard {
                TextButton(onClick = { reset = true }, enabled = store.flights.isNotEmpty()) {
                    Icon(Icons.Filled.Delete, null); Spacer(Modifier.width(6.dp)); Text(L("Delete all roster"))
                }
            }
        }
        item { Footer(L("Removes flights and their linked flight alarms. Personal alarms, repeating reminders and settings are kept.")) }

        item { SectionHeader(L("About")) }
        item {
            CrewCard {
                LinkRow(L("Terms and abbreviations")) { glossary = true }
                LinkRow(L("Privacy policy")) { open("https://outinletter.github.io/crewclock/privacy.html") }
                LinkRow(L("Support")) { open("https://outinletter.github.io/crewclock/support.html") }
                val info = context.packageManager.getPackageInfo(context.packageName, 0)
                LinkRow(L("Version"), "${info.versionName} (${info.versionCode})")
            }
        }
        item { Footer(L("Schedules and preparation notes stay on this device. Roster files and images are read on the device only.") + "\n\n" +
            L("Personal organization only. Use your airline’s official operational procedures and roster.")) }
    }

    if (sync) IFlightSheet(store) { sync = false }
    if (glossary) FullSheet(L("Terms and abbreviations"), { glossary = false }) {
        androidx.compose.foundation.lazy.LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            items(terms.size) { i ->
                Column {
                    Text(L(terms[i].first), fontWeight = FontWeight.Bold, color = c.ink)
                    Text(L(terms[i].second), fontSize = 14.sp, color = c.muted)
                }
            }
        }
    }
    if (sounds) AlertDialog(onDismissRequest = { sounds = false }, title = { Text(L("Alarm sound")) }, confirmButton = {}, text = {
        Column {
            listOf("" to "System Default", "beep" to "CrewClock Beep").forEach { (value, label) ->
                Row(Modifier.fillMaxWidth().clickable {
                    if (value == "beep") MediaPlayer.create(context, R.raw.crewclock_beep)?.let { player ->
                        player.start()
                        Handler(Looper.getMainLooper()).postDelayed({ player.release() }, 3000)
                    }
                    store.updateSettings { it.copy(sound = value) }
                    sounds = false
                }.heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
                    RadioButton(s.sound == value, null)
                    Spacer(Modifier.width(8.dp))
                    Text(L(label))
                }
            }
        }
    })
    if (reset) ConfirmDialog(L("Delete all roster?"),
        LF("Delete all %lld flights, their flight alarms and preparation lists? This cannot be undone.", store.flights.size), L("Delete all"), { reset = false }) {
        store.clearRoster()
    }
    preset?.let { (group, p) -> PresetSheet(store, group, p) { preset = null } }
    document?.let { DocumentSheet(store, it) { document = null } }
}
