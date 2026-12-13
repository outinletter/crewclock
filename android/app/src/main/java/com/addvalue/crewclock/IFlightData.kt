package com.addvalue.crewclock

import android.content.Context
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.json.JSONObject
import java.io.File
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Schedule and crew saved by the iFlight sync (on this device only; crew phone numbers are not stored). */
@Serializable
data class IFlightCrew(val name: String, val crewId: String, val rank: String, val pic: String, val workType: String, val role: String, val localName: String? = null) {
    val operating get() = workType.isEmpty() || workType == "FLY"
}

/** P1, P2, then F1, F2, then everyone else; positioning crew after the operating crew. */
fun List<IFlightCrew>.byPosition() = sortedWith(compareBy<IFlightCrew> { if (it.operating) 0 else 1 }
    .thenBy { if (it.pic.startsWith("P")) 0 else if (it.pic.startsWith("F")) 1 else 2 }.thenBy { it.pic })

@Serializable
data class IFlightDuty(
    /** yyyy-MM-dd of the portal's (Seoul) day. */
    val day: String,
    val code: String, val itemType: String, val text: String, val departure: String, val arrival: String,
    val reportTime: String, val pairingCode: String, val route: String, val aircraft: String, val workType: String,
    val legId: Int, val allocationId: Int, val crew: List<IFlightCrew> = emptyList(), val arrivalDay: String? = null,
) {
    val id get() = "$legId-$allocationId"
    val isFlight get() = itemType == "FLT"

    data class Leg(val from: String, val departs: String?, val to: String, val arrives: String?)

    /** "ICN 22:41 - YVR 15:57"; either time may be missing. */
    val legTimes: Leg?
        get() {
            val g = Regex("([A-Z]{3})\\s+(?:(\\d{1,2}:\\d{2}))?\\s*-\\s*([A-Z]{3})(?:\\s+(\\d{1,2}:\\d{2}))?").find(text)?.groupValues ?: return null
            return Leg(g[1], g[2].ifEmpty { null }, g[3], g[4].ifEmpty { null })
        }
}

@Serializable
data class IFlightCache(
    val duties: List<IFlightDuty> = emptyList(),
    val syncedAt: Long? = null,
    val pastMonths: List<String> = emptyList(),
    val fetched: List<String> = emptyList(),
    /** Layover hotel names by "station|yyyy-MM-dd". */
    val hotels: Map<String, String> = emptyMap(),
)

object IFlightStore {
    val seoul: ZoneId = ZoneId.of("Asia/Seoul")
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    private var file: File? = null
    var cache = IFlightCache()
        private set

    fun load(context: Context) {
        file = File(context.filesDir, "iflight-cache.json")
        cache = runCatching { json.decodeFromString<IFlightCache>(file!!.readText()) }.getOrDefault(IFlightCache())
    }

    fun save(next: IFlightCache) {
        cache = next
        runCatching { file?.writeText(json.encodeToString(IFlightCache.serializer(), next)) }
    }

    fun erase() { cache = IFlightCache(); runCatching { file?.delete() } }

    fun savedDuty(f: Flight): IFlightDuty? = cache.duties.firstOrNull { matches(it, f) }

    private fun matches(d: IFlightDuty, f: Flight): Boolean {
        if (!d.isFlight || d.code.replace(" ", "") != f.number.replace(" ", "")) return false
        val day = Fmt.date(d.day)?.atStartOfDay(seoul)?.toInstant()?.toEpochMilli() ?: return false
        return Math.abs(day - f.departure) < 36 * 3_600_000L
    }

    fun savedCrew(f: Flight) = savedDuty(f)?.crew ?: emptyList()

    /** Aircraft type shown as 789 / 781 (78P is the 787-9, 787-10 is 781). */
    fun savedAircraft(f: Flight): String? {
        val raw = cache.duties.firstOrNull { it.aircraft.isNotEmpty() && matches(it, f) }?.aircraft?.uppercase() ?: return null
        return when (raw) { "78P", "787-9", "7879" -> "789"; "787-10", "78710", "78X" -> "781"; else -> raw }
    }

