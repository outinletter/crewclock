package com.addvalue.crewclock

import android.content.Context
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.abs

/** Same keys and Korean table as the iOS app (ko.lproj/Localizable.strings). */
object Lang {
    var code = "ko"
    val isKo get() = code == "ko"
    val locale: Locale get() = if (isKo) Locale.KOREA else Locale.US
    private var table: Map<String, String> = emptyMap()

    fun load(context: Context) {
        val text = context.assets.open("ko.lproj/Localizable.strings").bufferedReader().readText()
        val entry = Regex("^\"((?:[^\"\\\\]|\\\\.)*)\"\\s*=\\s*\"((?:[^\"\\\\]|\\\\.)*)\";", RegexOption.MULTILINE)
        fun unescape(s: String) = s.replace("\\\"", "\"").replace("\\n", "\n")
        table = entry.findAll(text).associate { unescape(it.groupValues[1]) to unescape(it.groupValues[2]) }
    }

    /** Keys that only the Android screens use. */
    private val extra = mapOf(
        "Opens in Maps" to "지도에서 열기",
        "OK" to "확인", "Import" to "가져오기", "Personal alarms" to "개인 알람", "Timers" to "타이머",
        "Repeating reminders" to "반복 리마인더", "Personal preparation" to "개인 준비",
        "Enter a valid date and 24-hour time." to "올바른 날짜와 24시간 형식의 시간을 입력하세요.",
        "Edit reminder" to "리마인더 수정", "Add alarm" to "알람 추가", "Edit alarm" to "알람 수정",
        "Pause" to "일시정지", "Resume" to "다시 시작", "Stop" to "정지", "Snooze 5 min" to "5분 후 다시",
        "Snooze" to "다시 알림", "System Default" to "시스템 기본음", "CrewClock Beep" to "CrewClock 비프",
        "Move up" to "위로", "Move down" to "아래로", "More" to "더보기", "Close" to "닫기",
        "Files and images are read on this device only." to "파일과 이미지는 이 기기에서만 읽습니다.",
        "Flight lines: 2026-11-02 KE955 ICN IST 13:55\nOptional arrival: 2026-11-02 20:05. All times are airport-local." to
            "비행 한 줄: 2026-11-02 KE955 ICN IST 13:55\n도착(선택): 2026-11-02 20:05. 모든 시각은 공항 현지 시각입니다.",
        "Reading roster…" to "로스터 읽는 중…", "Enter a document name." to "문서 이름을 입력하세요.",
        "Enter known airport codes separated by commas." to "알려진 공항 코드를 쉼표로 구분해 입력하세요.",
        "Use a flight number and three-letter IATA airport codes." to "편명과 IATA 공항 코드 3글자를 입력하세요.",
        "Enter a valid departure time zone, for example Asia/Seoul." to "올바른 출발 시간대를 입력하세요. 예: Asia/Seoul",
        "Enter a valid arrival time zone, for example Europe/Prague." to "올바른 도착 시간대를 입력하세요. 예: Europe/Prague",
        "Arrival must be after departure." to "도착은 출발보다 늦어야 합니다.",
        "Enter a reminder label within 100 characters." to "리마인더 이름을 100자 이내로 입력하세요.",
        "Up to 16 repeating reminders are supported." to "반복 리마인더는 최대 16개까지 가능합니다.",
        "Allow notifications so reminders can ring." to "리마인더가 울리려면 알림을 허용하세요.",
        "Live Activity shows the next alarm on the Lock Screen and in the notification shade." to "잠금 화면과 알림창에 다음 알람을 계속 표시합니다.",
        "Schedules and preparation notes stay on this device. Roster files and images are read on the device only." to
            "일정과 준비 메모는 이 기기에만 저장됩니다. 로스터 파일과 이미지는 기기에서만 읽습니다.",
        "%@ expired on %@" to "%@ 만료됨 (%@)", "%@ expires in %lld days · %@" to "%@ %lld일 후 만료 · %@",
        "%@ remaining" to "%@ 남음", "Until %@" to "%@까지", "Arrives %@ %@ (%@)" to "%@ 도착 %@ (%@)",
        "Base" to "베이스", "No timers." to "타이머가 없습니다.", "No repeating reminders." to "반복 리마인더가 없습니다.",
        "No personal alarms. Tap + to set a time." to "개인 알람이 없습니다. +를 눌러 시간을 정하세요.",
        "New personal alarm" to "새 개인 알람", "New repeating reminder" to "새 반복 리마인더",
        "Delete this flight?" to "이 비행을 삭제할까요?", "Delete all roster?" to "로스터를 모두 삭제할까요?",
        "Alarm" to "알람", "left" to "남음", "Show-up" to "출두", "Home-base international" to "베이스 국제선",
        "Home-base domestic" to "베이스 국내선", "Overseas" to "해외", "New reminder" to "새 리마인더",
        "Off / leave" to "휴무", "Reserve" to "리저브", "Training" to "교육", "Layover" to "체류",
        "Flight" to "비행", "Preparation" to "준비",
    )

    fun translate(key: String) = if (isKo) table[key] ?: extra[key] ?: key else key
}

fun L(key: String) = Lang.translate(key)

/** Apple format strings: %@ and %lld become their Java forms. */
fun LF(key: String, vararg args: Any): String =
    String.format(Locale.US, Lang.translate(key).replace(Regex("(%(\\d\\$)?\\d*)lld"), "$1d").replace("%@", "%s").replace(Regex("%(\\d)\\$@"), "%$1\\\$s"), *args)

object Fmt {
    fun zoneId(zone: String?): ZoneId = runCatching { ZoneId.of(zone!!) }.getOrDefault(ZoneOffset.UTC)
    fun format(millis: Long, pattern: String, zone: String?): String {
        val locale = if (pattern.contains("E") || pattern.contains("MMM")) Lang.locale else Locale.US
        return DateTimeFormatter.ofPattern(pattern, locale).format(Instant.ofEpochMilli(millis).atZone(zoneId(zone)))
    }
    fun time(millis: Long, zone: String?) = format(millis, "HH:mm", zone)
    fun ymd(millis: Long, zone: String?) = format(millis, "yyyy-MM-dd", zone)
    fun displayDate(millis: Long, zone: String?) = format(millis, "yyyy-MM-dd EEE", zone)
    fun badge(millis: Long, zone: String?) = format(millis, "MM/dd EEE", zone)
    fun stamp(millis: Long, zone: String?) = format(millis, "yyyy-MM-dd HH:mm", zone)
    fun date(ymd: String): LocalDate? = runCatching { LocalDate.parse(ymd) }.getOrNull()
    /** "12/12 (토)" in Korean, "12/12 Sat" in English. */
    fun cardDay(ymd: String): String = date(ymd)?.format(DateTimeFormatter.ofPattern(if (Lang.isKo) "MM/dd (E)" else "MM/dd EEE", Lang.locale)) ?: ymd
    fun span(minutes: Int) = abs(minutes).let { LF("%dh %02dm", it / 60, it % 60) }
    fun short(minutes: Int) = abs(minutes).let { if (it >= 60) span(it) else LF("%dm", it) }
    /** "−4h 30m" for minutes before departure. */
    fun offset(minutesBefore: Int) = abs(minutesBefore).let { (if (minutesBefore >= 0) "−" else "+") + LF("%dh %dm", it / 60, it % 60) }
    fun gap(minutes: Int): String {
        val days = minutes / 1440; val hours = (minutes % 1440) / 60; val mins = minutes % 60
        return if (days > 0) LF("%dd %dh %dm", days, hours, mins) else LF("%dh %dm", hours, mins)
    }
}
