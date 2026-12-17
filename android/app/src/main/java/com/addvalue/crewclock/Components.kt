@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)

package com.addvalue.crewclock

import android.content.Intent
import android.net.Uri
import androidx.compose.ui.platform.LocalContext
import androidx.compose.material.icons.filled.Map
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.Add
import androidx.compose.material3.*
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.delay
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZoneOffset

@Composable
fun rememberNow(period: Long = 15_000): Long {
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(period) { while (true) { now = System.currentTimeMillis(); delay(period) } }
    return now
}

/** A tab page: large title, trailing actions, pull to refresh. */
@Composable
fun Screen(title: String, modifier: Modifier, store: AppStore, actions: @Composable RowScope.() -> Unit = {}, content: LazyListScope.() -> Unit) {
    var refreshing by remember { mutableStateOf(false) }
    LaunchedEffect(refreshing) { if (refreshing) { store.refresh(); delay(300); refreshing = false } }
    Column(modifier.fillMaxSize().background(LocalCrew.current.background)) {
        Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f), fontSize = 30.sp, fontWeight = FontWeight.Bold, color = LocalCrew.current.ink)
            actions()
        }
        PullToRefreshBox(isRefreshing = refreshing, onRefresh = { refreshing = true }, modifier = Modifier.fillMaxSize()) {
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 24.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp), content = content)
        }
    }
}

/** A sheet with Cancel / Save; a thrown AppError is shown inside it. */
@Composable
fun EditorSheet(title: String, onDismiss: () -> Unit, saveLabel: String = "Save", onSave: (() -> Unit)?, content: @Composable ColumnScope.() -> Unit) {
    var error by remember { mutableStateOf<String?>(null) }
    val haptic = LocalHapticFeedback.current
    FullSheet(title, onDismiss, action = if (onSave == null) null else ({
        TextButton(onClick = {
            try { onSave(); haptic.performHapticFeedback(HapticFeedbackType.LongPress); onDismiss() }
            catch (e: Exception) { error = L(e.message ?: "Error") }
        }) { Text(L(saveLabel), fontWeight = FontWeight.Bold) }
    })) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp).imePadding(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            content()
            error?.let { Text(it, color = MaterialTheme.colorScheme.error, fontSize = 13.sp) }
        }
    }
}

@Composable
fun FullSheet(title: String, onDismiss: () -> Unit, action: (@Composable () -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) {
    // A dialog window may report no navigation bar inset, so take the activity's.
    val bars = WindowInsets.navigationBars
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Surface(Modifier.fillMaxSize(), color = LocalCrew.current.background) {
            Column(Modifier.windowInsetsPadding(WindowInsets.safeDrawing.union(bars))) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                    IconButton(onClick = onDismiss) { Icon(Icons.Filled.ArrowBack, L("Cancel")) }
                    Text(title, Modifier.weight(1f), fontSize = 18.sp, fontWeight = FontWeight.SemiBold, color = LocalCrew.current.ink)
                    action?.invoke()
                }
                content()
            }
        }
    }
}

@Composable
fun Footer(text: String) = Text(text, fontSize = 12.sp, color = LocalCrew.current.muted, modifier = Modifier.padding(horizontal = 8.dp))

@Composable
fun SectionHeader(title: String, addLabel: String? = null, onAdd: () -> Unit = {}) {
    Row(Modifier.fillMaxWidth().padding(start = 8.dp, top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f), fontSize = 20.sp, fontWeight = FontWeight.Bold, color = LocalCrew.current.ink)
        if (addLabel != null) IconButton(onClick = onAdd) { Icon(Icons.Filled.AddCircle, addLabel, tint = LocalCrew.current.blue, modifier = Modifier.size(28.dp)) }
    }
}

@Composable
fun Segmented(options: List<String>, selected: Int, modifier: Modifier = Modifier.fillMaxWidth(), enabled: Boolean = true, onSelect: (Int) -> Unit) {
    SingleChoiceSegmentedButtonRow(modifier) {
        options.forEachIndexed { i, label ->
            SegmentedButton(selected = i == selected, onClick = { onSelect(i) }, enabled = enabled,
                shape = SegmentedButtonDefaults.itemShape(i, options.size), icon = {}) { Text(label, maxLines = 1, fontSize = 13.sp) }
        }
    }
}

