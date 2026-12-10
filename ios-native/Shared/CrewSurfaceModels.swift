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
#endif
