package com.addvalue.crewclock

import kotlinx.serialization.Serializable

/** Instants are epoch milliseconds; zones are IANA identifiers, as on iOS. */
@Serializable
data class Flight(val id: String, val number: String, val from: String, val to: String, val departure: Long, val arrival: Long? = null,
                  val departureZone: String? = null, val arrivalZone: String? = null)

@Serializable
enum class AlarmKind { flight, personal, timer, rest }

@Serializable
data class AlarmRecord(
    val id: String, val label: String, val time: Long, val kind: AlarmKind,
    val armed: Boolean = true, val dismissed: Boolean = false, val flightID: String? = null,
    val durationMinutes: Int? = null, val zone: String? = null,
) {
    val active get() = armed && !dismissed
}

@Serializable
data class IntervalReminder(
    val id: String, val label: String, val minutes: Int, val enabled: Boolean, val anchor: Long,
    /** Minutes of work time after Stop before the next interval starts counting. */
    val workMinutes: Int = 0,
    /** Total times the reminder rings before it turns itself off. 0 = unlimited. */
    val repeatCount: Int = 0,
    val firedCount: Int = 0,
) {
    fun next(now: Long = System.currentTimeMillis()): Long {
        val step = minutes * 60_000L
        return anchor + (maxOf(0L, now - anchor) / step + 1) * step
    }
}

@Serializable
data class Preset(val id: String, val label: String, val minutes: Int, val enabled: Boolean = true)

@Serializable
data class PrepTask(val id: String, val label: String, val checkedAt: Long? = null)

@Serializable
data class Duty(val date: String, val label: String, val category: String) {
    /** Short roster code for the calendar cell: DO, RES, SBY, LO, ATC... */
    val code: String
        get() = when (val word = label.uppercase().split(Regex("[ \\-–/:]")).firstOrNull { it.isNotEmpty() } ?: label.uppercase()) {
            "RESERVE" -> "RES"
            "STANDBY" -> "SBY"
            "LAYOVER" -> "LO"
            "TRAINING" -> "TRN"
            else -> {
                var letters = word.dropWhile { it.isDigit() }
                if (letters.length > 6 && letters.startsWith("COM")) letters = letters.drop(3)
                if (letters.length <= 6) letters else letters.take(4)
            }
        }
}

@Serializable
data class ManualRest(val start: Long, val end: Long)

@Serializable
data class RestConfig(
    val periods: Int = 2, val after: Int = 30, val before: Int = 60, val mine: Int = 0, val delay: Int = 0,
    val all: Boolean = false, val service: Int = 0, val group: String = "", val manual: List<ManualRest>? = null,
)

enum class PresetGroup(val title: String, val defaults: List<Preset>) {
    base("Home-base international", listOf(Preset("b1", "Prepare for Duty", 270), Preset("b2", "Depart for Airport", 240), Preset("b3", "Boarding time", 40))),
    dom("Home-base domestic", listOf(Preset("d1", "Prepare for Duty", 210), Preset("d2", "Depart for Airport", 210), Preset("d3", "Boarding time", 30))),
    intl("Overseas", listOf(Preset("i1", "Wake Up (Overseas)", 180), Preset("i2", "Hotel Checkout", 120), Preset("i3", "Boarding time", 40))),
}

@Serializable
data class AppSettings(
    val language: String = "ko",
    val appearance: String = "System",
    val liveActivity: Boolean = false,
    val baseApt: String = "ICN",
    val domesticBaseApt: String = "GMP",
    val presets: Map<String, List<Preset>> = emptyMap(),
    val airportZones: Map<String, String> = emptyMap(),
    val restPlans: Map<String, RestConfig> = emptyMap(),
    val displayUTC: Boolean = false,
    /** Minutes before departure that duty starts; 0 hides the show-up time. */
    val reportMinutes: Int = 0,
    /** "" = system alarm sound, "beep" = CrewClock beep. */
    val sound: String = "",
) {
    fun presetList(group: PresetGroup) =
        (presets[group.name] ?: group.defaults).sortedWith(compareByDescending<Preset> { it.minutes }.thenBy { it.id })

    fun codes(domestic: Boolean): List<String> {
        val list = (if (domestic) domesticBaseApt else baseApt).uppercase().split(Regex("[,; \\n\\t]")).filter { it.isNotEmpty() }.distinct()
        return list.ifEmpty { listOf(if (domestic) "GMP" else "ICN") }
    }
}

@Serializable
data class DocumentItem(val id: String, val name: String, val expiry: Long) {
    val daysLeft get() = Math.ceil((expiry - System.currentTimeMillis()) / 86_400_000.0).toInt()
}

@Serializable
data class PersistedState(
    val flights: List<Flight> = emptyList(),
    val alarms: List<AlarmRecord> = emptyList(),
    val duties: List<Duty> = emptyList(),
    val settings: AppSettings = AppSettings(),
    val briefings: Map<String, List<PrepTask>> = emptyMap(),
    val documents: List<DocumentItem> = emptyList(),
    val intervals: List<IntervalReminder> = emptyList(),
)

class AppError(message: String) : Exception(message)
