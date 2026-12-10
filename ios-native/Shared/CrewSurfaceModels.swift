import Foundation
struct CrewSurfaceAlarm: Codable, Identifiable {
  var id: String
  var label: String
  var at: Double
  var zone: String
  var flightDeparture: Double?
  var totalSeconds: Int? = nil
  var date: Date { Date(timeIntervalSince1970: at) }
  var clockText: String { Self.format(date, zone: zone, pattern: "HH:mm") }
  var dayText: String { Self.format(date, zone: zone, pattern: "MM/dd EEE") }
  static func displayDay(_ value: String?) -> String {
    guard let value = value else { return "" }
    let parser = DateFormatter(); parser.locale = Locale(identifier: "en_US_POSIX"); parser.timeZone = TimeZone(secondsFromGMT: 0); parser.dateFormat = "yyyy-MM-dd"
    guard let date = parser.date(from: value) else { return value }
    return format(date, zone: "UTC", pattern: "MM/dd EEE")
  }
  static func format(_ date: Date, zone: String, pattern: String) -> String {
    let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: zone) ?? TimeZone(secondsFromGMT: 0)!; formatter.dateFormat = pattern
    return formatter.string(from: date)
  }
}
struct CrewSurfacePayload: Codable {
  var updatedAt: Double
  var alarms: [CrewSurfaceAlarm]
  /// Every other flight reminder (paused, done, past, unscheduled): shown on the time bar only, never as the next alarm.
  var pausedAlarms: [CrewSurfaceAlarm]? = nil
  /// Aircraft type shown beside the route icon (789, 781).
  var aircraft: String? = nil
  var flight: String
  var flightNumber: String?
  var departureDate: String?
  var departureAirport: String?
  var arrivalAirport: String?
  var departureTime: String?
  var arrivalTime: String?
  var allowed: Bool
  var departureCity: String? = nil
  var arrivalCity: String? = nil
  var departureAt: Double? = nil
  var arrivalAt: Double? = nil
  var language: String? = nil
  var departureZone: String? = nil
  var restLine: String? = nil
  var crewLines: [String]? = nil
  var arrivalZone: String? = nil
  var homeZone: String? = nil
  var homeCode: String? = nil
  /// Show-up (report) moment; nil when show-up time is off.
  var reportAt: Double? = nil
  var next: CrewSurfaceAlarm? { alarms.filter { $0.date > Date() }.min { $0.at < $1.at } }
  static let empty = CrewSurfacePayload(updatedAt: 0, alarms: [], flight: "", flightNumber: nil, departureAirport: nil, arrivalAirport: nil, departureTime: nil, arrivalTime: nil, allowed: false)
  static let key = "crewclock.surface.payload"
  static let group = "group.com.addvalue.crewclock"
}
#if os(iOS)
import ActivityKit
struct CrewTimelineStop: Codable, Hashable {
    var label: String
    var date: Date
}
import SwiftUI
struct CrewTimelineBar: View {
  let stops: [CrewTimelineStop]
  let zone: String
  var large = false
  var body: some View {
    let nextIndex = stops.firstIndex { $0.date > Date() } ?? stops.count
    VStack(spacing: 4) {
      ZStack {
        Rectangle().fill(Color.primary.opacity(0.25)).frame(height: 1.5)
          .padding(.horizontal, 8)
        HStack(spacing: 0) {
          ForEach(Array(stops.enumerated()), id: \.offset) { i, _ in
            Circle()
              .fill(i == nextIndex ? Color.blue : (i < nextIndex ? Color.primary.opacity(0.65) : Color.primary.opacity(0.4)))
              .frame(width: i == nextIndex ? (large ? 18 : 14) : (large ? 11 : 8), height: i == nextIndex ? (large ? 18 : 14) : (large ? 11 : 8))
              .overlay(i == nextIndex ? Circle().stroke(Color.primary.opacity(0.6), lineWidth: 2) : nil)
              .frame(maxWidth: .infinity, minHeight: large ? 18 : 14)
          }
        }
      }
      HStack(alignment: .top, spacing: 0) {
        ForEach(Array(stops.enumerated()), id: \.offset) { i, stop in
          VStack(spacing: 1) {
            Text(CrewSurfaceAlarm.format(stop.date, zone: zone, pattern: "HH:mm"))
              .font(.system(size: large ? 19 : 13, weight: .bold)).monospacedDigit()
              .foregroundStyle(i == nextIndex ? Color.blue : Color.primary.opacity(i < nextIndex ? 0.5 : 0.9))
            Text(stop.label).font(.system(size: large ? 13 : 10, weight: large ? .medium : .regular)).lineLimit(1).minimumScaleFactor(0.6)
              .foregroundStyle(large ? Color.primary.opacity(0.7) : Color.secondary)
          }
          .frame(maxWidth: .infinity)
        }
      }
    }
    .padding(.top, 2)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Alarm timeline: " + stops.map { CrewSurfaceAlarm.format($0.date, zone: zone, pattern: "HH:mm") + " " + $0.label }.joined(separator: ", "))
  }
}
struct CrewBarNode: Hashable { var time: String; var label: String; var date: Date }

