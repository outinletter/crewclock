package com.addvalue.crewclock

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** Crew list of a synced flight; hidden when no crew has been saved. */
@Composable
fun FlightCrewCard(store: AppStore, flight: Flight) {
    store.iflightRevision
    val duty = IFlightStore.savedDuty(flight) ?: return
    if (duty.crew.isEmpty()) return
    val crew = duty.crew.byPosition()
    val own = remember(duty) { CrewHistory.ownID(IFlightStore.cache.duties) }
    val history = remember(duty) { CrewHistory.people(IFlightStore.cache.duties) }
    var open by remember(flight.id) { mutableStateOf<String?>(null) }
    CrewCard {
        SectionLabel(LF("Crew · %@", flight.number))
        Spacer(Modifier.height(6.dp))
        crew.forEachIndexed { i, c ->
            if (i > 0) HorizontalDivider()
            CrewRow(c, if (c.crewId == own) null else history[c.crewId], duty, open == c.crewId) { open = if (open == c.crewId) null else c.crewId }
        }
    }
}

/** One crew line. Tapping it unfolds the shared history underneath. */
@Composable
fun CrewRow(crew: IFlightCrew, person: CrewPerson?, current: IFlightDuty?, isOpen: Boolean, toggle: () -> Unit) {
    val c = LocalCrew.current
    val haptic = LocalHapticFeedback.current
    var showingAll by remember(isOpen) { mutableStateOf(false) }
    val next = person?.next(current)
    val expandable = person != null && (person.flown.isNotEmpty() || next != null)
    val times = person?.tripsBefore(current) ?: 0
    Column {
        Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp))
            .then(if (expandable) Modifier.clickable(onClickLabel = L("Crew history")) { haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove); toggle() } else Modifier)
            .heightIn(min = 48.dp).padding(vertical = 3.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(crew.pic.ifEmpty { crew.rank }, Modifier.width(40.dp).clip(RoundedCornerShape(6.dp))
                .background(if (crew.operating) c.blueSoft else c.muted.copy(alpha = 0.14f)).padding(vertical = 3.dp),
                fontSize = 12.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace, textAlign = TextAlign.Center,
                color = if (crew.operating) c.blue else c.muted)
            Spacer(Modifier.width(8.dp))
            Column(Modifier.weight(1f)) {
                Row {
                    Text(crew.name, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.ink, modifier = Modifier.weight(1f, false))
                    if (times > 0) Text("  " + LF("(%d×)", times), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.blue)
                }
                if (Lang.isKo && !crew.localName.isNullOrEmpty()) Text(crew.localName, fontSize = 13.sp, color = c.muted)
            }
            Text(crew.crewId, fontSize = 13.sp, color = c.muted)
            if (expandable) Icon(if (isOpen) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null, tint = c.muted, modifier = Modifier.size(18.dp))
            else Spacer(Modifier.width(18.dp))
        }
        if (isOpen && expandable && person != null) {
            val trips = person.trips
            Column(Modifier.padding(start = 48.dp, bottom = 6.dp).fillMaxWidth().clip(RoundedCornerShape(8.dp))
                .background(c.blueSoft.copy(alpha = 0.5f)).padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (trips.isNotEmpty()) Row {
                    val stats = listOf(L("Together") to LF("%d×", trips.size), L("This year") to LF("%d×", person.tripsThisYear()), L("Place") to LF("#%d", person.place)) +
                        if (person.rank.isEmpty()) emptyList() else listOf(L("Rank") to person.rank)
                    stats.forEach { (title, value) ->
                        Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                            Text(title, fontSize = 11.sp, color = c.muted)
                            Text(value, fontSize = 14.sp, fontWeight = FontWeight.Bold, color = c.ink)
                        }
                    }
                }
                (if (showingAll) trips else trips.take(3)).forEach { legs ->
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(CrewHistory.shortDay(legs[0].day), Modifier.width(52.dp), fontSize = 12.sp, color = c.ink)
                        Text(CrewHistory.tripCodes(legs), Modifier.weight(1f), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = c.ink, maxLines = 1)
                        Text(CrewHistory.tripRoute(legs), fontSize = 12.sp, fontFamily = FontFamily.Monospace, color = c.ink, maxLines = 1)
                    }
                }
                if (trips.size > 3 && !showingAll) TextButton(onClick = { showingAll = true }, modifier = Modifier.fillMaxWidth()) { Text(LF("View all %d", trips.size)) }
                next?.let { Text("${L("Next together")} ${CrewHistory.shortDay(it.day)} · ${it.code}", fontSize = 12.sp, color = c.blue) }
            }
        }
    }
}
