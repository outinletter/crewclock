import Foundation

struct Flight: Codable, Identifiable, Hashable {
    var id: String
    var number: String
    var from: String
    var to: String
    var departure: Date
    var arrival: Date?
}

enum AlarmKind: String, Codable {
    case flight, personal, timer, rest
}

struct AlarmRecord: Codable, Identifiable, Hashable {
    var id: String
    var label: String
    var time: Date
    var kind: AlarmKind
    var armed = true
    var dismissed = false
    var missed = false
    var flightID: String?
    var durationMinutes: Int?
    var zone: String?

    var active: Bool { armed && !dismissed && !missed }
}

struct IntervalReminder: Codable, Identifiable, Hashable {
    var id: String
    var label: String
    var minutes: Int
    var enabled: Bool
    var anchor: Date
    /// Minutes of work/activity time after Stop before the next interval starts counting.
    var workMinutes: Int = 0
    /// Total times the reminder rings before it turns itself off. 0 = unlimited.
    var repeatCount: Int = 0
    var firedCount: Int = 0
}

extension IntervalReminder {
    enum CodingKeys: String, CodingKey { case id, label, minutes, enabled, anchor, workMinutes, repeatCount, firedCount }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        label = try c.decode(String.self, forKey: .label)
        minutes = try c.decode(Int.self, forKey: .minutes)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        anchor = try c.decode(Date.self, forKey: .anchor)
        workMinutes = try c.decodeIfPresent(Int.self, forKey: .workMinutes) ?? 0
        repeatCount = try c.decodeIfPresent(Int.self, forKey: .repeatCount) ?? 0
        firedCount = try c.decodeIfPresent(Int.self, forKey: .firedCount) ?? 0
    }
}

struct Preset: Codable, Identifiable, Hashable {
    var id: String
    var label: String
    var minutes: Int
    /// Off = the reminder is still listed but paused for every flight.
    var enabled = true

    init(id: String, label: String, minutes: Int, enabled: Bool = true) {
        self.id = id; self.label = label; self.minutes = minutes; self.enabled = enabled
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        label = try c.decode(String.self, forKey: .label)
        minutes = try c.decode(Int.self, forKey: .minutes)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }
}

struct PrepTask: Codable, Identifiable, Hashable {
    var id: String
    var label: String
    var checkedAt: Date?
}

struct BriefingState: Codable {
    var tasks: [PrepTask]
    var note = ""

    static let defaultLabels = [
        "Roster and departure time", "Crew documents packed", "Passport & VISA", "Personal bag ready",
    ]
    static var initial: BriefingState {
        BriefingState(tasks: defaultLabels.enumerated().map { PrepTask(id: "task_\($0.offset)", label: $0.element) })
    }
}

struct Duty: Codable, Identifiable, Hashable {
    var date: String      // yyyy-MM-dd
    var label: String
    var category: String
    var id: String { "\(date)|\(label)" }

    /// Short roster code for the calendar cell: DO, RES, SBY, LO, ATC...
    var code: String {
        let word = label.uppercased().split(whereSeparator: { " -–/:".contains($0) }).first.map(String.init) ?? label.uppercased()
        switch word {
        case "RESERVE": return "RES"
        case "STANDBY": return "SBY"
        case "LAYOVER": return "LO"
        case "TRAINING": return "TRN"
        default:
            var letters = String(word.drop(while: { $0.isNumber }))   // 78RECGS2 -> RECGS2
            if letters.count > 6, letters.hasPrefix("COM") { letters = String(letters.dropFirst(3)) }   // COMRGS2 -> RGS2
            return letters.count <= 6 ? letters : String(letters.prefix(4))
        }
    }
}

struct RestConfig: Codable, Equatable {
    var periods = 2
    var after = 30
    var before = 60
    var mine = 0
    var delay = 0
    var all = false
    /// Minutes between consecutive rest periods (passenger service / handover). 0 = back to back.
    var service = 0
    /// Crew rest group label (e.g. A, B, C), shown on the alarms.
    var group = ""
    /// Rest periods typed in per crew group; nil = split the block evenly.
    var manual: [ManualRest]? = nil
}

struct ManualRest: Codable, Equatable {
    var start: Date
    var end: Date
}

