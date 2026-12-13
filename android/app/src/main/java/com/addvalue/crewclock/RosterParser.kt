package com.addvalue.crewclock

import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId

/** Port of RosterParser.swift: one-line text format and ICS calendars. */
object RosterParser {
    private fun Failure(message: String) = AppError(message)

    val months = listOf("January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December")
    private val monthGroup = months.joinToString("|")

    fun parse(text: String): List<Flight> {
        if (text.toByteArray().size > 5_000_000) throw Failure("Choose a roster smaller than 5 MB.")
        val flights = when {
            text.contains("BEGIN:VEVENT") -> calendar(text)
            Regex("\\b($monthGroup)\\s+20\\d{2}", RegexOption.IGNORE_CASE).containsMatchIn(text) -> monthly(text)
            else -> lines(text)
        }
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

    fun nonFlightDays(text: String): List<Duty> {
        val result = mutableListOf<Duty>()
        fun has(pattern: String, s: String) = Regex(pattern).containsMatchIn(s)
        fun category(label: String) = when {
            has("^(DO|RDO|ATDO|OFF|ALV|ALM|DONGBAN)$", label) -> "Off / leave"
            has("RESERVE|STANDBY|SBY", label) -> "Reserve"
            has("^(LO\\s*|LAYOVER)", label) -> "Layover"
            has("CRM|UPRT|EMER|SAFE_MT|SIM|TRAIN", label) -> "Training"
            else -> null
        }
        fun add(date: String, label: String, calendar: Boolean = false) {
            val trimmed = label.trim()
            val upper = trimmed.uppercase()
            val type = category(upper)
            if (type != null) result.add(Duty(date, trimmed, type))
            else if (calendar && has("^[A-Z]{2,5}(\\s|$|[-–/:])", upper) && !has("\\d{2,}", upper) && !has("\\b[A-Z]{3}\\s*[-–—/→]\\s*[A-Z]{3}\\b", upper))
                result.add(Duty(date, trimmed, "Other duty"))
        }
        if (text.contains("BEGIN:VEVENT")) {
            for (event in text.split("BEGIN:VEVENT").drop(1)) {
                val summary = Regex("(?:^|\n)SUMMARY:([^\r\n]+)").find(event)?.groupValues?.get(1) ?: continue
                val date = Regex("(?:^|\n)DTSTART[^:]*:(\\d{4})(\\d{2})(\\d{2})").find(event) ?: continue
                val day = "${date.groupValues[1]}-${date.groupValues[2]}-${date.groupValues[3]}"
                val parts = Regex("^\\s*([A-Za-z0-9_]{2,14})\\s*-\\s*([A-Za-z]{3})\\s*$").find(summary)
                if (parts != null) {
                    val up = parts.groupValues[1].uppercase()
                    result.add(Duty(day, summary.trim(), category(up) ?: if (has("REC|GS\\d|^COM", up)) "Training" else "Other duty"))
                } else add(day, summary, true)
            }
        } else {
            val title = Regex("($monthGroup)\\s+(20[0-9]{2})", RegexOption.IGNORE_CASE).find(text) ?: return result
            val index = months.indexOfFirst { it.equals(title.groupValues[1], true) }
            val year = title.groupValues[2]
            val headers = Regex("\\b${months[index].take(3)}\\s+([0-9]{1,2})\\b", RegexOption.IGNORE_CASE).findAll(text).toList()
            headers.forEachIndexed { i, m ->
                val date = "%s-%02d-%02d".format(year, index + 1, m.groupValues[1].toInt())
                val end = if (i + 1 < headers.size) headers[i + 1].range.first else text.length
                text.substring(m.range.last + 1, end).split("\n").forEach { add(date, it) }
            }
        }
        return result.distinctBy { it.date + "|" + it.label }
    }

    /** A full monthly roster: month title, date headings, then the flight lines of each date. */
    private fun monthly(raw: String): List<Flight> {
        var text = raw.replace('\u00a0', ' ').replace(Regex("[−‐‑]"), "-")
        text = Regex("(?<!\\d)(\\d{1,2})\\s*[.:：]\\s*(\\d{2})\\b").replace(text) { it.groupValues[1].padStart(2, '0') + ":" + it.groupValues[2] }
        text = text.replace(Regex("\\b[Il1]CN\\b"), "ICN")
        val title = Regex("($monthGroup)\\s+(20[0-9]{2})", RegexOption.IGNORE_CASE).find(text) ?: throw Failure("Month and year were not recognized.")
        val index = months.indexOfFirst { it.equals(title.groupValues[1], true) }
        val year = title.groupValues[2].toInt()
        val headers = Regex("\\b${months[index].take(3)}\\s+([0-9]{1,2})\\b", RegexOption.IGNORE_CASE).findAll(text).toList()
        val cells = headers.mapIndexed { i, h ->
            val end = if (i + 1 < headers.size) headers[i + 1].range.first else text.length
            h.groupValues[1].toInt() to text.substring(h.range.last + 1, end).uppercase()
        }.sortedBy { it.first }
        val days = java.time.YearMonth.of(year, index + 1).lengthOfMonth()
        val usesKE = Regex("\\bKE\\s*\\d").containsMatchIn(text.uppercase())
        val pattern = Regex("\\b([A-Z]{2})\\s*(\\d{1,4})\\s*([A-Z]{3})\\s*(\\d{2}:\\d{2})?\\s*[-–—→]\\s*([A-Z]{3})(?:\\s*(\\d{2}:\\d{2}))?")
        val flights = mutableListOf<Flight>()
        val pending = HashMap<String, Int>()
        for ((day, cell) in cells) {
            if (day !in 1..days) throw Failure("Invalid calendar date.")
            val date = "%04d-%02d-%02d".format(year, index + 1, day)
            for (m in pattern.findAll(cell)) {
                val g = m.groupValues
                val number = (if (g[1] == "DH" && usesKE) "KE" else g[1]) + g[2]
                val from = g[3]; val to = g[5]
                val depZone = Airports.zone(from); val arrZone = Airports.zone(to)
                if (depZone == null || arrZone == null) throw Failure("Unknown route $from-$to. Check recognized text.")
                val key = "$number|$from|$to"
                if (g[4].isNotEmpty()) {
                    if (pending.containsKey(key)) throw Failure("Missing arrival date for $number. Use manual entry.")
                    val dep = localInstant(date, g[4], depZone)
                    var record = Flight("$number|$from|$dep", number, from, to, dep)
                    if (g[6].isNotEmpty()) {
                        val arr = localInstant(date, g[6], arrZone)
                        if (arr <= dep) throw Failure("Arrival date for $number is ambiguous. Use manual entry.")
                        record = record.copy(arrival = arr)
                    } else pending[key] = flights.size
                    flights.add(record)
                } else if (g[6].isNotEmpty()) {
                    val i = pending.remove(key) ?: throw Failure("Missing departure date for $number. Include the full calendar.")
                    val arr = localInstant(date, g[6], arrZone)
                    if (arr <= flights[i].departure) throw Failure("Check arrival date for $number.")
                    flights[i] = flights[i].copy(arrival = arr)
                } else throw Failure("Missing times for $number. Check recognized text.")
            }
        }
        if (pending.isNotEmpty()) throw Failure("Some arrival dates are missing. Include the full calendar or enter flights manually.")
        return flights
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
