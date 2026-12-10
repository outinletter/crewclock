import SwiftUI
import WidgetKit
import ActivityKit
import UIKit

struct CrewRemainingTime: View {
  let date: Date
  var body: some View {
    let end = max(Date(), date)
    Text(timerInterval: Date()...end, countsDown: true, showsHours: true)
      .frame(width: 76).monospacedDigit()
  }
}

// Large-widget background: bundled airplane photo ("WidgetFlightBackground" in Assets.xcassets),
// with a sunrise-sky gradient fallback when the image is not bundled yet.
struct CrewLargeBackground: View {
  var body: some View {
    ZStack {
      if UIImage(named: "WidgetFlightBackground") != nil {
        // Anchor to the trailing edge so the wing stays visible when the photo is cropped to the widget.
        Image("WidgetFlightBackground").resizable().scaledToFill()
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).clipped()
      } else {
        LinearGradient(colors: [Color(red: 0.03, green: 0.09, blue: 0.25), Color(red: 0.16, green: 0.33, blue: 0.64), Color(red: 0.95, green: 0.62, blue: 0.38)], startPoint: .top, endPoint: .bottom)
      }
      LinearGradient(colors: [Color.black.opacity(0.05), Color.black.opacity(0.2)], startPoint: .top, endPoint: .bottom)
    }
  }
}