@Composable
fun SwitchRow(label: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f), color = LocalCrew.current.ink)
        Switch(checked, onChange, Modifier.semantics { contentDescription = label })
    }
}

@Composable
fun Stepper(label: String, value: String, canDecrease: Boolean, canIncrease: Boolean, onStep: (Int) -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f), color = LocalCrew.current.ink)
        IconButton(onClick = { onStep(-1) }, enabled = canDecrease) { Icon(Icons.Filled.Remove, LF("Decrease %@", label)) }
        Text(value, fontWeight = FontWeight.Bold, color = LocalCrew.current.blue)
        IconButton(onClick = { onStep(1) }, enabled = canIncrease) { Icon(Icons.Filled.Add, LF("Increase %@", label)) }
    }
}

/** Swipe left to delete; swipe right runs [leading] (pause / resume). Both are also accessibility actions. */
@Composable
fun SwipeRow(onDelete: () -> Unit, leading: Pair<String, () -> Unit>? = null, content: @Composable () -> Unit) {
    val delete by rememberUpdatedState(onDelete)
    val other by rememberUpdatedState(leading)
    val state = rememberSwipeToDismissBoxState(confirmValueChange = {
        if (it == SwipeToDismissBoxValue.EndToStart) delete()
        if (it == SwipeToDismissBoxValue.StartToEnd) other?.second?.invoke()
        false
    })
    val actions = buildList {
        add(CustomAccessibilityAction(L("Delete")) { delete(); true })
        leading?.let { (name, run) -> add(CustomAccessibilityAction(name) { run(); true }) }
    }
    SwipeToDismissBox(state, enableDismissFromStartToEnd = leading != null, modifier = Modifier.semantics { customActions = actions },
        backgroundContent = {
            val start = state.dismissDirection == SwipeToDismissBoxValue.StartToEnd
            val active = state.dismissDirection != SwipeToDismissBoxValue.Settled
            Box(Modifier.fillMaxSize().clip(RoundedCornerShape(16.dp))
                .background(if (!active) Color.Transparent else if (start) LocalCrew.current.blue else Color(0xFFD93025)).padding(horizontal = 16.dp),
                contentAlignment = if (start) Alignment.CenterStart else Alignment.CenterEnd) {
                if (active) { if (start) Text(leading?.first ?: "", color = Color.White) else Icon(Icons.Filled.Delete, L("Delete"), tint = Color.White) }
            }
        }) { content() }
}

/** Time left until [next] with a bar that runs down. */
@Composable
fun CountdownBar(next: Long?, minutes: Int, enabled: Boolean) {
    val now = rememberNow(1000)
    val muted = LocalCrew.current.muted
    if (!enabled || next == null) { Text(L("Paused"), fontSize = 12.sp, color = muted); return }
    val left = maxOf(0L, next - now) / 1000
    Text(if (left == 0L) L("Due now") else LF("%lldh %lldm %llds remaining", left / 3600, left % 3600 / 60, left % 60), fontSize = 12.sp, color = muted)
    LinearProgressIndicator(progress = { (left / (minutes * 60f)).coerceIn(0f, 1f) }, modifier = Modifier.fillMaxWidth().padding(top = 4.dp))
}

/** Date and time in [zone], edited with the Material pickers. */
@Composable
fun DateTimeField(label: String, value: LocalDateTime, showDate: Boolean = true, showTime: Boolean = true, onChange: (LocalDateTime) -> Unit) {
    var picking by remember { mutableStateOf("") }
    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f), color = LocalCrew.current.ink)
        if (showDate) OutlinedButton(onClick = { picking = "date" }) { Text(value.toLocalDate().toString()) }
        if (showTime) { Spacer(Modifier.width(6.dp)); OutlinedButton(onClick = { picking = "time" }) { Text("%02d:%02d".format(value.hour, value.minute)) } }
    }
    if (picking == "date") {
        val state = rememberDatePickerState(initialSelectedDateMillis = value.toLocalDate().atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
        DatePickerDialog(onDismissRequest = { picking = "" }, confirmButton = {
            TextButton(onClick = {
                state.selectedDateMillis?.let { onChange(LocalDateTime.of(Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate(), value.toLocalTime())) }
                picking = ""
            }) { Text(L("OK")) }
        }) { DatePicker(state) }
    }
    if (picking == "time") {
        val state = rememberTimePickerState(value.hour, value.minute, is24Hour = true)
        AlertDialog(onDismissRequest = { picking = "" }, confirmButton = {
            TextButton(onClick = { onChange(LocalDateTime.of(value.toLocalDate(), LocalTime.of(state.hour, state.minute))); picking = "" }) { Text(L("OK")) }
        }, dismissButton = { TextButton(onClick = { picking = "" }) { Text(L("Cancel")) } }, text = { TimeInput(state) })
    }
}

