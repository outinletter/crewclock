import SwiftUI
import WidgetKit
import ActivityKit

struct CrewRemainingTime: View {
  let date: Date
  var width: CGFloat = 76
  var body: some View {
    let end = max(Date(), date)
    Text(timerInterval: Date()...end, countsDown: true, showsHours: true)
      .frame(width: width, alignment: .trailing).monospacedDigit()
  }
}

extension CrewSurfacePayload {
  func tr(_ en: String, _ ko: String) -> String { language == "en" ? en : ko }
}

struct CrewAlarmEntry: TimelineEntry { var date: Date; var payload: CrewSurfacePayload }
struct CrewAlarmProvider: TimelineProvider {
  func placeholder(in context: Context) -> CrewAlarmEntry { .init(date: Date(), payload: .empty) }
  func getSnapshot(in context: Context, completion: @escaping (CrewAlarmEntry) -> Void) { completion(read()) }
  func getTimeline(in context: Context, completion: @escaping (Timeline<CrewAlarmEntry>) -> Void) {
    let current = read()
    // Re-evaluate at every known alarm expiry, without pretending to reserve another alarm.
    let moments = (current.payload.alarms + (current.payload.pausedAlarms ?? [])).map(\.date) + [current.payload.reportAt, current.payload.departureAt].compactMap { $0.map { Date(timeIntervalSince1970: $0) } }
    let dates = Set(moments).filter { $0 > Date() }.sorted()
    let entries = [current] + dates.map { CrewAlarmEntry(date: $0.addingTimeInterval(1), payload: current.payload) }
    completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(900))))
  }
  private func read() -> CrewAlarmEntry {
    let data = UserDefaults(suiteName: CrewSurfacePayload.group)?.data(forKey: CrewSurfacePayload.key)
    let payload = data.flatMap { try? JSONDecoder().decode(CrewSurfacePayload.self, from: $0) } ?? .empty
    return .init(date: Date(), payload: payload)
  }
}
struct CrewNextAlarmView: View {
  let entry: CrewAlarmEntry
  @Environment(\.widgetFamily) var family
  var next: CrewSurfaceAlarm? { entry.payload.alarms.filter { $0.date > entry.date }.min { $0.at < $1.at } }
  var nextRoster: CrewSurfaceAlarm? { entry.payload.alarms.filter { $0.date > entry.date && $0.flightDeparture != nil }.min { $0.at < $1.at } }
  var primary: CrewSurfaceAlarm? { nextRoster ?? next }
  var flightHeader: String {
    let number = entry.payload.flightNumber ?? entry.payload.flight
    let airport = entry.payload.departureAirport ?? ""
    return airport.isEmpty ? number : "\(number) · \(airport)"
  }
  var shortDate: String { CrewSurfaceAlarm.displayDay(entry.payload.departureDate) }
  var flightDetail: String {
    let dep = entry.payload.departureTime ?? "—"
    let from = entry.payload.departureAirport ?? "—"
    let to = entry.payload.arrivalAirport ?? "—"
    let arr = entry.payload.arrivalTime ?? "—"
    return "\(dep) \(from) → \(to) \(arr)"
  }
  @ViewBuilder var content: some View {
    if family == .accessoryRectangular {
      HStack(spacing: 8) {
        Image(systemName: "alarm.fill").foregroundStyle(.blue)
        VStack(alignment: .leading, spacing: 1) {
          if entry.payload.allowed, let next = primary {
            Text("\(shortDate) · \(flightHeader.isEmpty ? next.label : flightHeader)")
              .font(.caption).lineLimit(1).minimumScaleFactor(0.6)
            Text(next.clockText).font(.headline).monospacedDigit()
          } else { Text("Open CrewClock to check alarms").font(.caption) }
        }
      }
    } else {
      VStack(alignment: .leading, spacing: 5) {
        if !(entry.payload.allowed && ((family == .systemSmall && entry.payload.departureAirport != nil) || primary != nil)) {
          Label("CrewClock", systemImage: "alarm.fill").font(.caption).foregroundStyle(.blue)
            .frame(maxWidth: .infinity, alignment: family == .systemSmall ? .leading : .center)
        }
        if entry.payload.allowed, family == .systemSmall, entry.payload.departureAirport != nil {
          CrewSmallFlightView(payload: entry.payload, now: entry.date)
        } else if entry.payload.allowed, let next = primary {
          CrewMediumFlightView(payload: entry.payload, alarm: next, now: entry.date)
        } else {
          Text(entry.payload.allowed ? entry.payload.tr("No upcoming reservation", "예정된 예약 없음") : entry.payload.tr("Open CrewClock to check alarms", "CrewClock을 열어 알람을 확인하세요")).font(.caption)
        }
      }
    }
  }
  var body: some View {
    if family == .systemLarge {
      CrewLargeFlightView(payload: entry.payload, now: entry.date).widgetURL(URL(string: "crewclock://briefing"))
        .containerBackground(for: .widget) { CrewSkyBackground(name: "WidgetSkySquare") }
    } else if family == .accessoryRectangular {
      content.widgetURL(URL(string: "crewclock://briefing")).containerBackground(.clear, for: .widget)
    } else if entry.payload.allowed, (family == .systemMedium && primary != nil) || (family == .systemSmall && entry.payload.departureAirport != nil) {
      content.foregroundStyle(.white).widgetURL(URL(string: "crewclock://briefing"))
        .containerBackground(for: .widget) { CrewSkyBackground(name: family == .systemSmall ? "WidgetSkySquare" : "WidgetSkyWide") }
    } else {
      content.padding(16).foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(URL(string: "crewclock://briefing"))
        .containerBackground(for: .widget) { CrewSkyBackground(name: family == .systemSmall ? "WidgetSkySquare" : "WidgetSkyWide") }
    }
  }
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

struct CrewSmallFlightView: View {
  let payload: CrewSurfacePayload
  let now: Date
  /// Next alarm in order; once all have passed the departure time, then the arrival time after departure.
  private var info: (label: String, time: String, icon: String, date: Date?) {
    if let a = payload.alarms.filter({ $0.flightDeparture != nil && $0.date > now }).min(by: { $0.at < $1.at }) {
      return (a.label, a.clockText, "alarm.fill", a.date)
    }
    if let at = payload.departureAt, Date(timeIntervalSince1970: at) > now {
      return (payload.tr("Departure", "출발"), payload.departureTime ?? "—", "airplane.departure", Date(timeIntervalSince1970: at))
    }
    if let at = payload.arrivalAt, Date(timeIntervalSince1970: at) > now {
      return (payload.tr("Arrival", "도착"), payload.arrivalTime ?? "—", "airplane.arrival", Date(timeIntervalSince1970: at))
    }
    return (payload.tr("Departure", "출발"), payload.departureTime ?? "—", "airplane.departure", nil)
  }
  var body: some View {
    CrewCard(padding: 12) {
      VStack(spacing: 4) {
        CrewCardHeader(payload: payload, size: 14, airline: false)
        CrewRule()
        HStack(alignment: .top, spacing: 2) {
          end(payload.departureAirport, payload.departureTime, .leading)
          Spacer(minLength: 0)
          Image(systemName: "airplane").font(.system(size: 12, weight: .bold)).padding(.top, 8)
          Spacer(minLength: 0)
          end(payload.arrivalAirport, payload.arrivalTime, .trailing)
        }
        Spacer(minLength: 0)
        CrewRule()
        VStack(alignment: .leading, spacing: 0) {
          Text(info.label).font(.system(size: 11, weight: .medium)).foregroundStyle(crewAccent).lineLimit(1).minimumScaleFactor(0.7)
          HStack(spacing: 4) {
            Image(systemName: info.icon).font(.system(size: 11)).foregroundStyle(crewAccent)
            Text(info.time).font(.system(size: 16, weight: .bold)).monospacedDigit().lineLimit(1).fixedSize()
            Spacer(minLength: 0)
            if let target = info.date { CrewRemainingTime(date: target, width: 54).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7) }
          }
        }
      }
    }
  }
  private func end(_ code: String?, _ time: String?, _ side: HorizontalAlignment) -> some View {
    VStack(alignment: side, spacing: 0) {
      Text(code ?? "—").font(.system(size: 26, weight: .heavy, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.6)
      Text(time ?? "—").font(.system(size: 17, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
    }
  }
}

struct CrewMediumFlightView: View {
  let payload: CrewSurfacePayload
  let alarm: CrewSurfaceAlarm
  let now: Date
  var body: some View {
    CrewCard(padding: 16) {
      VStack(spacing: 3) {
        CrewCardHeader(payload: payload, size: 16)
        CrewRule()
        HStack(alignment: .center, spacing: 10) {
          end(payload.departureAirport, payload.departureTime, .leading)
          CrewRouteMark(payload: payload, k: 0.78)
          end(payload.arrivalAirport, payload.arrivalTime, .trailing)
        }
        Spacer(minLength: 0)
        CrewRule()
        HStack(spacing: 6) {
          Image(systemName: "alarm.fill").font(.system(size: 12)).foregroundStyle(crewAccent)
          Text("\(alarm.label) · \(alarm.clockText)").font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
          Spacer(minLength: 4)
          CrewRemainingTime(date: alarm.date).font(.system(size: 14, weight: .bold))
        }
      }
    }
  }
  private func end(_ code: String?, _ time: String?, _ side: HorizontalAlignment) -> some View {
    VStack(alignment: side, spacing: 0) {
      Text(code ?? "—").font(.system(size: 36, weight: .heavy, design: .monospaced)).lineLimit(1)
      Text(time ?? "—").font(.system(size: 22, weight: .bold)).monospacedDigit().lineLimit(1)
    }
    .fixedSize()
  }
}

/// Time bar for the large widget: alarms and departure (before departure) or departure → arrival (after).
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
    // Four slots: two of the user's own reminders, show-up and departure. Boarding is left off the bar (its alarm still rings).
    let mine = (payload.alarms + (payload.pausedAlarms ?? []))
      .filter { a in a.flightDeparture != nil && (payload.departureAt == nil || abs((a.flightDeparture ?? 0) - (payload.departureAt ?? 0)) < 60) }
      .filter { !$0.label.contains("탑승") && !$0.label.localizedCaseInsensitiveContains("boarding") }
      .sorted { $0.at < $1.at }
    let report = payload.reportAt.map { Date(timeIntervalSince1970: $0) }
    let slots = report == nil ? 3 : 2
    let ahead = mine.filter { $0.date > now }.prefix(slots)
    let behind = mine.filter { $0.date <= now }.suffix(slots - ahead.count)
    var list = (Array(behind) + Array(ahead))
      .map { CrewBarNode(time: CrewSurfaceAlarm.format($0.date, zone: zone ?? $0.zone, pattern: "HH:mm"), label: $0.label, date: $0.date) }
    if let report { list.append(CrewBarNode(time: CrewSurfaceAlarm.format(report, zone: zone ?? payload.homeZone ?? "UTC", pattern: "HH:mm"), label: payload.tr("Show-up", "쇼업"), date: report)) }
    if let dep = departure { list.append(CrewBarNode(time: payload.departureTime ?? "—", label: payload.tr("Departure", "출발"), date: dep)) }
    return list.sorted { $0.date < $1.date }
  }
  /// Short forms of the built-in English reminder names, so they fit under the bar. Custom names are left as typed.
  private func short(_ label: String) -> String {
    ["Prepare for Duty": "Prep", "Depart for Airport": "To Airport", "Boarding time": "Boarding", "Departure": "Depart",
     "Arrival": "Arrive", "Wake Up (Overseas)": "Wake Up", "Hotel Checkout": "Checkout"][label] ?? label
  }
  /// The next time ahead on the bar, skipping reminders that will not ring.
  private func nextIndex(_ list: [CrewBarNode]) -> Int {
    let silent = Set((payload.pausedAlarms ?? []).map(\.date))
    return list.firstIndex { $0.date > now && !silent.contains($0.date) }
      ?? list.firstIndex { $0.date > now }
      ?? max(0, list.count - 1)
  }
  var body: some View {
    let list = nodes, next = nextIndex(list)
    // A long custom name wraps onto a second line, so leave room for it.
    let wraps = list.contains { short($0.label).count > 10 && short($0.label).contains(" ") }
    GeometryReader { geo in
      let w = geo.size.width, r: CGFloat = 11
      let step = list.count > 1 ? (w - 2 * r) / CGFloat(list.count - 1) : 0
      let x: (Int) -> CGFloat = { list.count > 1 ? r + CGFloat($0) * step : w / 2 }
      let slot = list.count > 1 ? step : w
      ZStack(alignment: .topLeading) {
        Capsule().fill(crewAccent.opacity(0.65)).frame(width: max(0, w - 2 * r), height: 2.5).offset(x: r, y: r - 1.25)
        Capsule().fill(Color.blue).frame(width: max(0, x(next) - r), height: 2.5).offset(x: r, y: r - 1.25)
        ForEach(Array(list.enumerated()), id: \.offset) { i, node in
          // First and last labels hug the margins; the others sit centred under their dot.
          let first = i == 0 && list.count > 1, last = i == list.count - 1 && list.count > 1
          let width = first || last ? slot * 0.7 : slot - 6
          let left = first ? 0 : (last ? w - width : x(i) - width / 2)
          Circle().fill(.white).frame(width: 9, height: 9).offset(x: x(i) - 4.5, y: r - 4.5)
          VStack(alignment: first ? .leading : (last ? .trailing : .center), spacing: 1) {
            Text(node.time).font(.system(size: 17 * k, weight: .bold)).monospacedDigit().lineLimit(1)
            Text(short(node.label)).font(.system(size: 13 * k, weight: .semibold)).lineLimit(wraps ? 2 : 1)
              .multilineTextAlignment(first ? .leading : (last ? .trailing : .center))
              .fixedSize(horizontal: false, vertical: true)
          }
          .minimumScaleFactor(0.6)
          .foregroundStyle(i == next ? crewAccent : .white)
          .opacity(node.date < now ? 0.6 : 1)
          .frame(width: width, alignment: first ? .leading : (last ? .trailing : .center))
          .offset(x: left, y: 2 * r + 4 * k)
        }
        if !list.isEmpty {
          Image(systemName: "airplane").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .frame(width: 2 * r, height: 2 * r).background(Color.blue, in: Circle()).overlay(Circle().stroke(crewAccent, lineWidth: 1.5))
            .offset(x: x(next) - r)
        }
      }
    }
    .frame(height: 22 + 4 * k + (wraps ? 54 : 38) * k)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(list.map { $0.time + " " + $0.label }.joined(separator: ", "))
  }
}

struct CrewLargeFlightView: View {
  let payload: CrewSurfacePayload
  let now: Date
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
        CrewRouteMark(payload: payload, k: k).frame(maxWidth: .infinity).padding(.top, 14 * k)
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
      if level <= 1, let line = payload.reportLine { Text(line).font(.system(size: 12 * k, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6) }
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

struct CrewNextAlarmWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "CrewNextAlarm", provider: CrewAlarmProvider()) { CrewNextAlarmView(entry: $0) }
      .configurationDisplayName("Next CrewClock alarm").description("The next confirmed alarm and its time zone.")
      .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
      .contentMarginsDisabled()
  }
}
struct CrewFlightCardWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "CrewFlightCard", provider: CrewAlarmProvider()) { entry in
      CrewLargeFlightView(payload: entry.payload, now: entry.date)
        .widgetURL(URL(string: "crewclock://briefing"))
        .containerBackground(for: .widget) { CrewSkyBackground(name: "WidgetSkySquare") }
    }
    .configurationDisplayName("CrewClock flight card")
    .description("Airports, times and the upcoming alarms of your next flight.")
    .supportedFamilies([.systemLarge])
    .contentMarginsDisabled()
  }
}
/// Repeating reminder / personal alarm: label and alarm time on the left, a large countdown on the right, and a bar that runs down.
struct CrewReminderLiveView<Icon: View>: View {
  let state: CrewNextAlarmAttributes.ContentState
  let icon: Icon
  private var ko: Bool { Locale.preferredLanguages.first?.hasPrefix("ko") == true }
  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      icon
      VStack(alignment: .leading, spacing: 6) {
        HStack(alignment: .center, spacing: 8) {
          VStack(alignment: .leading, spacing: 2) {
            Text(state.label).font(.system(size: 18, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            Text("\(ko ? "알람" : "Alarm") \(CrewSurfaceAlarm.format(state.date, zone: state.zone, pattern: "HH:mm"))")
              .font(.system(size: 14, weight: .regular)).monospacedDigit().foregroundStyle(.primary.opacity(0.7))
          }
          Spacer(minLength: 4)
          VStack(alignment: .trailing, spacing: 0) {
            CrewRemainingTime(date: state.date, width: 110)
              .font(.system(size: 30, weight: .bold)).minimumScaleFactor(0.7).lineLimit(1)
            Text(ko ? "남음" : "left").font(.system(size: 12)).foregroundStyle(.primary.opacity(0.7))
          }
        }
        let total = TimeInterval(state.totalSeconds ?? 3600)
        let start = min(Date(), state.date.addingTimeInterval(-total))
        if state.date > Date() {
          ProgressView(timerInterval: start...state.date, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
            .tint(.blue)
        }
      }
    }
    .environment(\.timeZone, TimeZone(identifier: state.zone) ?? TimeZone(secondsFromGMT: 0)!)
  }
}

struct CrewNextAlarmActivity: Widget {
  private func appIcon(size: CGFloat, cornerRadius: CGFloat) -> some View {
    Image("WidgetAppIcon")
      .resizable()
      .scaledToFit()
      .frame(width: size, height: size)
      .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
  }