extension RestConfig {
    enum CodingKeys: String, CodingKey { case periods, after, before, mine, delay, all, service, group, manual }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        periods = try c.decodeIfPresent(Int.self, forKey: .periods) ?? 2
        after = try c.decodeIfPresent(Int.self, forKey: .after) ?? 30
        before = try c.decodeIfPresent(Int.self, forKey: .before) ?? 60
        mine = try c.decodeIfPresent(Int.self, forKey: .mine) ?? 0
        delay = try c.decodeIfPresent(Int.self, forKey: .delay) ?? 0
        all = try c.decodeIfPresent(Bool.self, forKey: .all) ?? false
        service = try c.decodeIfPresent(Int.self, forKey: .service) ?? 0
        group = try c.decodeIfPresent(String.self, forKey: .group) ?? ""
        manual = try c.decodeIfPresent([ManualRest].self, forKey: .manual)
    }
}

enum PresetGroup: String, Codable, CaseIterable, Identifiable {
    case base, dom, intl
    var id: String { rawValue }
    var title: String {
        switch self {
        case .base: return "Home-base international"
        case .dom: return "Home-base domestic"
        case .intl: return "Overseas"
        }
    }
    var defaults: [Preset] {
        switch self {
        case .base:
            return [Preset(id: "b1", label: "Prepare for Duty", minutes: 270),
                    Preset(id: "b2", label: "Depart for Airport", minutes: 240),
                    Preset(id: "b3", label: "Boarding time", minutes: 40)]
        case .dom:
            return [Preset(id: "d1", label: "Prepare for Duty", minutes: 210),
                    Preset(id: "d2", label: "Depart for Airport", minutes: 210),
                    Preset(id: "d3", label: "Boarding time", minutes: 30)]
        case .intl:
            return [Preset(id: "i1", label: "Wake Up (Overseas)", minutes: 180),
                    Preset(id: "i2", label: "Hotel Checkout", minutes: 120),
                    Preset(id: "i3", label: "Boarding time", minutes: 40)]
        }
    }
}

enum Appearance: String, Codable, CaseIterable, Identifiable {
    case system = "System", light = "Light", dark = "Dark"
    var id: String { rawValue }
}

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case ko, en
    var id: String { rawValue }
    var title: String { self == .ko ? "한국어" : "English" }
}

struct AppSettings: Codable, Equatable {
    var language = AppLanguage.ko
    var appearance = Appearance.system
    var liveActivity = false
    var baseApt = "ICN"
    var domesticBaseApt = "GMP"
    var presets: [String: [Preset]] = [:]
    var airportZones: [String: String] = [:]
    var restPlans: [String: RestConfig] = [:]
    /// Show flight times in UTC (Z) instead of airport-local time.
    var displayUTC = false
    /// Minutes before departure that duty starts; 0 hides the show-up time.
    var reportMinutes = 0

    func presetList(_ group: PresetGroup) -> [Preset] {
        let list = presets[group.rawValue] ?? group.defaults
        return list.sorted { $0.minutes == $1.minutes ? $0.id < $1.id : $0.minutes > $1.minutes }
    }
    func codes(domestic: Bool) -> [String] {
        let raw = domestic ? domesticBaseApt : baseApt
        var seen = Set<String>()
        let parts = raw.uppercased().split(whereSeparator: { ",; \n\t".contains($0) }).map(String.init)
        let unique = parts.filter { seen.insert($0).inserted }
        return unique.isEmpty ? [domestic ? "GMP" : "ICN"] : unique
    }
}

struct DocumentItem: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var expiry: Date

    var daysLeft: Int { Int(ceil(expiry.timeIntervalSinceNow / 86400)) }
}

struct PersistedState: Codable {
    var flights: [Flight] = []
    var alarms: [AlarmRecord] = []
    var duties: [Duty] = []
    var settings = AppSettings()
    var briefings: [String: BriefingState] = [:]
    var documents: [DocumentItem] = []
}