    // MARK: Portal JSON

    private val portalDay = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.US)

    private fun activities(json: JSONObject, use: (LocalDate, JSONObject) -> Unit) {
        val days = json.optJSONObject("rcData")?.optJSONObject("calendarData") ?: return
        for (key in days.keys()) {
            val day = runCatching { LocalDate.parse(key, portalDay) }.getOrNull() ?: continue
            val list = days.optJSONObject(key)?.optJSONArray("activities") ?: continue
            for (i in 0 until list.length()) list.optJSONObject(i)?.let { use(day, it) }
        }
    }

    private fun JSONObject.text(key: String) = if (isNull(key)) "" else optString(key)

    fun parseSchedule(json: JSONObject): List<IFlightDuty> {
        val out = mutableListOf<IFlightDuty>()
        activities(json) { day, a ->
            val leg = a.text("flightOrAcyId").toDoubleOrNull()?.toInt() ?: return@activities
            val alloc = a.text("crewAllocationId").toDoubleOrNull()?.toInt() ?: return@activities
            out.add(IFlightDuty(day.toString(), a.text("type").ifEmpty { a.text("activityCode").ifEmpty { "?" } }, a.text("itemType"), a.text("text").trim(),
                a.text("departureStation"), a.text("arrivalStation"), a.text("reportTime"), a.text("pairingCode"), a.text("pairingRoute"),
                a.text("pairingAircraftSubTypes"), a.text("workType"), leg, alloc))
        }
        return out
    }

    fun parseHotels(json: JSONObject): Map<String, String> {
        val out = HashMap<String, String>()
        activities(json) { day, a ->
            val name = a.text("hotelName").trim()
            val station = a.text("text").trim().take(3)
            if (name.isNotEmpty() && station.length == 3) out["$station|$day"] = name
        }
        return out
    }

    fun parseCrew(json: JSONObject): List<IFlightCrew> {
        val list = json.optJSONArray("cwpCrewDetailsDTOList") ?: return emptyList()
        return (0 until list.length()).mapNotNull { list.optJSONObject(it) }.map { c ->
            val local = c.keys().asSequence().mapNotNull { c.opt(it) as? String }.firstOrNull { v -> v.any { it.code in 0xAC00..0xD7A3 } }
            val roles = c.optJSONArray("crewRole")
            IFlightCrew("${c.text("lastName")} ${c.text("firstName")}", c.text("crewIdentifier"), c.text("overridenRank").ifEmpty { c.text("rankCode") },
                c.text("picCode"), c.text("workType"), if (roles == null) "" else (0 until roles.length()).joinToString(",") { roles.optString(it) }, local?.trim())
        }
    }

    /** A flight crossing midnight comes as a departure-only and an arrival-only entry: join them. */
    fun joiningSplitLegs(list: List<IFlightDuty>): List<IFlightDuty> {
        val out = mutableListOf<IFlightDuty>()
        val index = HashMap<String, Int>()
        for (duty in list.sortedBy { it.day }) {
            val key = if (duty.isFlight) "${duty.legId}|${duty.code}" else "${duty.id}|${duty.day}"
            val i = index[key]
            if (i == null) { index[key] = out.size; out.add(duty); continue }
            if (!duty.isFlight) continue
            val a = out[i].legTimes ?: continue
            val b = duty.legTimes ?: continue
            val departure = if (a.departs != null) out[i] else duty
            val departs = a.departs ?: b.departs ?: continue
            val arrives = a.arrives ?: b.arrives ?: continue
            out[i] = departure.copy(text = "${a.from} $departs - ${a.to} $arrives", arrivalDay = maxOf(out[i].day, duty.day))
        }
        return out
    }
}

// MARK: Crew history

