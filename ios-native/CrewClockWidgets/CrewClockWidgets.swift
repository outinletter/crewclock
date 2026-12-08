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
    } else if entry.payload.allowed, (family == .systemMedium && primary != nil) || (family == .systemSmall && entry.payload.departureAirport != nil) {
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
          Text(from).font(.system(size: 26, weight: .heavy, design: .monospaced)).minimumScaleFactor(0.6).lineLimit(1)
          Text(payload.departureTime ?? "—").font(.system(size: 14, weight: .bold)).monospacedDigit()
        }
        Spacer(minLength: 0)
        Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary).padding(.top, 10)
        Spacer(minLength: 0)
        VStack(alignment: .trailing, spacing: 0) {
          Text(to).font(.system(size: 26, weight: .heavy, design: .monospaced)).minimumScaleFactor(0.6).lineLimit(1)
          Text(payload.arrivalTime ?? "—").font(.system(size: 14, weight: .bold)).monospacedDigit()
        }
      }
      Spacer(minLength: 0)
      VStack(alignment: .leading, spacing: 1) {
        Text(info.label).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        HStack(spacing: 4) {
          Image(systemName: info.icon).font(.system(size: 11)).foregroundStyle(.blue)
          Text(info.time).font(.system(size: 15, weight: .bold)).monospacedDigit().lineLimit(1).fixedSize()
          Spacer(minLength: 0)
          if let target = info.date { CrewRemainingTime(date: target, width: 50).font(.system(size: 10, weight: .semibold)).monospacedDigit().lineLimit(1) }
        }
      }
      .padding(.horizontal, 8).padding(.vertical, 4)
      .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .fontDesign(.monospaced)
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
          Text(from).font(.system(size: 36, weight: .heavy, design: .monospaced)).minimumScaleFactor(0.6).lineLimit(1)
          Text(payload.departureTime ?? "—").font(.system(size: 18, weight: .bold)).monospacedDigit()
        }
        Spacer(minLength: 0)
        Image(systemName: "arrow.right").font(.system(size: 18, weight: .bold)).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        VStack(alignment: .trailing, spacing: 0) {
          Text(to).font(.system(size: 36, weight: .heavy, design: .monospaced)).minimumScaleFactor(0.6).lineLimit(1)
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
    .fontDesign(.monospaced)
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

/// Nodes for the widget bar: alarms and departure (before departure) or departure → arrival (after).
struct CrewProgressBar: View {
  let payload: CrewSurfacePayload
  let now: Date
  private var departure: Date? { payload.departureAt.map { Date(timeIntervalSince1970: $0) } }
  private var arrival: Date? { payload.arrivalAt.map { Date(timeIntervalSince1970: $0) } }
  private var nodes: [CrewBarNode] {
    if let dep = departure, dep <= now, let arr = arrival, arr > dep {
      return [CrewBarNode(time: payload.departureTime ?? "—", label: payload.tr("Departure", "출발"), date: dep),
              CrewBarNode(time: payload.arrivalTime ?? "—", label: payload.tr("Arrival", "도착"), date: arr)]
    }
    let zone = payload.departureZone
    var list = (payload.alarms + (payload.pausedAlarms ?? [])).filter { a in a.flightDeparture != nil && (payload.departureAt == nil || abs((a.flightDeparture ?? 0) - (payload.departureAt ?? 0)) < 60) }.sorted { $0.at < $1.at }
      .map { CrewBarNode(time: CrewSurfaceAlarm.format($0.date, zone: zone ?? $0.zone, pattern: "HH:mm"), label: $0.label, date: $0.date) }
    if let dep = departure { list.append(CrewBarNode(time: payload.departureTime ?? "—", label: payload.tr("Departure", "출발"), date: dep)) }
    return CrewBarNode.window(list, now: now)
  }
  var body: some View { CrewTimeBar(nodes: nodes, now: now, tint: .white, timeSize: 17, labelSize: 15) }
}

struct CrewLargeFlightView: View {
  let payload: CrewSurfacePayload
  let now: Date
  var body: some View {
    ViewThatFits(in: .vertical) {
      column(0, 1); column(1, 1); column(2, 1); column(3, 1); column(3, 0.85); column(3, 0.72); column(4, 0.72)
    }
    .foregroundStyle(.white)
    .fontDesign(.monospaced)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .containerBackground(for: .widget) {
      ZStack {
        CrewCityBackground(code: payload.arrivalAirport ?? "").blur(radius: 4).scaleEffect(1.06)
        LinearGradient(colors: [.black.opacity(0.42), .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
      }
    }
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

  @ViewBuilder private func column(_ level: Int, _ k: CGFloat) -> some View {
    let from = payload.departureAirport ?? "—", to = payload.arrivalAirport ?? "—"
    VStack(alignment: .leading, spacing: 6 * k) {
      HStack {
        Text(payload.flightNumber ?? payload.flight).font(.system(size: 17, weight: .bold))
        Spacer()
        Text(CrewSurfaceAlarm.displayDay(payload.departureDate)).font(.system(size: 13, weight: .semibold)).opacity(0.85)
      }
      ZStack {
        VStack(alignment: .leading, spacing: 6 * k) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(from).font(.system(size: 46 * k, weight: .heavy, design: .monospaced)).minimumScaleFactor(0.6).lineLimit(1)
            Spacer(minLength: 0)
            Text(to).font(.system(size: 46 * k, weight: .heavy, design: .monospaced)).minimumScaleFactor(0.6).lineLimit(1)
          }
          HStack {
            Text(payload.departureCity ?? "").frame(maxWidth: .infinity, alignment: .leading)
            Text(payload.arrivalCity ?? "").frame(maxWidth: .infinity, alignment: .trailing)
          }.font(.system(size: 15, weight: .semibold)).opacity(0.95).lineLimit(1).minimumScaleFactor(0.7)
          HStack(alignment: .center, spacing: 6) {
            Text(payload.departureTime ?? "—").font(.system(size: 30 * k, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Text(payload.arrivalTime ?? "—").font(.system(size: 30 * k, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
          }
        }
        if let dep = payload.departureAt, let arr = payload.arrivalAt, arr > dep {
          let m = Int((arr - dep) / 60)
          VStack(spacing: 2) {
            HStack(alignment: .center, spacing: 5) {
              Image(systemName: "airplane").font(.system(size: 18, weight: .bold))
              if let type = payload.aircraft { Text(type).font(.system(size: 14, weight: .bold)) }
            }
            Text(String(format: "%d:%02d", m / 60, m % 60)).font(.system(size: 15, weight: .semibold)).monospacedDigit().lineLimit(1)
          }.opacity(0.9)
        }
      }
      if level <= 3 {
        let dep = baseTime(payload.departureAt, zone: payload.departureZone), arr = baseTime(payload.arrivalAt, zone: payload.arrivalZone)
        if dep != nil || arr != nil {
          HStack {
            Text(dep ?? "").frame(maxWidth: .infinity, alignment: .leading)
            Text(arr ?? "").frame(maxWidth: .infinity, alignment: .trailing)
          }.font(.system(size: 15 * k, weight: .semibold)).monospacedDigit().opacity(0.9).lineLimit(1).minimumScaleFactor(0.7)
        }
      }
      Divider().overlay(Color.white.opacity(0.4))
      CrewProgressBar(payload: payload, now: now).padding(.top, 4)
      if level <= 2, let line = payload.reportLine { Text(line).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, alignment: .center) }
      if level <= 1, let line = payload.restLine { Text(line).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, alignment: .center) }
      if level <= 3, let crew = payload.crewLines, !crew.isEmpty {
        VStack(spacing: 4 * k) {
          ForEach(crew, id: \.self) { line in
            let cells = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            HStack(spacing: 0) {
              HStack(spacing: 8) {
                Text(cells.first ?? "").frame(width: 16 * k, alignment: .leading)
                Text(cells.count > 1 ? cells[1] : "").frame(maxWidth: .infinity, alignment: .leading)
              }
              .padding(.trailing, 10)
              .frame(maxWidth: .infinity, alignment: .leading)
              Text(cells.count > 2 ? cells[2] : "")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 10)
            }
            .font(.system(size: 15 * k, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5)
          }
        }
        .overlay { Rectangle().fill(Color.white.opacity(0.5)).frame(width: 1) }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      Spacer(minLength: 0)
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
