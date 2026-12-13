package com.addvalue.crewclock

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import org.json.JSONObject
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit

/**
 * Sign in to the KE iFlight Crew Web Portal in an in-app web view. After sign-in the app reads this month and next
 * month from the portal's own JSON calls, fetches each flight's crew list and keeps everything on the device.
 * Passwords are typed into the portal only; crew phone numbers are not stored.
 */
class IFlightPortal(context: Context, private val store: AppStore) {
    var log by mutableStateOf(listOf<String>())
        private set
    var status by mutableStateOf("")
        private set
    var syncing by mutableStateOf(false)
        private set
    var failed by mutableStateOf(false)
        private set
    var activeOffset by mutableStateOf<Int?>(null)
        private set

    private val scope = MainScope()
    private var headers = JSONObject()
    private var autoSynced = false
    private var requests = 0
    private val pending = HashMap<Int, CompletableDeferred<Pair<Int, String>>>()

    /** Records the portal's own request headers (session token) so the app can make the same calls. */
    private val hook = """
        (function(){
          if (window.__crewHook) return; window.__crewHook = true;
          const h = XMLHttpRequest.prototype.setRequestHeader, s = XMLHttpRequest.prototype.send;
          XMLHttpRequest.prototype.setRequestHeader = function(k,v){ (this.__h = this.__h || {})[k] = String(v); return h.apply(this, arguments); };
          XMLHttpRequest.prototype.send = function(b){
            if (this.__h && this.__h['_token_']) { try { crewBridge.headers(JSON.stringify(this.__h)); } catch(e) {} }
            return s.apply(this, arguments);
          };
        })();
    """.trimIndent()

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    val webView: WebView = WebView(context).apply {
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.useWideViewPort = true
        settings.loadWithOverviewMode = true
        settings.builtInZoomControls = true
        settings.displayZoomControls = false
        settings.allowFileAccess = false
        settings.allowContentAccess = false
        CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
        addJavascriptInterface(Bridge(), "crewBridge")
        val documentStart = WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)
        if (documentStart) WebViewCompat.addDocumentStartJavaScript(this, hook, setOf("https://$HOST"))
        webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView, url: String) {
                if (!documentStart && onPortal()) view.evaluateJavascript(hook, null)
            }
            // Okta Verify is launched by its own scheme or an app link.
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                val url = request.url
                val scheme = url.scheme?.lowercase() ?: ""
                if (scheme !in listOf("http", "https", "about", "blob", "data")) { openExternal(url); return true }
                val text = url.toString().lowercase()
                if (Build.VERSION.SDK_INT >= 30 && (text.contains("okta-verify") || text.contains("oktaverify") || text.contains("launch-authenticator"))) {
                    return runCatching {
                        view.context.startActivity(Intent(Intent.ACTION_VIEW, url).addCategory(Intent.CATEGORY_BROWSABLE)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REQUIRE_NON_BROWSER))
                    }.isSuccess
                }
                return false
            }
        }
        loadUrl(PORTAL)
    }

    private fun openExternal(url: Uri) {
        note("open external: ${url.scheme}")
        runCatching {
            val intent = if (url.scheme == "intent") Intent.parseUri(url.toString(), Intent.URI_INTENT_SCHEME).also { it.component = null; it.selector = null }
            else Intent(Intent.ACTION_VIEW, url)
            intent.addCategory(Intent.CATEGORY_BROWSABLE).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            webView.context.startActivity(intent)
        }
    }

    private fun onPortal() = webView.url?.let { Uri.parse(it) }?.let { it.scheme == "https" && it.host == HOST } == true

    private inner class Bridge {
        @JavascriptInterface
        fun headers(json: String) {
            webView.post {
                if (!onPortal()) return@post
                val next = runCatching { JSONObject(json) }.getOrNull() ?: return@post
                if (!next.has("Content-Type")) next.put("Content-Type", "application/json;charset=utf-8")
                headers = next
                if (!autoSynced) { autoSynced = true; sync(listOf(0, 1)) }
            }
        }

        @JavascriptInterface
        fun result(id: Int, status: Int, body: String) {
            webView.post { pending.remove(id)?.complete(status to body) }
        }
    }

    private suspend fun post(path: String, body: JSONObject): JSONObject {
        // The token never leaves the portal's own origin.
        if (!onPortal()) throw AppError("Sign in first")
        val id = ++requests
        val result = CompletableDeferred<Pair<Int, String>>()
        pending[id] = result
        val url = JSONObject.quote("https://$HOST/iflight-cwp/web/$path")
        webView.evaluateJavascript(
            "fetch($url,{method:'POST',headers:$headers,body:${JSONObject.quote(body.toString())},credentials:'same-origin'})" +
                ".then(r=>r.text().then(t=>crewBridge.result($id,r.status,t))).catch(e=>crewBridge.result($id,0,String(e)));", null)
        val (code, text) = withTimeout(60_000) { result.await() }
        if (code != 200) throw AppError("$path $code")
        return JSONObject(text)
    }

    private fun note(text: String) {
        log = (listOf("${Fmt.time(System.currentTimeMillis(), store.deviceZone)} $text") + log).take(50)
    }

    private fun monthStart(offset: Int): LocalDate = YearMonth.now(IFlightStore.seoul).plusMonths(offset.toLong()).atDay(1)

    fun monthName(offset: Int, withYear: Boolean): String =
        monthStart(offset).format(DateTimeFormatter.ofPattern(if (Lang.isKo) (if (withYear) "yy년 M월" else "M월") else (if (withYear) "MMM yy" else "MMM"), Lang.locale))

    /** The portal's history starts in September 2024; next month is the latest roster. */
    val monthOffsets: List<Int>
        get() = (-maxOf(1, ChronoUnit.MONTHS.between(LocalDate.of(2024, 9, 1), monthStart(0)).toInt())..1).toList()

    private fun key(date: LocalDate) = date.toString().take(7)

    /** A finished month counts once it came through with crew; this and next month once anything is stored. */
    fun isSaved(offset: Int): Boolean {
        val month = key(monthStart(offset))
        val cache = IFlightStore.cache
        if (offset < 0) return month in cache.pastMonths
        return month in cache.fetched || cache.duties.any { it.day.startsWith(month) }
    }

    fun noteAlreadySaved(offset: Int) {
        failed = false
        status = LF("%@ already saved", monthName(offset, true))
    }

    /** offsets: 0 = this month, 1 = next month, negative = past months. */
    fun sync(offsets: List<Int>) {
        if (syncing) return
        if (!headers.has("_token_")) { status = "Sign in first"; return }
        syncing = true; failed = false; activeOffset = offsets.firstOrNull()
        scope.launch {
            try {
                download(offsets)
            } catch (e: Exception) {
                failed = true
                status = LF("Sync failed: %@", e.message ?: "")
                note(status)
            } finally {
                syncing = false; activeOffset = null
            }
        }
    }

    private suspend fun download(offsets: List<Int>) {
        val duties = LinkedHashMap<String, IFlightDuty>()
        val ranges = mutableListOf<Pair<String, String>>()
        val hotels = HashMap<String, String>()
        for (offset in offsets) {
            val start = monthStart(offset)
            val end = start.plusMonths(1).minusDays(1)
            status = LF("Schedule %@…", monthName(offset, true))
            val json = post("getMySchedule", JSONObject()
                .put("fromDate", "${start}T00:00:00.0").put("toDate", "${end}T00:00:00.0")
                .put("timeModeData", JSONObject().put("currentTimeMode", "UTC").put("toTimeMode", "LOCAL"))
                .put("isPublished", true).put("baseStation", JSONObject.NULL)
                .put("previousPeriodSelector", false).put("nextPeriodSelector", false).put("sltMode", true))
            val range = start.toString() to end.toString()
            fun inRange(day: String) = day >= range.first && day <= range.second
            ranges.add(range)
            IFlightStore.parseHotels(json).forEach { (k, v) -> hotels.putIfAbsent(k, v) }
            IFlightStore.joiningSplitLegs(IFlightStore.parseSchedule(json))
                .filter { inRange(it.day) || it.arrivalDay?.let(::inRange) == true }
                .forEach { duties.putIfAbsent(it.id, it) }
        }
        val list = duties.values.sortedBy { it.day }.toMutableList()
        val cache = IFlightStore.cache
        val old = cache.duties.associateBy { it.id }
        val today = LocalDate.now(IFlightStore.seoul).toString()
        val flights = list.indices.filter { list[it].isFlight }
        var missing = 0
        flights.forEachIndexed { n, i ->
            val saved = old[list[i].id]?.crew
            // A past flight's crew is final: keep what is saved.
            if (list[i].day < today && !saved.isNullOrEmpty()) { list[i] = list[i].copy(crew = saved); return@forEachIndexed }
            status = LF("Crew %d/%d %@", n + 1, flights.size, list[i].code)
            val json = runCatching { post("getCrewListAndCrewContact", JSONObject().put("flightLegInfoId", list[i].legId).put("crewAllocationId", list[i].allocationId)) }.getOrNull()
            if (json != null) list[i] = list[i].copy(crew = IFlightStore.parseCrew(json)) else missing++
        }
        // Keep crew already saved: past flights often return none on a later sync.
        for (i in list.indices) if (list[i].crew.isEmpty()) old[list[i].id]?.crew?.takeIf { it.isNotEmpty() }?.let { list[i] = list[i].copy(crew = it) }
        val ids = list.map { it.id }.toSet()
        val kept = cache.duties.filter { d -> d.id !in ids && (ranges.none { d.day >= it.first && d.day <= it.second } || (d.day < today && d.crew.isNotEmpty())) }
        val past = cache.pastMonths.toMutableSet()
        if (missing == 0) ranges.filter { it.second < today }.forEach { past.add(it.first.take(7)) }
        val replaced = ranges.map { it.first.take(7) }.toSet()
        val keptHotels = cache.hotels.filterKeys { it.takeLast(10).take(7) !in replaced }
        IFlightStore.save(IFlightCache((kept + list).sortedBy { it.day }, System.currentTimeMillis(), past.sorted(),
            (cache.fetched + replaced).distinct().sorted(), keptHotels + hotels))
        store.importIFlight(list)
        val names = offsets.joinToString(", ") { monthName(it, false) }
        status = LF("Saved %@: %d flights", names, flights.size) + if (missing == 0) "" else LF(" · crew missing %d", missing)
        note(status)
        CookieManager.getInstance().flush()
    }

    /** Deletes the saved schedule and crew cache and the portal's sign-in data. */
    fun eraseAll() {
        IFlightStore.erase()
        signOut()
        webView.clearCache(true)
        headers = JSONObject()
        autoSynced = false
        log = emptyList()
        status = "Saved iFlight data deleted"
        store.iflightRevision++
        webView.loadUrl(PORTAL)
    }

    fun close() {
        scope.cancel()
        webView.destroy()
    }

    companion object {
        const val HOST = "iflightke.ibsplc.aero"
        const val PORTAL = "https://$HOST/iflight-cwp/web/getMainPage"

        fun signOut() {
            runCatching {
                CookieManager.getInstance().removeAllCookies(null)
                WebStorage.getInstance().deleteAllData()
            }
        }
    }
}