/// Alarms and departure on one bar, with the current time as a plane marker between the surrounding nodes.
struct CrewTimeBar: View {
  let nodes: [CrewBarNode]
  let now: Date
  var tint: Color = .white
  var timeSize: CGFloat = 16
  var labelSize: CGFloat = 12
  private func progress() -> Double {
    guard nodes.count > 1 else { return 0 }
    if now <= nodes[0].date { return 0 }
    if now >= nodes[nodes.count - 1].date { return Double(nodes.count - 1) }
    let i = nodes.lastIndex { $0.date <= now } ?? 0
    let span = nodes[i + 1].date.timeIntervalSince(nodes[i].date)
    return Double(i) + (span > 0 ? now.timeIntervalSince(nodes[i].date) / span : 0)
  }
  var body: some View {
    let p = progress()
    VStack(spacing: 4) {
      GeometryReader { geo in
        let w = geo.size.width, cnt = Double(max(nodes.count, 1))
        let x: (Double) -> CGFloat = { CGFloat(($0 + 0.5) / cnt) * w }
        ZStack(alignment: .leading) {
          Capsule().fill(tint.opacity(0.3)).frame(width: max(0, x(cnt - 1) - x(0)), height: 3).offset(x: x(0))
          Capsule().fill(Color.blue).frame(width: max(0, x(p) - x(0)), height: 3).offset(x: x(0))
          ForEach(Array(nodes.enumerated()), id: \.offset) { i, _ in
            Circle().fill(Double(i) <= p ? Color.blue : tint.opacity(0.7)).frame(width: 9, height: 9).offset(x: x(Double(i)) - 4.5)
          }
          Image(systemName: "airplane").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .padding(5).background(Color.blue, in: Circle()).overlay(Circle().stroke(.white, lineWidth: 1.5))
            .offset(x: x(p) - 11)
        }
        .frame(height: geo.size.height, alignment: .center)
      }
      .frame(height: 24)
      HStack(alignment: .top, spacing: 0) {
        ForEach(Array(nodes.enumerated()), id: \.offset) { _, node in
          VStack(spacing: 1) {
            Text(node.time).font(.system(size: timeSize, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
              .opacity(node.date < now ? 0.6 : 1)
            Text(node.label).font(.system(size: labelSize, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6).opacity(0.85)
          }
          .foregroundStyle(tint)
          .frame(maxWidth: .infinity)
        }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(nodes.map { $0.time + " " + $0.label }.joined(separator: ", "))
  }
}

extension CrewBarNode {
  /// Four slots shared by the widget, Briefing and Roster: two of the user's reminders, show-up and departure.
  /// Boarding is left off the bar (its alarm still rings). Without a show-up time a third reminder takes its place.
  static func slots(reminders: [CrewBarNode], showUp: CrewBarNode?, departure: CrewBarNode?, now: Date) -> [CrewBarNode] {
    let mine = reminders.filter { !$0.label.contains("탑승") && !$0.label.localizedCaseInsensitiveContains("boarding") }.sorted { $0.date < $1.date }
    let count = showUp == nil ? 3 : 2
    let ahead = mine.filter { $0.date > now }.prefix(count)
    let behind = mine.filter { $0.date <= now }.suffix(count - ahead.count)
    return (Array(behind) + Array(ahead) + [showUp, departure].compactMap { $0 }).sorted { $0.date < $1.date }
  }
}

/// Edge-to-edge time bar with the plane on the next time ahead.
struct CrewStepBar: View {
  let nodes: [CrewBarNode]
  let now: Date
  /// Times of reminders that will not ring; the plane skips them.
  var silent: Set<Date> = []
  var tint: Color = .white
  var accent: Color = .blue
  var timeSize: CGFloat = 17
  var labelSize: CGFloat = 13
  var gap: CGFloat = 4

  /// Short forms of the built-in English reminder names, so they fit under the bar. Custom names are left as typed.
  private func short(_ label: String) -> String {
    ["Prepare for Duty": "Prep", "Depart for Airport": "To Airport", "Departure": "Depart",
     "Arrival": "Arrive", "Wake Up (Overseas)": "Wake Up", "Hotel Checkout": "Checkout"][label] ?? label
  }

  var body: some View {
    let next = nodes.firstIndex { $0.date > now && !silent.contains($0.date) }
      ?? nodes.firstIndex { $0.date > now }
      ?? max(0, nodes.count - 1)
    // A long custom name wraps onto a second line, so leave room for it.
    let wraps = nodes.contains { short($0.label).count > 10 && short($0.label).contains(" ") }
    let r: CGFloat = 11
    GeometryReader { geo in
      let w = geo.size.width
      let step = nodes.count > 1 ? (w - 2 * r) / CGFloat(nodes.count - 1) : 0
      let x: (Int) -> CGFloat = { nodes.count > 1 ? r + CGFloat($0) * step : w / 2 }
      let slot = nodes.count > 1 ? step : w
      ZStack(alignment: .topLeading) {
        Capsule().fill(accent.opacity(0.45)).frame(width: max(0, w - 2 * r), height: 2.5).offset(x: r, y: r - 1.25)
        Capsule().fill(Color.blue).frame(width: max(0, x(next) - r), height: 2.5).offset(x: r, y: r - 1.25)
        ForEach(Array(nodes.enumerated()), id: \.offset) { i, node in
          // First and last labels hug the margins; the others sit centred under their dot.
          let first = i == 0 && nodes.count > 1, last = i == nodes.count - 1 && nodes.count > 1
          let width = first || last ? slot * 0.7 : slot - 6
          let left = first ? 0 : (last ? w - width : x(i) - width / 2)
          Circle().fill(tint).frame(width: 9, height: 9).offset(x: x(i) - 4.5, y: r - 4.5)
          VStack(alignment: first ? .leading : (last ? .trailing : .center), spacing: 1) {
            Text(node.time).font(.system(size: timeSize, weight: .bold)).monospacedDigit().lineLimit(1)
            Text(short(node.label)).font(.system(size: labelSize, weight: .semibold)).lineLimit(wraps ? 2 : 1)
              .multilineTextAlignment(first ? .leading : (last ? .trailing : .center))
              .fixedSize(horizontal: false, vertical: true)
          }
          .minimumScaleFactor(0.6)
          .foregroundStyle(i == next ? accent : tint)
          .opacity(node.date < now ? 0.6 : 1)
          .frame(width: width, alignment: first ? .leading : (last ? .trailing : .center))
          .offset(x: left, y: 2 * r + gap)
        }
        if !nodes.isEmpty {
          Image(systemName: "airplane").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .frame(width: 2 * r, height: 2 * r).background(Color.blue, in: Circle()).overlay(Circle().stroke(accent, lineWidth: 1.5))
            .offset(x: x(next) - r)
        }
      }
    }
    .frame(height: 2 * r + gap + (timeSize + labelSize * (wraps ? 2 : 1)) * 1.27)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(nodes.map { $0.time + " " + $0.label }.joined(separator: ", "))
  }
}

extension CrewBarNode {
  /// Window of at most five nodes around now: the last passed node and the following ones.
  static func window(_ list: [CrewBarNode], now: Date) -> [CrewBarNode] {
    let firstFuture = list.firstIndex { $0.date > now } ?? list.count
    return Array(list[max(0, firstFuture - 1)...].prefix(5))
  }
}

@available(iOS 16.2, *)
struct CrewNextAlarmAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var label: String
    var date: Date
    var zone: String
    var flight: String
    var flightNumber: String?
    var departureDate: String?
    var departureAirport: String?
    var arrivalAirport: String?
    var departureTime: String?
    var arrivalTime: String?
    var flightDeparture: Date?
    var totalSeconds: Int? = nil
    var stops: [CrewTimelineStop]? = nil
    var isReminder: Bool? = nil
  }
  var alarmID: String
}

// MARK: - Flight card (home screen widgets and the app)

extension CrewSurfacePayload {
  func tr(_ en: String, _ ko: String) -> String { language == "en" ? en : ko }
}

struct CrewSkyBackground: View {
  let name: String
  var body: some View {
    ZStack {
      Image(name).resizable().scaledToFill()
      let navy = Color(red: 0.02, green: 0.07, blue: 0.17)
      LinearGradient(stops: [.init(color: navy.opacity(0.45), location: 0), .init(color: navy.opacity(0.55), location: 0.5), .init(color: navy.opacity(0.85), location: 1)],
                     startPoint: .top, endPoint: .bottom)
    }
  }
}

// MARK: - Flight card (home screen widgets)

let crewAccent = Color(red: 0.45, green: 0.72, blue: 1.0)

/// Widget content area: no inner frame, the photo itself is the card.
struct CrewCard<Content: View>: View {
  var padding: CGFloat = 16
  @ViewBuilder let content: Content
  var body: some View {
    content
      .padding(.horizontal, padding).padding(.vertical, padding * 0.85)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }
}

struct CrewRule: View {
  var body: some View { Rectangle().fill(crewAccent.opacity(0.55)).frame(height: 1) }
}

/// Flight number, airline and date.
struct CrewCardHeader: View {
  let payload: CrewSurfacePayload
  var size: CGFloat = 20
  var airline = true
  private var airlineName: String? {
    let number = (payload.flightNumber ?? payload.flight).uppercased()
    if number.hasPrefix("KE") { return "KOREAN AIR" }
    if number.hasPrefix("OZ") { return "ASIANA AIRLINES" }
    return nil
  }
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      Text(payload.flightNumber ?? payload.flight).font(.system(size: size, weight: .bold)).lineLimit(1).layoutPriority(1)
      if airline, let name = airlineName {
        Text(name).font(.system(size: size * 0.5, weight: .semibold)).tracking(1.5).foregroundStyle(crewAccent).lineLimit(1)
      }
      Spacer(minLength: 0)
      Text(CrewSurfaceAlarm.displayDay(payload.departureDate)).font(.system(size: size * 0.8, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
    }
  }
}

/// Line — airplane — line, with aircraft type and block time underneath.
struct CrewRouteMark: View {
  let payload: CrewSurfacePayload
  var k: CGFloat = 1
  var body: some View {
    VStack(spacing: 2 * k) {
      HStack(spacing: 8) {
        Rectangle().fill(crewAccent.opacity(0.8)).frame(height: 1.5)
        Image(systemName: "airplane").font(.system(size: 24 * k, weight: .bold))
        Rectangle().fill(crewAccent.opacity(0.8)).frame(height: 1.5)
      }
      if let type = payload.aircraft { Text(type).font(.system(size: 12 * k, weight: .semibold)).tracking(2) }
      if let dep = payload.departureAt, let arr = payload.arrivalAt, arr > dep {
        let m = Int((arr - dep) / 60)
        Text(String(format: "%d:%02d", m / 60, m % 60)).font(.system(size: 15 * k, weight: .semibold)).monospacedDigit().tracking(1)
      }
    }
  }
}

private let crewKoreanCities: [String: String] = [
  "ICN": "인천", "GMP": "김포", "PUS": "부산", "CJU": "제주", "NRT": "나리타", "HND": "하네다", "KIX": "오사카", "FUK": "후쿠오카",
  "PEK": "베이징", "PVG": "상하이", "HKG": "홍콩", "TPE": "타이베이", "MNL": "마닐라", "BKK": "방콕", "SIN": "싱가포르", "KUL": "쿠알라룸푸르",
  "CGK": "자카르타", "SGN": "호찌민", "HAN": "하노이", "DAD": "다낭", "DEL": "델리", "DXB": "두바이", "DOH": "도하", "IST": "이스탄불",
  "CAI": "카이로", "NBO": "나이로비", "CPT": "케이프타운", "MAD": "마드리드", "BCN": "바르셀로나", "LIS": "리스본", "CDG": "파리",
  "LHR": "런던", "AMS": "암스테르담", "FRA": "프랑크푸르트", "ZRH": "취리히", "MXP": "밀라노", "FCO": "로마", "VIE": "빈", "PRG": "프라하",
  "BUD": "부다페스트", "ZAG": "자그레브", "ATH": "아테네", "WAW": "바르샤바", "CPH": "코펜하겐", "OSL": "오슬로", "HEL": "헬싱키",
  "JFK": "뉴욕", "BOS": "보스턴", "ATL": "애틀랜타", "ORD": "시카고", "DFW": "댈러스", "LAS": "라스베이거스", "LAX": "로스앤젤레스",
  "SFO": "샌프란시스코", "SEA": "시애틀", "YVR": "밴쿠버", "YYZ": "토론토", "GRU": "상파울루", "SYD": "시드니", "MEL": "멜버른", "AKL": "오클랜드",
]

/// Time bar for the large card: alarms and departure (before departure) or departure → arrival (after).
struct CrewProgressBar: View {
  let payload: CrewSurfacePayload
  let now: Date
  var k: CGFloat = 1
  private var departure: Date? { payload.departureAt.map { Date(timeIntervalSince1970: $0) } }
  private var arrival: Date? { payload.arrivalAt.map { Date(timeIntervalSince1970: $0) } }
  private var nodes: [CrewBarNode] {
    if let dep = departure, dep <= now, let arr = arrival, arr > dep {
      return [CrewBarNode(time: payload.departureTime ?? "—", label: payload.tr("Departure", "출발"), date: dep),
              CrewBarNode(time: payload.arrivalTime ?? "—", label: payload.tr("Arrival", "도착"), date: arr)]
    }
    let zone = payload.departureZone
    func node(_ a: CrewSurfaceAlarm) -> CrewBarNode { CrewBarNode(time: CrewSurfaceAlarm.format(a.date, zone: zone ?? a.zone, pattern: "HH:mm"), label: a.label, date: a.date) }
    let mine = (payload.alarms + (payload.pausedAlarms ?? []))
      .filter { a in a.flightDeparture != nil && (payload.departureAt == nil || abs((a.flightDeparture ?? 0) - (payload.departureAt ?? 0)) < 60) }
    let report = payload.reportAt.map { Date(timeIntervalSince1970: $0) }
    return CrewBarNode.slots(
      reminders: mine.map(node),
      showUp: report.map { CrewBarNode(time: CrewSurfaceAlarm.format($0, zone: zone ?? payload.homeZone ?? "UTC", pattern: "HH:mm"), label: payload.tr("Show-Up", "출두"), date: $0) },
      departure: departure.map { CrewBarNode(time: payload.departureTime ?? "—", label: payload.tr("Departure", "출발"), date: $0) },
      now: now)
  }
  var body: some View {
    CrewStepBar(nodes: nodes, now: now, silent: Set((payload.pausedAlarms ?? []).map(\.date)),
                accent: crewAccent, timeSize: 17 * k, labelSize: 13 * k, gap: 4 * k)
  }
}

/// Large widget layout, also used for the flight card in the app.
struct CrewLargeFlightView: View {
  let payload: CrewSurfacePayload
  let now: Date
  /// Countdown shown under the route in the app.
  var badge: String? = nil
  var body: some View {
    CrewCard(padding: 16) {
      ViewThatFits(in: .vertical) {
        column(0, 1.06); column(1, 1.06); column(2, 1.06); column(2, 1); column(2, 0.9); column(2, 0.8); column(3, 0.72)
      }
    }
    .foregroundStyle(.white)
  }

  /// Base-airport clock time of a moment, with a day offset against the airport's own date; nil when the airport is on base time.
  private func baseTime(_ at: Double?, zone: String?) -> String? {
    guard let at, let zone, let home = payload.homeZone, zone != home, TimeZone(identifier: zone) != nil else { return nil }
    let d = Date(timeIntervalSince1970: at)
    let a = CrewSurfaceAlarm.format(d, zone: zone, pattern: "yyyy-MM-dd"), h = CrewSurfaceAlarm.format(d, zone: home, pattern: "yyyy-MM-dd")
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(secondsFromGMT: 0); f.dateFormat = "yyyy-MM-dd"
    let diff = Int(((f.date(from: h) ?? .distantPast).timeIntervalSince(f.date(from: a) ?? .distantPast) / 86400).rounded())
    let off = diff == 0 ? "" : (diff > 0 ? " (+\(diff))" : " (\(diff))")
    return "\(payload.homeCode ?? "Base") \(CrewSurfaceAlarm.format(d, zone: home, pattern: "HH:mm"))\(off)"
  }

  private func airport(_ code: String, _ city: String?, _ time: String?, _ side: HorizontalAlignment, _ k: CGFloat) -> some View {
    VStack(alignment: side, spacing: 0) {
      Text(code).font(.system(size: 46 * k, weight: .heavy, design: .monospaced)).lineLimit(1)
      // One city line: Korean, or the English name in the English UI and for airports without a Korean name.
      Text((payload.language != "en" ? crewKoreanCities[code] : nil) ?? city ?? " ")
        .font(.system(size: 16 * k, weight: .semibold)).lineLimit(1)
      Text(time ?? "—").font(.system(size: 34 * k, weight: .bold)).monospacedDigit().lineLimit(1).padding(.top, 4 * k)
    }
    .minimumScaleFactor(0.6)
    .frame(width: 102 * k, alignment: Alignment(horizontal: side, vertical: .center))
  }

  /// "P1 NAME" with the seat code tinted.
  private func crewName(_ value: String, _ k: CGFloat) -> some View {
    let parts = value.split(separator: " ", maxSplits: 1).map(String.init)
    return HStack(spacing: 6) {
      Text(parts.first ?? "").foregroundStyle(crewAccent).frame(width: 18 * k, alignment: .leading)
      Text(parts.count > 1 ? parts[1] : "").frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  @ViewBuilder private func column(_ level: Int, _ k: CGFloat) -> some View {
    let from = payload.departureAirport ?? "—", to = payload.arrivalAirport ?? "—"
    VStack(spacing: 5 * k) {
      CrewCardHeader(payload: payload, size: 20 * k)
      CrewRule()
      Spacer(minLength: 0)
      HStack(alignment: .top, spacing: 6) {
        airport(from, payload.departureCity, payload.departureTime, .leading, k)
        VStack(spacing: 6 * k) {
          CrewRouteMark(payload: payload, k: k)
          if let badge {
            Text(badge).font(.system(size: 12 * k, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
              .padding(.horizontal, 8).padding(.vertical, 3).background(crewAccent.opacity(0.3), in: Capsule())
          }
        }
        .frame(maxWidth: .infinity).padding(.top, 14 * k)
        airport(to, payload.arrivalCity, payload.arrivalTime, .trailing, k)
      }
      let dep = baseTime(payload.departureAt, zone: payload.departureZone), arr = baseTime(payload.arrivalAt, zone: payload.arrivalZone)
      if dep != nil || arr != nil {
        HStack {
          Text(dep ?? "").frame(maxWidth: .infinity, alignment: .leading)
          Text(arr ?? "").frame(maxWidth: .infinity, alignment: .trailing)
        }.font(.system(size: 13 * k, weight: .semibold)).monospacedDigit().opacity(0.9).lineLimit(1).minimumScaleFactor(0.7)
      }
      Spacer(minLength: 0)
      CrewProgressBar(payload: payload, now: now, k: k)
      if level <= 0, let line = payload.restLine { Text(line).font(.system(size: 12 * k, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6) }
      Spacer(minLength: 0)
      if level <= 2, let crew = payload.crewLines, !crew.isEmpty {
        CrewRule()
        VStack(spacing: 4 * k) {
          ForEach(crew, id: \.self) { line in
            let cells = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            HStack(spacing: 0) {
              crewName(cells.count > 1 ? cells[1] : "", k)
              .padding(.trailing, 8)
              .frame(maxWidth: .infinity, alignment: .leading)
              crewName(cells.count > 2 ? cells[2] : "", k)
                .padding(.leading, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 12 * k, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.5)
          }
        }
        .overlay { Rectangle().fill(crewAccent.opacity(0.55)).frame(width: 1) }
      }
    }
  }
}
#endif
