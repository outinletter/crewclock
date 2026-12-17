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

struct CrewAlarmEntry: TimelineEntry { var date: Date; var payload: CrewSurfacePayload }
struct CrewAlarmProvider: TimelineProvider {
  func placeholder(in context: Context) -> CrewAlarmEntry { .init(date: Date(), payload: .empty) }
  func getSnapshot(in context: Context, completion: @escaping (CrewAlarmEntry) -> Void) { completion(read()) }
  func getTimeline(in context: Context, completion: @escaping (Timeline<CrewAlarmEntry>) -> Void) {
    let current = read()
    // Re-evaluate at every known alarm expiry, without pretending to reserve another alarm.
    let moments = (current.payload.alarms + (current.payload.pausedAlarms ?? [])).map(\.date) + [current.payload.reportAt, current.payload.departureAt, current.payload.arrivalAt].compactMap { $0.map { Date(timeIntervalSince1970: $0) } }
    let dates = Set(moments).filter { $0 > Date() }.sorted()
    let entries = [current] + dates.map { CrewAlarmEntry(date: $0.addingTimeInterval(1), payload: current.payload) }
    completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(900))))
  }
  private func read() -> CrewAlarmEntry {
    let data = UserDefaults(suiteName: CrewSurfacePayload.group)?.data(forKey: CrewSurfacePayload.key)
    var payload = data.flatMap { try? JSONDecoder().decode(CrewSurfacePayload.self, from: $0) } ?? .empty
    // Another flight's reminder under this flight's header would read as this flight's.
    if let departure = payload.departureAt {
      let other: (CrewSurfaceAlarm) -> Bool = { a in a.flightDeparture.map { abs($0 - departure) >= 60 } ?? false }
      payload.alarms.removeAll(where: other)
      payload.pausedAlarms?.removeAll(where: other)
    }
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
  var shortDate: String { CrewSurfaceAlarm.displayDay(entry.payload.departureDate, korean: entry.payload.language != "en") }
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
    // Also after landing: the finished flight stays on the card for an hour.
    if let at = payload.arrivalAt, payload.departureAt != nil {
      let landing = Date(timeIntervalSince1970: at)
      return (payload.tr("Arrival", "도착"), payload.arrivalTime ?? "—", "airplane.arrival", landing > now ? landing : nil)
    }
    return (payload.tr("Departure", "출발"), payload.departureTime ?? "—", "airplane.departure", nil)
  }
  var body: some View {
    CrewCard(padding: 12) {
      VStack(spacing: 4) {
        CrewCardHeader(payload: payload, size: 14)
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

/// Lock-screen Live Activity of a flight: route, time left to the next reminder and the same time bar as the app.
struct CrewFlightLiveView: View {
  let state: CrewNextAlarmAttributes.ContentState
  private var ko: Bool { state.language.map { $0 == "ko" } ?? (Locale.preferredLanguages.first?.hasPrefix("ko") == true) }

  /// "Today" / "Tomorrow" for a departure that near; the system keeps the word right across midnight.
  private var relativeDay: SystemFormatStyle.DateReference? {
    guard let value = state.departureDate else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: state.zone) ?? TimeZone(secondsFromGMT: 0)!
    let parts = value.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3,
          let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)),
          let ahead = calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: day)).day,
          (0...1).contains(ahead) else { return nil }
    return SystemFormatStyle.DateReference(to: day, allowedFields: [.day], maxFieldCount: 1, thresholdField: .day)
      .locale(Locale(identifier: ko ? "ko_KR" : "en_US")).calendar(calendar)
  }

  /// Time left to the next reminder; its clock time once it has passed.
  private var countdown: Text {
    state.date > Date()
      ? Text(TimeDataSource<Date>.currentDate,
             format: SystemFormatStyle.DateOffset(to: state.date, allowedFields: [.hour, .minute], maxFieldCount: 2, sign: .never)
               .locale(Locale(identifier: ko ? "ko_KR" : "en_US")))
      : Text(state.arrivalHold == true ? state.arrivalTime ?? "—" : CrewSurfaceAlarm.format(state.date, zone: state.zone, pattern: "HH:mm"))
  }

  private func nodes(now: Date) -> [CrewBarNode] {
    func node(_ label: String, _ date: Date) -> CrewBarNode {
      CrewBarNode(time: CrewSurfaceAlarm.format(date, zone: state.zone, pattern: "HH:mm"), label: label, date: date)
    }
    return CrewBarNode.slots(
      reminders: (state.stops ?? []).filter { $0.date != state.flightDeparture }.map { node($0.label, $0.date) },
      showUp: state.reportAt.map { node(ko ? "출두" : "Show-Up", $0) },
      departure: state.flightDeparture.map { node(ko ? "출발" : "Departure", $0) },
      now: now)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        Image(systemName: "airplane").font(.system(size: 15, weight: .semibold)).foregroundStyle(crewAccent)
        Text(state.flightNumber ?? state.flight).font(.system(size: 17, weight: .bold)).layoutPriority(1)
        Text("\(state.departureAirport ?? "—") → \(state.arrivalAirport ?? "—")").font(.system(size: 17, weight: .semibold))
        if let relativeDay {
          // A time-driven text takes all spare width, so it also does the spacer's job.
          Text(TimeDataSource<Date>.currentDate, format: relativeDay)
            .font(.system(size: 14, weight: .bold)).foregroundStyle(crewAccent)
            .multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
        } else {
          Spacer(minLength: 4)
        }
        Text(CrewSurfaceAlarm.displayDay(state.departureDate, korean: ko)).font(.system(size: 14, weight: .semibold)).opacity(0.8)
          .layoutPriority(1)
      }
      .lineLimit(1).minimumScaleFactor(0.7)
      // One text, so the label and the countdown are centred together.
      Text("\(Text(state.arrivalHold == true && state.date <= Date() ? state.label : ko ? "\(state.label)까지" : "Until \(state.label)").font(.system(size: 15, weight: .medium)))  \(countdown.font(.system(size: 22, weight: .bold)).monospacedDigit())")
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, alignment: .center)
        .lineLimit(1).minimumScaleFactor(0.6)
      TimelineView(.periodic(from: .now, by: 60)) { ctx in
        CrewStepBar(nodes: nodes(now: ctx.date), now: ctx.date, silent: Set(state.silent ?? []),
                    tint: Color.primary, accent: crewAccent, timeSize: 15, labelSize: 12, gap: 3)
      }
      .padding(.horizontal, 12)
    }
    // Time-driven texts follow the view's locale, not the format's: without this they use the phone's language.
    .environment(\.locale, Locale(identifier: ko ? "ko_KR" : "en_US"))
  }
}

