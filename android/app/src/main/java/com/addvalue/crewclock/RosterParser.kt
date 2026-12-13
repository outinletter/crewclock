package com.addvalue.crewclock

import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId

/** Port of RosterParser.swift: one-line text format and ICS calendars. */
object RosterParser {
    class Failure(message: String) : Exception(message)

    fun parse(text: String): List<Flight> {
        if (text.toByteArray().size > 5_000_000) throw Failure("Choose a roster smaller than 5 MB.")
        val flights = if (text.contains("BEGIN:VEVENT")) calendar(text) else lines(text)
        if (flights.isEmpty()) throw Failure("No dated flights were found. Try manual flight entry.")
        return flights.distinctBy { Triple(it.number, it.from, it.departure) }.sortedBy { it.departure }
    }

    /** Airport-local wall time to an instant; times skipped or repeated by daylight saving are rejected. */
    fun localInstant(date: String, time: String, zone: String): Long {
        val local = runCatching { LocalDateTime.of(LocalDate.parse(date), LocalTime.parse(time.padStart(5, '0'))) }
            .getOrElse { throw Failure("Enter a valid date and 24-hour time.") }
        val offsets = ZoneId.of(zone).rules.getValidOffsets(local)
        if (offsets.isEmpty()) throw Failure("This local time does not exist due to a daylight-saving change. Use UTC.")
        if (offsets.size > 1) throw Failure("This local time occurs twice due to daylight saving. Import an explicit UTC time.")
        return local.toInstant(offsets[0]).toEpochMilli()
    }

    private val line = Regex("^(\\d{4}-\\d{2}-\\d{2})[\\s,]+([A-Za-z]{2,3}\\d{1,4})[\\s,]+([A-Za-z]{3})[\\s,→/-]+([A-Za-z]{3})[\\s,]+(\\d{2}:\\d{2})(?:\\s+(\\d{4}-\\d{2}-\\d{2})\\s+(\\d{2}:\\d{2}))?\\s*$")

    private fun lines(text: String) = text.lines().map { it.trim() }.filter { it.isNotEmpty() }.map { row ->
        val g = (line.find(row) ?: throw Failure("Text format: YYYY-MM-DD KE955 ICN IST 13:55. Optional arrival: YYYY-MM-DD HH:mm (destination local date/time). Use manual entry for other formats.")).groupValues
        val from = g[3].uppercase(); val to = g[4].uppercase(); val number = g[2].uppercase()
        val dep = localInstant(g[1], g[5], Airports.zone(from) ?: throw Failure("Unknown airport $from."))
        val arr = if (g[6].isEmpty()) null else localInstant(g[6], g[7], Airports.zone(to) ?: throw Failure("Unknown airport $to."))
        if (arr != null && arr <= dep) throw Failure("Arrival must be after departure.")
        Flight("$number|$from|$dep", number, from, to, dep, arr)
    }

    private fun calendar(raw: String): List<Flight> {
        val text = raw.replace("\r\n", "\n").replace('\r', '\n').replace(Regex("\n[ \t]"), "")
        val calendarZone = Regex("X-WR-TIMEZONE:(.+)").find(text)?.groupValues?.get(1)?.trim()
        return text.split("BEGIN:VEVENT").drop(1).mapNotNull { block ->
            val fields = HashMap<String, String>()
            for (row in block.substringBefore("END:VEVENT").lines()) {
                val colon = row.indexOf(':'); if (colon < 0) continue
                val header = row.substring(0, colon)
                val key = header.substringBefore(';').uppercase()
                fields[key] = row.substring(colon + 1).trim().replace("\\,", ",").replace("\\n", " ")
                Regex("TZID=\"?([^;\"\r\n]+)").find(header)?.let { fields["${key}_ZONE"] = it.groupValues[1] }
            }
            val summary = fields["SUMMARY"].orEmpty().uppercase()
            val number = Regex("\\b([A-Z]{2,3}\\s?\\d{1,4})\\b").find(summary)?.groupValues?.get(1)?.replace(" ", "")
            val route = Regex("\\b([A-Z]{3})\\s*(?:[-–—/→]|TO|\\s)\\s*([A-Z]{3})\\b").find(summary)
            if (number == null || route == null || Regex("\\b(OFF|STANDBY|SICK|RESERVE)\\b").containsMatchIn(summary)) return@mapNotNull null
            val from = route.groupValues[1]; val to = route.groupValues[2]
            val dep = ics(fields["DTSTART"].orEmpty(), fields["DTSTART_ZONE"] ?: calendarZone ?: Airports.zone(from))
            val arr = fields["DTEND"]?.let { ics(it, fields["DTEND_ZONE"] ?: calendarZone ?: Airports.zone(to)) }
            if (arr != null && arr <= dep) throw Failure("$number arrival must be after departure.")
            Flight(fields["UID"] ?: "$number|$from|$dep", number, from, to, dep, arr)
        }
    }

    private fun ics(value: String, zone: String?): Long {
        val g = (Regex("^(\\d{4})(\\d{2})(\\d{2})T(\\d{2})(\\d{2})(\\d{2})?(Z)?$").find(value)
            ?: throw Failure("Use timed calendar flights, not all-day events.")).groupValues
        val z = if (g[7] == "Z") "UTC" else zone ?: throw Failure("Calendar time zone is missing. Import UTC or specify the airport time zone.")
        return localInstant("${g[1]}-${g[2]}-${g[3]}", "${g[4]}:${g[5]}", z)
    }
}