// Decoders tolerate missing keys so saved data survives new fields.
extension AppSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .ko
        appearance = try c.decodeIfPresent(Appearance.self, forKey: .appearance) ?? .system
        liveActivity = try c.decodeIfPresent(Bool.self, forKey: .liveActivity) ?? false
        baseApt = try c.decodeIfPresent(String.self, forKey: .baseApt) ?? "ICN"
        domesticBaseApt = try c.decodeIfPresent(String.self, forKey: .domesticBaseApt) ?? "GMP"
        presets = try c.decodeIfPresent([String: [Preset]].self, forKey: .presets) ?? [:]
        airportZones = try c.decodeIfPresent([String: String].self, forKey: .airportZones) ?? [:]
        restPlans = try c.decodeIfPresent([String: RestConfig].self, forKey: .restPlans) ?? [:]
        displayUTC = try c.decodeIfPresent(Bool.self, forKey: .displayUTC) ?? false
        reportMinutes = try c.decodeIfPresent(Int.self, forKey: .reportMinutes) ?? 0
    }
}

extension PersistedState {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        flights = try c.decodeIfPresent([Flight].self, forKey: .flights) ?? []
        alarms = try c.decodeIfPresent([AlarmRecord].self, forKey: .alarms) ?? []
        duties = try c.decodeIfPresent([Duty].self, forKey: .duties) ?? []
        settings = try c.decodeIfPresent(AppSettings.self, forKey: .settings) ?? AppSettings()
        briefings = try c.decodeIfPresent([String: BriefingState].self, forKey: .briefings) ?? [:]
        documents = try c.decodeIfPresent([DocumentItem].self, forKey: .documents) ?? []
    }
}

struct AppError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { L(message) }
}

/// In-app language (Korean by default). Updated from settings at launch and when it changes.
enum Lang {
    nonisolated(unsafe) static var code = "ko"
    static var isKo: Bool { code == "ko" }
    /// For system date styles shown on screen, so they follow the app language, not the device language.
    static var displayLocale: Locale { Locale(identifier: isKo ? "ko_KR" : "en_US") }
    static var locale: Locale { Locale(identifier: isKo ? "ko_KR" : "en_US_POSIX") }
    static let koBundle: Bundle? = Bundle.main.path(forResource: "ko", ofType: "lproj").flatMap { Bundle(path: $0) }
}
/// Translates a plain String for display (SwiftUI literals are translated by the locale environment).
func L(_ key: String) -> String {
    guard Lang.isKo, let b = Lang.koBundle else { return key }
    return b.localizedString(forKey: key, value: key, table: nil)
}
func LF(_ key: String, _ args: CVarArg...) -> String { String(format: L(key), arguments: args) }

enum Fmt {
    private static var cache: [String: DateFormatter] = [:]
    private static func formatter(_ pattern: String, _ zone: String?) -> DateFormatter {
        let key = Lang.code + "|" + pattern + "|" + (zone ?? "")
        if let f = cache[key] { return f }
        let f = DateFormatter()
        f.locale = pattern.contains("E") || pattern.contains("MMM") ? Lang.locale : Locale(identifier: "en_US_POSIX")
        f.dateFormat = pattern
        f.timeZone = zone.flatMap { TimeZone(identifier: $0) } ?? TimeZone(identifier: "UTC")!
        cache[key] = f
        return f
    }
    static func format(_ d: Date, _ pattern: String, zone: String?) -> String { formatter(pattern, zone).string(from: d) }
    static func time(_ d: Date, zone: String?) -> String { format(d, "HH:mm", zone: zone) }
    static func ymd(_ d: Date, zone: String?) -> String { format(d, "yyyy-MM-dd", zone: zone) }
    static func displayDate(_ d: Date, zone: String?) -> String { format(d, "yyyy-MM-dd EEE", zone: zone) }
    static func badge(_ d: Date, zone: String?) -> String { format(d, "MM/dd EEE", zone: zone) }
    static func stamp(_ d: Date, zone: String?) -> String { format(d, "yyyy-MM-dd HH:mm", zone: zone) }
    static func date(ymd: String) -> Date? { formatter("yyyy-MM-dd", "UTC").date(from: ymd) }

    /// "13h 30m"
    static func span(_ minutes: Int) -> String {
        let m = abs(minutes)
        return LF("%dh %02dm", m / 60, m % 60)
    }
    /// "-4h 30m" for minutes before departure.
    static func offset(_ minutesBefore: Int) -> String {
        let m = abs(minutesBefore)
        return (minutesBefore >= 0 ? "−" : "+") + LF("%dh %dm", m / 60, m % 60)
    }
    static func short(_ minutes: Int) -> String {
        let m = abs(minutes)
        return m >= 60 ? span(m) : LF("%dm", m)
    }
}
