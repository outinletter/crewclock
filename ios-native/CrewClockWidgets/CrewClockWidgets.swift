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
        Label("CrewClock", systemImage: "alarm.fill").font(.caption).foregroundStyle(.blue)
          .frame(maxWidth: .infinity, alignment: family == .systemSmall ? .leading : .center)
        if entry.payload.allowed, let next = primary {
          if family == .systemSmall {
            CrewSmallFlightView(payload: entry.payload, alarm: next)
          } else {
            CrewMediumFlightView(payload: entry.payload, alarm: next, now: entry.date)
          }
        } else {
          Text(entry.payload.allowed ? entry.payload.tr("No upcoming reservation", "예정된 예약 없음") : entry.payload.tr("Open CrewClock to check alarms", "CrewClock을 열어 알람을 확인하세요")).font(.caption)
        }
      }
    }
  }
  var body: some View {
    if family == .systemLarge {
      CrewLargeFlightView(payload: entry.payload, now: entry.date).widgetURL(URL(string: "crewclock://briefing"))
    } else if family == .systemMedium || family == .systemSmall, entry.payload.allowed, primary != nil {
      content.foregroundStyle(Color.primary).widgetURL(URL(string: "crewclock://briefing"))
        .containerBackground(for: .widget) {
          LinearGradient(colors: [Color.blue.opacity(0.28), Color.blue.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    } else { standard }
  }
  var standard: some View {
    content.foregroundStyle(Color.primary).frame(maxWidth: .infinity, alignment: .leading)
      .widgetURL(URL(string: "crewclock://briefing")).containerBackground(.background, for: .widget)
  }

}
struct CrewSmallFlightView: View {
  let payload: CrewSurfacePayload
  let alarm: CrewSurfaceAlarm
  var body: some View {
    let from = payload.departureAirport ?? "—", to = payload.arrivalAirport ?? "—"
    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 4) {
        Image(systemName: "airplane").font(.system(size: 11, weight: .bold)).foregroundStyle(.blue)
        Text(payload.flightNumber ?? payload.flight).font(.system(size: 13, weight: .bold)).foregroundStyle(.blue).lineLimit(1)
        Spacer(minLength: 0)
        Text(CrewSurfaceAlarm.displayDay(payload.departureDate)).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
      }
      HStack(alignment: .top, spacing: 2) {
        VStack(alignment: .leading, spacing: 0) {
          Text(from).font(.system(size: 26, weight: .heavy, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
          Text(payload.departureTime ?? "—").font(.system(size: 14, weight: .bold)).monospacedDigit()
        }
        Spacer(minLength: 0)
        Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary).padding(.top, 10)
        Spacer(minLength: 0)
        VStack(alignment: .trailing, spacing: 0) {
          Text(to).font(.system(size: 26, weight: .heavy, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
          Text(payload.arrivalTime ?? "—").font(.system(size: 14, weight: .bold)).monospacedDigit()
        }
      }
      Spacer(minLength: 0)
      VStack(alignment: .leading, spacing: 0) {
        Text(alarm.label).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        HStack(spacing: 4) {
          Image(systemName: "alarm.fill").font(.system(size: 11)).foregroundStyle(.blue)
          Text(alarm.clockText).font(.system(size: 15, weight: .bold)).monospacedDigit()
          Spacer(minLength: 0)
          CrewRemainingTime(date: alarm.date, width: 52).font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
      }
      .padding(.horizontal, 8).padding(.vertical, 4)
      .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

struct CrewMediumFlightView: View {
  let payload: CrewSurfacePayload
  let alarm: CrewSurfaceAlarm
  let now: Date
  var body: some View {
    let from = payload.departureAirport ?? "—", to = payload.arrivalAirport ?? "—"
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Label(payload.flightNumber ?? payload.flight, systemImage: "airplane").font(.system(size: 15, weight: .bold)).foregroundStyle(.blue)
        Spacer()
        Text(CrewSurfaceAlarm.displayDay(payload.departureDate)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
      }
      HStack(alignment: .center, spacing: 6) {
        VStack(alignment: .leading, spacing: 0) {
          Text(from).font(.system(size: 36, weight: .heavy, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
          Text(payload.departureTime ?? "—").font(.system(size: 18, weight: .bold)).monospacedDigit()
        }
        Spacer(minLength: 0)
        Image(systemName: "arrow.right").font(.system(size: 18, weight: .bold)).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        VStack(alignment: .trailing, spacing: 0) {
          Text(to).font(.system(size: 36, weight: .heavy, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
          Text(payload.arrivalTime ?? "—").font(.system(size: 18, weight: .bold)).monospacedDigit()
        }
      }
      HStack(spacing: 6) {
        Image(systemName: "alarm.fill").font(.system(size: 12)).foregroundStyle(.blue)
        Text("\(alarm.label) · \(alarm.clockText)").font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
        Spacer(minLength: 4)
        CrewRemainingTime(date: alarm.date).font(.system(size: 14, weight: .bold)).monospacedDigit()
      }
      .padding(.horizontal, 10).padding(.vertical, 5)
      .background(Color.primary.opacity(0.08), in: Capsule())
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct CrewCityBackground: View {
  let code: String
  var body: some View {
    if let path = Bundle.main.path(forResource: code.uppercased(), ofType: "jpg", inDirectory: "CityImages"),
       let image = UIImage(contentsOfFile: path) {
      Image(uiImage: image).resizable().scaledToFill()
    } else {
      let seed = code.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 }
      let hue = Double(seed) / 360
      ZStack {
        LinearGradient(colors: [Color(hue: hue, saturation: 0.55, brightness: 0.55), Color(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.6, brightness: 0.25)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
        Image(systemName: "building.2.fill").font(.system(size: 120)).foregroundStyle(.white.opacity(0.12))
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(20)
      }
    }
  }
}

struct CrewLargeFlightView: View {
  let payload: CrewSurfacePayload
  let now: Date
  var body: some View {
    let from = payload.departureAirport ?? "—", to = payload.arrivalAirport ?? "—"
    let stops = payload.alarms.filter { $0.flightDeparture != nil && $0.date > now }.sorted { $0.at < $1.at }.prefix(4)
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(payload.flightNumber ?? payload.flight).font(.system(size: 17, weight: .bold))
        Spacer()
        Text(CrewSurfaceAlarm.displayDay(payload.departureDate)).font(.system(size: 13, weight: .semibold)).opacity(0.85)
      }
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(from).font(.system(size: 54, weight: .heavy, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
        Spacer(minLength: 0)
        Image(systemName: "arrow.right").font(.system(size: 24, weight: .bold))
        Spacer(minLength: 0)
        Text(to).font(.system(size: 54, weight: .heavy, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
      }
      HStack {
        Text(payload.departureCity ?? "").frame(maxWidth: .infinity, alignment: .leading)
        Text(payload.arrivalCity ?? "").frame(maxWidth: .infinity, alignment: .trailing)
      }.font(.system(size: 15, weight: .semibold)).opacity(0.95).lineLimit(1).minimumScaleFactor(0.7)
      HStack(spacing: 14) {
        VStack(alignment: .leading, spacing: 1) {
          Text(payload.tr("DEP \(from)", "출발 \(from)")).font(.system(size: 12, weight: .bold)).opacity(0.8)
          Text(payload.departureTime ?? "—").font(.system(size: 30, weight: .bold)).monospacedDigit()
        }
        VStack(alignment: .leading, spacing: 1) {
          Text(payload.tr("ARR \(to)", "도착 \(to)")).font(.system(size: 12, weight: .bold)).opacity(0.8)
          Text(payload.arrivalTime ?? "—").font(.system(size: 30, weight: .bold)).monospacedDigit()
        }
        Spacer()
        if let at = payload.arrivalAt, Date(timeIntervalSince1970: at) > now {
          VStack(alignment: .trailing, spacing: 1) {
            Text(payload.tr("ARRIVES IN", "도착까지")).font(.system(size: 11, weight: .bold)).opacity(0.8)
            Text(timerInterval: now...Date(timeIntervalSince1970: at), countsDown: true, showsHours: true)
              .font(.system(size: 16, weight: .bold)).monospacedDigit().frame(width: 84, alignment: .trailing)
          }
        } else if let at = payload.departureAt, Date(timeIntervalSince1970: at) > now {
          VStack(alignment: .trailing, spacing: 1) {
            Text(payload.tr("DEPARTS IN", "출발까지")).font(.system(size: 11, weight: .bold)).opacity(0.8)
            Text(timerInterval: now...Date(timeIntervalSince1970: at), countsDown: true, showsHours: true)
              .font(.system(size: 16, weight: .bold)).monospacedDigit().frame(width: 84, alignment: .trailing)
          }
        }
      }
      Divider().overlay(Color.white.opacity(0.4))
      if stops.isEmpty {
        Text(payload.tr("No upcoming alarms", "예정된 알람 없음")).font(.system(size: 14)).opacity(0.8)
      } else {
        ForEach(Array(stops.enumerated()), id: \.element.id) { i, a in
          HStack {
            Circle().fill(i == 0 ? Color.blue : Color.white.opacity(0.5)).frame(width: i == 0 ? 9 : 6, height: i == 0 ? 9 : 6)
            Text(a.clockText).font(.system(size: 15, weight: i == 0 ? .bold : .semibold)).monospacedDigit()
            Text(a.label).font(.system(size: 14, weight: i == 0 ? .semibold : .regular)).lineLimit(1)
            Spacer()
          }.opacity(i == 0 ? 1 : 0.85)
        }
      }
      Spacer(minLength: 0)
    }
    .foregroundStyle(.white)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .containerBackground(for: .widget) {
      ZStack {
        CrewCityBackground(code: payload.arrivalAirport ?? "")
        LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
      }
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
struct CrewFlightCardWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "CrewFlightCard", provider: CrewAlarmProvider()) { entry in
      CrewLargeFlightView(payload: entry.payload, now: entry.date)
        .widgetURL(URL(string: "crewclock://briefing"))
    }
    .configurationDisplayName("CrewClock flight card")
    .description("City photo, airports, times and the upcoming alarms of your next flight.")
    .supportedFamilies([.systemLarge])
  }
}
/// Repeating reminder / personal alarm: label, time and a bar that shrinks as the remaining time runs down.
struct CrewReminderLiveView<Icon: View>: View {
  let state: CrewNextAlarmAttributes.ContentState
  let icon: Icon
  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      icon
      VStack(alignment: .leading, spacing: 4) {
        Text(state.label).font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
        HStack(spacing: 4) {
          Text("\(CrewSurfaceAlarm.format(state.date, zone: state.zone, pattern: "HH:mm")) · -")
          CrewRemainingTime(date: state.date)
        }
        .font(.system(size: 15, weight: .medium)).monospacedDigit().foregroundStyle(.primary.opacity(0.82))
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
            CrewTimelineBar(stops: stops, zone: context.state.zone)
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
              Text("· -")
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
