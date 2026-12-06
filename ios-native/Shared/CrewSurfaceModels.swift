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