private fun isPast(d: IFlightDuty) = d.day < LocalDate.now(IFlightStore.seoul).toString()

@Composable
private fun DutyCard(store: AppStore, duty: IFlightDuty, ownID: String?, history: Map<String, CrewPerson>, past: Boolean, searching: Boolean) {
    val c = LocalCrew.current
    var expanded by remember(duty.id) { mutableStateOf(false) }
    var openCrew by remember(duty.id) { mutableStateOf<String?>(null) }
    val showsCrew = !past || expanded || searching
    val me = duty.crew.firstOrNull { it.crewId == ownID }
    CrewCard(Modifier.alpha(if (past) 0.75f else 1f)) {
        Column(if (past && !searching) Modifier.fillMaxWidth().clickable(onClickLabel = L(if (expanded) "Hide crew" else "Show crew")) { expanded = !expanded } else Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(duty.code, fontSize = 20.sp, fontWeight = FontWeight.Bold, color = c.ink)
                me?.let {
                    Text(if (it.workType != "FLY") L("Positioning") else it.pic.ifEmpty { it.rank },
                        Modifier.clip(RoundedCornerShape(6.dp)).background(c.blueSoft).padding(horizontal = 7.dp, vertical = 3.dp),
                        fontSize = 12.sp, fontWeight = FontWeight.Bold, color = c.blue)
                }
                Spacer(Modifier.weight(1f))
                Text(Fmt.date(duty.day)?.format(DateTimeFormatter.ofPattern(if (Lang.isKo) "M월 d일 (E)" else "EEE, MMM d", Lang.locale)) ?: duty.day,
                    fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = c.blue)
                if (past && !searching) Icon(if (expanded) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null, tint = c.muted)
            }
            if (duty.text.isNotEmpty()) {
                val leg = duty.legTimes
                val route = if (leg == null) duty.text else {
                    val days = store.arrivalDayOffset(duty)
                    "${listOfNotNull(leg.from, leg.departs).joinToString(" ")} → ${listOfNotNull(leg.to, leg.arrives).joinToString(" ")}" +
                        if (days == 0) "" else if (days > 0) " +$days" else " $days"
                }
                Text(route, fontWeight = FontWeight.SemiBold, color = c.ink)
            }
            val details = listOf(if (duty.reportTime.isEmpty()) "" else LF("Show-Up %@", duty.reportTime), duty.aircraft, duty.route).filter { it.isNotEmpty() }
            if (details.isNotEmpty()) Text(details.joinToString(" · "), fontSize = 12.sp, color = c.muted)
        }
        if (showsCrew) {
            HorizontalDivider(Modifier.padding(vertical = 8.dp))
            if (duty.crew.isEmpty()) Text(L("No crew list saved"), fontSize = 14.sp, color = c.muted)
            listOf(true, false).forEach { operating ->
                val list = duty.crew.filter { (it.workType == "FLY") == operating }.byPosition()
                if (list.isNotEmpty()) {
                    if (!operating) Text(L("Positioning"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = c.muted, modifier = Modifier.padding(top = 8.dp))
                    list.forEach { m -> CrewRow(m, history[m.crewId], duty, openCrew == m.crewId) { openCrew = if (openCrew == m.crewId) null else m.crewId } }
                }
            }
        }
    }
}