struct CrewNextAlarmActivity: Widget {
  /// Light-blue airplane for the black Dynamic Island, where the navy app icon disappears.
  private func islandGlyph(size: CGFloat) -> some View {
    Image(systemName: "airplane")
      .font(.system(size: size, weight: .semibold))
      .foregroundStyle(Color(red: 0.65, green: 0.81, blue: 0.96))
      .accessibilityHidden(true)
  }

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
      CrewFlightLiveView(state: context.state)
      } }
      .padding(.vertical, 12)
      .padding(.horizontal, 16)
      .environment(\.timeZone, TimeZone(identifier: context.state.zone) ?? TimeZone(secondsFromGMT: 0)!)
      .activityBackgroundTint(Color(white: 0.16, opacity: 0.72))
      .activitySystemActionForegroundColor(Color.blue)
    } dynamicIsland: { context in
      // While held for the flight, the clock shown is the arrival time at the destination.
      let clock = context.state.arrivalHold == true ? context.state.arrivalTime ?? "—"
        : CrewSurfaceAlarm.format(context.state.date, zone: context.state.zone, pattern: "HH:mm")
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          islandGlyph(size: 20)
        }
        DynamicIslandExpandedRegion(.trailing) { Text(clock).font(.system(size: 13, weight: .semibold)).monospacedDigit() }
        DynamicIslandExpandedRegion(.center) {
          Text(context.state.flightNumber ?? context.state.flight).font(.system(size: 13, weight: .semibold)).lineLimit(1)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(spacing: 1) {
            Text("\(context.state.departureAirport ?? "—") \(context.state.departureTime ?? "—") → \(context.state.arrivalAirport ?? "—") \(context.state.arrivalTime ?? "—")")
              .font(.system(size: 13, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 4) {
              Text(context.state.label).lineLimit(1)
              Text("·")
              CrewRemainingTime(date: context.state.date, width: 64)
            }
            .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
          }
        }
      } compactLeading: {
        islandGlyph(size: 15)
      } compactTrailing: {
        // A fixed width wide enough for "HH:mm": the system sizes the compact island from it instead of clipping the text.
        Text(clock).font(.system(size: 11, weight: .medium)).monospacedDigit()
          .lineLimit(1).fixedSize()
          .frame(width: 36, alignment: .trailing)
      } minimal: {
        islandGlyph(size: 15)
      }
      .contentMargins(.leading, 8, for: .compactLeading)
      .contentMargins(.trailing, 2, for: .compactLeading)
      .contentMargins(.leading, 2, for: .compactTrailing)
      .contentMargins(.trailing, 6, for: .compactTrailing)
      .contentMargins(.all, 8, for: .expanded)
      .widgetURL(URL(string: "crewclock://alarms"))
      .keylineTint(Color(red: 0.65, green: 0.81, blue: 0.96))
    }
  }
}
@main struct CrewClockWidgetBundle: WidgetBundle { var body: some Widget { CrewNextAlarmWidget(); CrewNextAlarmActivity() } }