struct CrewAlarmEntry: TimelineEntry { var date: Date; var payload: CrewSurfacePayload }
struct CrewAlarmProvider: TimelineProvider {
  func placeholder(in context: Context) -> CrewAlarmEntry { .init(date: Date(), payload: .empty) }
  func getSnapshot(in context: Context, completion: @escaping (CrewAlarmEntry) -> Void) { completion(read()) }
  func getTimeline(in context: Context, completion: @escaping (Timeline<CrewAlarmEntry>) -> Void) {
    let current = read()
    // Re-evaluate at every known alarm expiry, without pretending to reserve another alarm.
    let dates = Set(current.payload.alarms.map(\.date)).filter { $0 > Date() }.sorted()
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
  var timeline: [CrewSurfaceAlarm] {
    Array(entry.payload.alarms.filter { $0.date > entry.date }.sorted { $0.at < $1.at }.prefix(4))
  }
  private let accent = Color(red: 0.45, green: 0.72, blue: 1.0)
  @ViewBuilder var largeContent: some View {
    let p = entry.payload
    let lineColor = accent.opacity(0.75)
    VStack(spacing: 0) {
      // Header: flight number (bold) left, date right, thin divider below.
      HStack(alignment: .firstTextBaseline) {
        Text(p.flightNumber ?? p.flight).font(.system(size: 24, weight: .bold)).tracking(1)
        Spacer()
        Text(shortDate).font(.system(size: 18, weight: .medium)).tracking(1).monospacedDigit()
      }.lineLimit(1).minimumScaleFactor(0.7)
      Rectangle().fill(lineColor).frame(height: 1).padding(.top, 8).padding(.bottom, 10)

      // Route: extra-bold airport codes, airplane between two thin horizontal lines.
      HStack(alignment: .center, spacing: 6) {
        Text(p.departureAirport ?? "—").font(.system(size: 46, weight: .heavy)).tracking(-1)
        Rectangle().fill(lineColor).frame(height: 1).frame(maxWidth: .infinity)
        Image(systemName: "airplane").font(.system(size: 22, weight: .semibold))
        Rectangle().fill(lineColor).frame(height: 1).frame(maxWidth: .infinity)
        Text(p.arrivalAirport ?? "—").font(.system(size: 46, weight: .heavy)).tracking(-1)
      }.lineLimit(1).minimumScaleFactor(0.6)

      // Times: large bold numerals with an accent underline (short on the left, full width on the right).
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text(p.departureTime ?? "—").font(.system(size: 36, weight: .bold)).monospacedDigit()
          Rectangle().fill(accent).frame(width: 46, height: 2)
        }
        Spacer()
        VStack(alignment: .trailing, spacing: 4) {
          Text(p.arrivalTime ?? "—").font(.system(size: 36, weight: .bold)).monospacedDigit()
          Rectangle().fill(accent).frame(width: 96, height: 2)
        }
      }.lineLimit(1).padding(.top, 2)

      Spacer(minLength: 10)

      if timeline.isEmpty {
        Text(p.allowed ? "No upcoming reservation" : "Open CrewClock to check alarms").font(.subheadline)
      } else {
        // Timeline: gradient line, blue airplane badge on the first stop, white dots on the rest.
        ZStack {
          Capsule()
            .fill(LinearGradient(colors: [accent, accent.opacity(0.45)], startPoint: .leading, endPoint: .trailing))
            .frame(height: 3)
          HStack(spacing: 0) {
            ForEach(timeline.indices, id: \.self) { i in
              Group {
                if i == 0 {
                  ZStack {
                    Circle().fill(Color(red: 0.16, green: 0.60, blue: 0.96))
                    Circle().stroke(Color.white.opacity(0.9), lineWidth: 1.5)
                    Image(systemName: "airplane").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                  }.frame(width: 28, height: 28)
                } else {
                  Circle().fill(.white).frame(width: 11, height: 11)
                }
              }.frame(maxWidth: .infinity)
            }
          }
        }.frame(height: 28)

        // Stops: bold time, label, with thin vertical dividers between columns.
        HStack(alignment: .center, spacing: 0) {
          ForEach(timeline.indices, id: \.self) { i in
            if i > 0 { Rectangle().fill(lineColor).frame(width: 1, height: 38) }
            VStack(spacing: 3) {
              Text(timeline[i].clockText).font(.system(size: 20, weight: .bold)).monospacedDigit()
              Text(timeline[i].label).font(.system(size: 12, weight: .medium)).tracking(0.8)
                .foregroundStyle(accent).lineLimit(1).minimumScaleFactor(0.6)
            }.frame(maxWidth: .infinity)
          }
        }.padding(.top, 8)
      }
    }
    .foregroundStyle(.white)
    .padding(18)
    .background(
      RoundedRectangle(cornerRadius: 28, style: .continuous)
        .fill(LinearGradient(colors: [Color(red: 0.04, green: 0.15, blue: 0.30).opacity(0.50), Color(red: 0.03, green: 0.10, blue: 0.22).opacity(0.42)], startPoint: .top, endPoint: .bottom))
    )
    .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(accent.opacity(0.55), lineWidth: 1))
  }
  @ViewBuilder var content: some View {
    if family == .systemLarge {
      largeContent
    } else if family == .accessoryRectangular {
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
        Label("CrewClock", systemImage: "alarm.fill").font(.caption).foregroundStyle(.blue)
          .frame(maxWidth: .infinity, alignment: family == .systemSmall ? .leading : .center)
        if entry.payload.allowed, let next = primary {
          if family == .systemSmall {
            Text("\(shortDate) · \(entry.payload.flightNumber ?? entry.payload.flight)")
              .font(.system(size: 16, weight: .bold, design: .rounded))
              .tracking(-0.7)
              .lineLimit(1)
              .minimumScaleFactor(0.5)
              .allowsTightening(true)
            Text(next.label).font(.caption).lineLimit(1)
            Text(next.clockText).font(.title3.bold()).monospacedDigit()
          } else {
            VStack(alignment: .center, spacing: 5) {
              Text("\(shortDate) · \(flightDetail)")
                .font(.system(size: 18, weight: .bold)).lineLimit(1).minimumScaleFactor(0.65).monospacedDigit()
              HStack(spacing: 4) {
                Text("\(next.label) · \(next.clockText) · -")
                CrewRemainingTime(date: next.date)
              }.font(.subheadline).lineLimit(1).minimumScaleFactor(0.65).monospacedDigit()
            }.frame(maxWidth: .infinity, alignment: .center)
          }
        } else {
          Text(entry.payload.allowed ? "No upcoming reservation" : "Open CrewClock to check alarms").font(.caption)
        }
      }
    }
  }
  var body: some View {
    content.foregroundStyle(Color.primary).frame(maxWidth: .infinity, alignment: .leading)
      .widgetURL(URL(string: "crewclock://briefing"))
      .containerBackground(for: .widget) {
        if family == .systemLarge { CrewLargeBackground() } else { Rectangle().fill(.background) }
      }
  }

}
struct CrewNextAlarmWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "CrewNextAlarm", provider: CrewAlarmProvider()) { CrewNextAlarmView(entry: $0) }
      .configurationDisplayName("Next CrewClock alarm").description("The next confirmed alarm and its time zone.")
      .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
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
      HStack(alignment: .center, spacing: 10) {
        appIcon(size: 38, cornerRadius: 9)

        VStack(alignment: .leading, spacing: 3) {
          HStack {
            Text("CrewClock")
              .font(.system(size: 14, weight: .semibold))
              .foregroundStyle(.primary)
            Spacer()
          }

          HStack(spacing: 4) {
            Image(systemName: "airplane")
              .font(.system(size: 12, weight: .semibold))
              .foregroundStyle(Color.blue)
            Text("\(String((context.state.departureDate ?? "").suffix(5)).replacingOccurrences(of: "-", with: "/")) · \(context.state.departureTime ?? "—") \(context.state.departureAirport ?? "—") → \(context.state.arrivalAirport ?? "—") \(context.state.arrivalTime ?? "—")")
              .font(.system(size: 13, weight: .medium))
              .lineLimit(1)
              .minimumScaleFactor(0.7)
          }
          .foregroundStyle(.primary)

          HStack(spacing: 4) {
            Text("\(context.state.label) · \(CrewSurfaceAlarm.format(context.state.date, zone: context.state.zone, pattern: "HH:mm")) · -")
            CrewRemainingTime(date: context.state.date)
          }
          .font(.system(size: 13, weight: .regular))
          .foregroundStyle(.secondary)
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.7)
        }
      }
      .padding(.vertical, 10)
      .padding(.horizontal, 12)
      .environment(\.timeZone, TimeZone(identifier: context.state.zone) ?? TimeZone(secondsFromGMT: 0)!)
      .activityBackgroundTint(Color.black.opacity(0.35))
      .activitySystemActionForegroundColor(Color.blue)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          appIcon(size: 30, cornerRadius: 7)
        }
        DynamicIslandExpandedRegion(.trailing) { Text(CrewSurfaceAlarm.format(context.state.date, zone: context.state.zone, pattern: "HH:mm")).environment(\.timeZone, TimeZone(identifier: context.state.zone) ?? TimeZone(secondsFromGMT: 0)!) }
        DynamicIslandExpandedRegion(.bottom) { Text(context.state.label).lineLimit(1) }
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