fun local(millis: Long, zone: String?): LocalDateTime = Instant.ofEpochMilli(millis).atZone(Fmt.zoneId(zone)).toLocalDateTime()
fun LocalDateTime.millis(zone: String?): Long = atZone(Fmt.zoneId(zone)).toInstant().toEpochMilli()

@Composable
private fun NumberMenu(value: Int, range: IntProgression, unit: String, onChange: (Int) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        OutlinedButton(onClick = { open = true }) { Text(LF(unit, value), fontSize = 18.sp) }
        DropdownMenu(open, { open = false }, Modifier.heightIn(max = 320.dp)) {
            range.forEach { DropdownMenuItem(text = { Text(LF(unit, it)) }, onClick = { onChange(it); open = false }) }
        }
    }
}

/** Hours and minutes, the iOS wheel picker's counterpart. Value in minutes. */
@Composable
fun DurationPicker(label: String, minutes: Int, maxHours: Int, onChange: (Int) -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f), color = LocalCrew.current.ink)
        NumberMenu(minutes / 60, 0..maxHours, "%lld h") { onChange(it * 60 + minutes % 60) }
        Spacer(Modifier.width(8.dp))
        NumberMenu(minutes % 60, 0..59, "%lld m") { onChange(minutes / 60 * 60 + it) }
    }
}

@Composable
fun ConfirmDialog(title: String, message: String?, confirm: String, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    AlertDialog(onDismissRequest = onDismiss, title = { Text(title) }, text = message?.let { { Text(it) } },
        confirmButton = { TextButton(onClick = { onConfirm(); onDismiss() }) { Text(confirm, color = MaterialTheme.colorScheme.error) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(L("Cancel")) } })
}

/** The time bar, drawn by the same code as the widgets. */
@Composable
fun StepBar(nodes: List<BarNode>, now: Long, silent: Set<Long>, modifier: Modifier = Modifier) {
    val tint = LocalCrew.current.ink.toArgb()
    val accent = LocalCrew.current.blue.toArgb()
    val spoken = nodes.joinToString { "${it.time} ${it.label}" }
    androidx.compose.foundation.Canvas(modifier.fillMaxWidth().height(CardRenderer.stepBarHeight(nodes, 17f, 13f, 4f).dp).semantics { contentDescription = spoken }) {
        drawIntoCanvas {
            val c = it.nativeCanvas
            c.save()
            c.scale(density, density)
            CardRenderer.stepBar(c, 0f, 0f, size.width / density, nodes, now, silent, tint, accent)
            c.restore()
        }
    }
}

@Composable
fun Tappable(onClick: () -> Unit, modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) =
    Row(modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(onClick = onClick).heightIn(min = 48.dp).padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically, content = content)

fun today(): LocalDate = LocalDate.now(ZoneId.systemDefault())

/** Hotel name that opens a map app when tapped. */
@Composable
fun HotelLine(hotel: String, code: String) {
    val context = LocalContext.current
    val c = LocalCrew.current
    val query = listOf(hotel, Airports.city(code) ?: code).joinToString(", ")
    Row(Modifier.heightIn(min = 48.dp).clip(RoundedCornerShape(8.dp)).clickable(onClickLabel = L("Opens in Maps")) {
        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("geo:" + (Airports.point(code)?.let { "${it.first},${it.second}" } ?: "0,0") + "?q=" + Uri.encode(query)))) }
    }, verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Filled.Map, null, tint = c.blue, modifier = Modifier.size(16.dp))
        Spacer(Modifier.width(6.dp))
        Text(hotel, fontSize = 13.sp, color = c.blue)
    }
}
