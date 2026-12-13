package com.addvalue.crewclock

import android.content.Context
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.abs

/** Same keys and Korean table as the iOS app (ko.lproj/Localizable.strings). */
object Lang {
    var code = "ko"
    val isKo get() = code == "ko"
    private var table: Map<String, String> = emptyMap()

    fun load(context: Context) {
        val text = context.assets.open("ko.lproj/Localizable.strings").bufferedReader().readText()
        val entry = Regex("^\"((?:[^\"\\\\]|\\\\.)*)\"\\s*=\\s*\"((?:[^\"\\\\]|\\\\.)*)\";", RegexOption.MULTILINE)
        fun unescape(s: String) = s.replace("\\\"", "\"").replace("\\n", "\n")
        table = entry.findAll(text).associate { unescape(it.groupValues[1]) to unescape(it.groupValues[2]) }
    }

    /** Keys that only the Android screens use. */
    private val extra = mapOf(
        "OK" to "확인", "Import" to "가져오기", "Personal alarms" to "개인 알람", "Personal preparation" to "개인 준비",
        "Enter a valid date and 24-hour time." to "올바른 날짜와 24시간 형식의 시간을 입력하세요.",
        "Timer" to "타이머", "Minutes" to "분", "Start" to "시작", "Reminder presets" to "알림 프리셋",
        "In-flight rest" to "기내 휴식", "Periods" to "교대 수", "After departure (min)" to "이륙 후(분)",
        "Before arrival (min)" to "착륙 전(분)", "My turn" to "내 순서", "Save rest alarms" to "휴식 알람 저장",
        "Remove rest plan" to "휴식 계획 삭제",
    )

    fun translate(key: String) = if (isKo) table[key] ?: extra[key] ?: key else key
}

fun L(key: String) = Lang.translate(key)

/** Apple format strings: %@ and %lld become their Java forms. */
fun LF(key: String, vararg args: Any): String =
    String.format(Locale.US, Lang.translate(key).replace(Regex("(%(\\d\\$)?\\d*)lld"), "$1d").replace("%@", "%s").replace(Regex("%(\\d)\\$@"), "%$1\\\$s"), *args)

object Fmt {
    private fun zoneId(zone: String?): ZoneId = runCatching { ZoneId.of(zone!!) }.getOrDefault(ZoneOffset.UTC)
    fun format(millis: Long, pattern: String, zone: String?): String {
        val locale = if (Lang.isKo && (pattern.contains("E") || pattern.contains("MMM"))) Locale.KOREA else Locale.US
        return DateTimeFormatter.ofPattern(pattern, locale).format(Instant.ofEpochMilli(millis).atZone(zoneId(zone)))
    }
    fun time(millis: Long, zone: String?) = format(millis, "HH:mm", zone)
    fun ymd(millis: Long, zone: String?) = format(millis, "yyyy-MM-dd", zone)
    fun span(minutes: Int) = abs(minutes).let { LF("%dh %02dm", it / 60, it % 60) }
    fun gap(minutes: Int): String {
        val days = minutes / 1440; val hours = (minutes % 1440) / 60; val mins = minutes % 60
        return if (days > 0) LF("%dd %dh %dm", days, hours, mins) else LF("%dh %dm", hours, mins)
    }
}