data class CrewPerson(val id: String, var name: String, var rank: String, val flown: MutableList<IFlightDuty> = mutableListOf(),
                      val ahead: MutableList<IFlightDuty> = mutableListOf(), var place: Int = 0) {
    /** Flown flights grouped by trip (a round trip counts once), newest trip first. */
    val trips: List<List<IFlightDuty>>
        get() {
            val groups = LinkedHashMap<String, MutableList<IFlightDuty>>()
            flown.forEach { groups.getOrPut(CrewHistory.tripKey(it)) { mutableListOf() }.add(0, it) }
            return groups.values.toList()
        }
    fun tripsThisYear() = LocalDate.now(IFlightStore.seoul).year.toString().let { year -> trips.count { it[0].day.startsWith(year) } }
    fun tripsBefore(current: IFlightDuty?): Int {
        if (current == null) return trips.size
        val own = CrewHistory.tripKey(current)
        return trips.count { CrewHistory.tripKey(it[0]) != own && CrewHistory.isBefore(it[0], current) }
    }
    fun next(after: IFlightDuty?) = if (after == null) ahead.firstOrNull() else ahead.firstOrNull { it.id != after.id && CrewHistory.isBefore(after, it) }
}

object CrewHistory {
    fun tripKey(d: IFlightDuty) = d.pairingCode.ifEmpty { d.id }

    private fun time(d: IFlightDuty): Int {
        val t = (d.legTimes?.departs ?: "").split(":").mapNotNull { it.toIntOrNull() }
        return if (t.size == 2) t[0] * 60 + t[1] else 0
    }

    val order = compareBy<IFlightDuty> { it.day }.thenBy { time(it) }
    fun isBefore(a: IFlightDuty, b: IFlightDuty) = order.compare(a, b) < 0

    /** The user is the one on (nearly) every saved crew list. */
    fun ownID(duties: List<IFlightDuty>): String? {
        val lists = duties.filter { it.isFlight && it.crew.isNotEmpty() }
        val count = HashMap<String, Int>()
        lists.forEach { d -> d.crew.map { it.crewId }.toSet().filter { it.isNotEmpty() }.forEach { count.merge(it, 1, Int::plus) } }
        val top = count.maxByOrNull { it.value } ?: return null
        return if (top.value >= 3 && top.value * 10 >= lists.size * 8) top.key else null
    }

    fun people(duties: List<IFlightDuty>): Map<String, CrewPerson> {
        val own = ownID(duties)
        val today = LocalDate.now(IFlightStore.seoul).toString()
        val out = LinkedHashMap<String, CrewPerson>()
        for (d in duties.sortedWith(order).filter { it.isFlight }) {
            val seen = HashSet<String>()
            for (m in d.crew) {
                if (m.crewId.isEmpty() || m.crewId == own || !seen.add(m.crewId)) continue
                val p = out.getOrPut(m.crewId) { CrewPerson(m.crewId, m.name, m.rank) }
                p.name = m.name; p.rank = m.rank
                if (d.day >= today) p.ahead.add(d) else p.flown.add(0, d)
            }
        }
        out.values.sortedWith(compareByDescending<CrewPerson> { it.trips.size }.thenByDescending { it.flown.firstOrNull()?.day ?: "" }.thenBy { it.name })
            .forEachIndexed { i, p -> if (p.flown.isNotEmpty()) p.place = i + 1 }
        return out
    }

    fun tripCodes(legs: List<IFlightDuty>): String {
        val codes = legs.map { it.code.replace(" ", "") }
        val airline = codes.firstOrNull()?.take(2) ?: return ""
        return (listOf(codes[0]) + codes.drop(1).map { if (it.startsWith(airline)) it.drop(2) else it }).joinToString("·")
    }

    fun tripRoute(legs: List<IFlightDuty>): String {
        legs.firstOrNull()?.route?.takeIf { it.isNotEmpty() }?.let { return it }
        val stations = legs.mapNotNull { it.legTimes }
        return (listOfNotNull(stations.firstOrNull()?.from) + stations.map { it.to }).joinToString("-")
    }

    /** "11/20", with the year for other years. */
    fun shortDay(day: String): String {
        val d = Fmt.date(day) ?: return day
        val md = "${d.monthValue}/${d.dayOfMonth}"
        return if (d.year == LocalDate.now(IFlightStore.seoul).year) md else "${d.year % 100}.$md"
    }
}