  private func offsetText(_ state: CrewNextAlarmAttributes.ContentState) -> String {
    guard let departure = state.flightDeparture else { return state.label }
    let total = max(0, Int((departure.timeIntervalSince(state.date) / 60).rounded()))
    return "-\(total / 60)h \(total % 60)m"
  }
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: CrewNextAlarmAttributes.self) { context in
      Group { if context.state.isReminder == true { CrewReminderLiveView(state: context.state, icon: appIcon(size: 45, cornerRadius: 10)) } else {
      HStack(alignment: .center, spacing: 12) {
        appIcon(size: 45, cornerRadius: 10)

        VStack(alignment: .leading, spacing: 3) {
          HStack {
            Text("CrewClock")
              .font(.system(size: 15, weight: .semibold))
              .foregroundStyle(.primary)
            Spacer()
          }

          HStack(spacing: 4) {
            Image(systemName: "airplane")
              .font(.system(size: 15, weight: .semibold))
              .foregroundStyle(Color.blue)
            Text("\(String((context.state.departureDate ?? "").suffix(5)).replacingOccurrences(of: "-", with: "/")) · \(context.state.departureTime ?? "—") \(context.state.departureAirport ?? "—") → \(context.state.arrivalAirport ?? "—") \(context.state.arrivalTime ?? "—")")
              .font(.system(size: 17, weight: .semibold))
              .lineLimit(1)
              .minimumScaleFactor(0.7)
          }
          .foregroundStyle(.primary)

          HStack(spacing: 4) {
            Text("\(context.state.label) · \(CrewSurfaceAlarm.format(context.state.date, zone: context.state.zone, pattern: "HH:mm")) · -")
            CrewRemainingTime(date: context.state.date)
          }
          .font(.system(size: 15, weight: .medium))
          .foregroundStyle(.primary.opacity(0.82))
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.7)

          let total = TimeInterval(context.state.totalSeconds ?? 3600)
          let end = context.state.date
          let start = min(Date(), end.addingTimeInterval(-total))
          if let stops = context.state.stops, stops.count > 1 {
            TimelineView(.periodic(from: .now, by: 60)) { ctx in
              CrewTimeBar(nodes: CrewBarNode.window(stops.map {
                CrewBarNode(time: CrewSurfaceAlarm.format($0.date, zone: context.state.zone, pattern: "HH:mm"), label: $0.label, date: $0.date)
              }, now: ctx.date), now: ctx.date, tint: Color.primary, timeSize: 14, labelSize: 11)
            }
          } else if end > Date() {
            ProgressView(timerInterval: start...end, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
              .tint(.blue)
          }
        }
      }
      } }
      .padding(.vertical, 10)
      .padding(.horizontal, 12)
      .environment(\.timeZone, TimeZone(identifier: context.state.zone) ?? TimeZone(secondsFromGMT: 0)!)
      .activityBackgroundTint(Color(white: 0.16, opacity: 0.72))
      .activitySystemActionForegroundColor(Color.blue)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          appIcon(size: 30, cornerRadius: 7)
        }
        DynamicIslandExpandedRegion(.trailing) { Text(CrewSurfaceAlarm.format(context.state.date, zone: context.state.zone, pattern: "HH:mm")).environment(\.timeZone, TimeZone(identifier: context.state.zone) ?? TimeZone(secondsFromGMT: 0)!) }
        DynamicIslandExpandedRegion(.center) {
          Text(context.state.flightNumber ?? context.state.flight).font(.system(size: 15, weight: .semibold)).lineLimit(1)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(spacing: 3) {
            Text("\(context.state.departureAirport ?? "—") \(context.state.departureTime ?? "—") → \(context.state.arrivalAirport ?? "—") \(context.state.arrivalTime ?? "—")")
              .font(.system(size: 16, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 4) {
              Text(context.state.label).lineLimit(1)
              Text("·")
              CrewRemainingTime(date: context.state.date)
            }
            .font(.system(size: 13)).foregroundStyle(.secondary).monospacedDigit()
          }
        }
      } compactLeading: {
        appIcon(size: 18, cornerRadius: 4)
      }
        compactTrailing: { Text(CrewSurfaceAlarm.format(context.state.date, zone: context.state.zone, pattern: "HH:mm")).environment(\.timeZone, TimeZone(identifier: context.state.zone) ?? TimeZone(secondsFromGMT: 0)!).font(.caption2) }
        minimal: {
          appIcon(size: 18, cornerRadius: 4)
        }
        .widgetURL(URL(string: "crewclock://alarms"))
        .keylineTint(Color(red: 0.65, green: 0.81, blue: 0.96))
    }
  }
}
@main struct CrewClockWidgetBundle: WidgetBundle { var body: some Widget { CrewNextAlarmWidget(); CrewNextAlarmActivity() } }