@Composable
fun IFlightSheet(store: AppStore, onDismiss: () -> Unit) {
    val c = LocalCrew.current
    val context = LocalContext.current
    val portal = remember { IFlightPortal(context, store) }
    DisposableEffect(Unit) { onDispose { portal.close() } }
    store.iflightRevision
    val cache = IFlightStore.cache
    var mode by remember { mutableIntStateOf(if (cache.syncedAt == null) 0 else 1) }
    var search by remember { mutableStateOf("") }
    var erasing by remember { mutableStateOf(false) }
    val all = cache.duties.filter { it.isFlight }

    FullSheet(L("iFlight crew sync"), onDismiss) {
        BackHandler { if (mode == 0 && portal.webView.canGoBack()) portal.webView.goBack() else onDismiss() }
        Segmented(listOf(L("Sign in"), LF("Flights (%lld)", all.size)), mode, Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp)) { mode = it }
        if (mode == 0) {
            AndroidView(factory = { portal.webView.also { v -> (v.parent as? android.view.ViewGroup)?.removeView(v) } }, modifier = Modifier.weight(1f).fillMaxWidth())
            if (portal.status.isNotEmpty()) Text(L(portal.status), Modifier.padding(horizontal = 16.dp), fontSize = 12.sp, maxLines = 2,
                color = if (portal.failed) Orange else c.muted)
            val scroll = rememberScrollState(Int.MAX_VALUE)
            Row(Modifier.horizontalScroll(scroll).padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                val months = portal.monthOffsets
                months.forEach { offset ->
                    val saved = portal.isSaved(offset)
                    val finished = saved && offset < 0
                    val current = offset == 0
                    val january = java.time.YearMonth.now(IFlightStore.seoul).plusMonths(offset.toLong()).monthValue == 1
                    val description = "${portal.monthName(offset, true)}, ${L(if (saved) "Saved" else "Not downloaded")}"
                    FilterChip(selected = current || saved, enabled = !portal.syncing,
                        onClick = { if (finished) portal.noteAlreadySaved(offset) else portal.sync(listOf(offset)) },
                        modifier = Modifier.semantics { contentDescription = description },
                        label = { Text(portal.monthName(offset, january || offset == months.first()), fontWeight = if (current) FontWeight.Bold else FontWeight.Normal) },
                        leadingIcon = {
                            if (portal.activeOffset == offset) CircularProgressIndicator(Modifier.size(14.dp), strokeWidth = 2.dp)
                            else Icon(if (finished) Icons.Filled.Check else if (saved) Icons.Filled.Refresh else Icons.Filled.ArrowDownward, null, Modifier.size(14.dp))
                        })
                }
            }
        } else {
            OutlinedTextField(search, { search = it }, Modifier.fillMaxWidth().padding(horizontal = 16.dp), singleLine = true,
                placeholder = { Text(L("Flight, airport or crew")) }, leadingIcon = { Icon(Icons.Filled.Search, null) },
                trailingIcon = { if (search.isNotEmpty()) IconButton(onClick = { search = "" }) { Icon(Icons.Filled.Close, L("Clear")) } })
            val q = search.trim().uppercase()
            val matches = all.filter { d ->
                q.isEmpty() || d.code.uppercase().contains(q) || d.departure.contains(q) || d.arrival.contains(q) ||
                    d.crew.any { it.name.uppercase().contains(q) || it.crewId.contains(q) }
            }
            val own = remember(cache) { CrewHistory.ownID(cache.duties) }
            val history = remember(cache) { CrewHistory.people(cache.duties) }
            LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                item {
                    cache.syncedAt?.let { Text(LF("Saved %@ · offline ready", Fmt.stamp(it, store.deviceZone)), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = c.muted) }
                    if (portal.status.isNotEmpty()) Text(L(portal.status), fontSize = 12.sp, color = if (portal.failed) Orange else c.muted)
                }
                if (matches.isEmpty()) item { CrewCard { Text(L(if (cache.syncedAt == null) "Sign in once to download this month and next month." else "No flights"), color = c.muted) } }
                listOf(false, true).forEach { past ->
                    val group = matches.filter { isPast(it) == past }.let { list -> if (past) list.sortedByDescending { it.day } else list.sortedBy { it.day } }
                    if (group.isNotEmpty()) {
                        item(key = "header$past") { Text("${L(if (past) "Past flights" else "Upcoming flights")} ${group.size}", fontWeight = FontWeight.Bold, color = if (past) c.muted else c.blue) }
                        items(group, key = { it.id }) { DutyCard(store, it, own, history, past, q.isNotEmpty()) }
                    }
                }
                item {
                    OutlinedButton(onClick = { erasing = true }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                        Icon(Icons.Filled.Delete, null); Spacer(Modifier.width(8.dp)); Text(L("Delete saved iFlight data and sign out"))
                    }
                }
                if (portal.log.isNotEmpty()) item {
                    CrewCard { SectionLabel(L("Log")); portal.log.forEach { Text(it, fontSize = 12.sp, fontFamily = FontFamily.Monospace, color = c.muted) } }
                }
            }
        }
    }
    if (erasing) ConfirmDialog(L("Delete saved iFlight data?"), L("Removes the saved schedule and crew lists and signs you out of the portal. Flights already in your roster stay."),
        L("Delete and sign out"), { erasing = false }) { portal.eraseAll() }
}
