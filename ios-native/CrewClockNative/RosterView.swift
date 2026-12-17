import SwiftUI

struct DayAlarm: Identifiable {
    let id: String
    let time: Date
    let zone: String?
    let label: String
    let active: Bool
}

struct RosterView: View {
    @Environment(AppStore.self) private var store
    @State private var editing: EditTarget?
    @State private var editingFlight: Flight?
    @State private var month = Date()
    @State private var deleting: Flight?
    @State private var delaying: Flight?
    @State private var listing = false
    @State private var showingStats = false

    struct EditTarget: Identifiable {
        let flight: Flight
        let alarm: AlarmRecord?
        var id: String { flight.id + (alarm?.id ?? "new") }
    }

    private var dayFlights: [Flight] { store.flightsOn(store.rosterDay) }
    private var dayArrivals: [Flight] { store.flightsArriving(on: store.rosterDay) }
    private var dayDuties: [Duty] { store.duties.filter { $0.date == store.rosterDay } }
    private var dayDate: Date { Fmt.date(ymd: store.rosterDay) ?? Date() }

    private var dayAlarms: [DayAlarm] {
        dayFlights.flatMap { f in
            store.flightAlarms(f).map {
                DayAlarm(id: $0.id, time: $0.time, zone: store.shown(f.from), label: $0.label, active: $0.active)
            }
        }
        .sorted { $0.time < $1.time }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    RosterMonthCard(month: $month).cardRow()
                }
                // The day of the inbound flight already shows the stay under that flight.
                let stay = store.stay(on: store.rosterDay).flatMap { f in dayFlights.contains { $0.id == f.id } ? nil : f }
                if let stay, let lay = store.layover(after: stay) {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Layover \(stay.to) \(AppStore.gapText(lay.minutes))").foregroundStyle(Color.ccInk)
                                if let hotel = store.hotel(after: stay) {
                                    Text(hotel).font(.caption).foregroundStyle(Color.ccMuted)
                                }
                            }
                        } icon: {
                            Image(systemName: "bed.double").foregroundStyle(Color.ccMint)
                        }
                        .plainRow()
                    }
                }
                // A plain "LO" entry says nothing more than the card above.
                let others = stay == nil ? dayDuties : dayDuties.filter { $0.code != "LO" }
                if (dayFlights.isEmpty && stay == nil) || !others.isEmpty {
                  Section {
                    ForEach(others) { duty in
                        Label {
                            VStack(alignment: .leading) {
                                Text(duty.category).foregroundStyle(Color.ccInk)
                                Text(duty.label).font(.caption).foregroundStyle(Color.ccMuted)
                            }
                        } icon: {
                            Image(systemName: duty.category == "Off / leave" ? "bed.double" : "doc.text")
                        }
                        .plainRow()
                    }
                    if dayFlights.isEmpty && dayArrivals.isEmpty {
                        Text("No flights on this day. Choose another date or import your roster.")
                            .foregroundStyle(Color.ccMuted).plainRow()
                    }
                  }
                }
                if !dayArrivals.isEmpty {
                    Section {
                        ForEach(dayArrivals) { f in
                            Button {
                                store.followUpcoming = false
                                store.rosterDay = Fmt.ymd(f.departure, zone: store.zone(f.from))
                            } label: {
                                Label {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(f.number) · \(f.from) → \(f.to)").font(.headline).foregroundStyle(Color.ccInk)
                                        Text("Arrives \(f.to) \(f.arrival.map { Fmt.time($0, zone: store.shown(f.to)) } ?? "—") (\(store.suffix))")
                                            .font(.caption).foregroundStyle(Color.ccMuted)
                                    }
                                } icon: { Image(systemName: "airplane.arrival") }
                            }
                            .plainRow()
                        }
                    } header: { Text("Arrivals") }
                }
                ForEach(dayFlights) { f in flightSection(f) }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(14)
            .contentMargins(.top, 4, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .screenBackground()
            .refreshable { await store.refresh() }
            .navigationTitle("Roster")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingStats = true } label: { Label("Flight statistics", systemImage: "chart.bar.xaxis") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { listing = true } label: { Label("All flights", systemImage: "list.bullet") }
                }
                AddRosterToolbar()
            }
            .sheet(isPresented: $listing) { RosterListSheet() }
            .sheet(isPresented: $showingStats) { FlightStatsScreen(day: dayDate, dayFlights: dayFlights) }
            .onAppear { store.followUpcomingDay(); syncMonth() }
            .onChange(of: store.flights) { _, _ in store.followUpcomingDay() }
            .sheet(item: $editing) { target in ReminderSheet(flight: target.flight, existing: target.alarm) }
            .sheet(item: $editingFlight) { f in FlightEditorSheet(existing: f, home: store.home) }
            .onChange(of: store.rosterDay) { _, _ in syncMonth() }
            .sheet(item: $delaying) { f in DelaySheet(flight: f) }
            .confirmationDialog("Delete this flight?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Delete flight and its alarms", role: .destructive) {
                    if let f = deleting { Task { await store.run { try await store.deleteFlight(f) } } }
                }
            }
        }
    }

    private func syncMonth() {
        guard let d = Fmt.date(ymd: store.rosterDay) else { return }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        if let first = c.date(from: c.dateComponents([.year, .month], from: d)) { month = first }
    }

    private func flightSection(_ f: Flight) -> some View {
        Section {
            HStack(spacing: 12) {
                Text(Fmt.badge(f.departure, zone: store.zone(f.from)))
                    .font(.caption.weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(Color.ccBlue, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(f.number) · \(f.from) → \(f.to)").font(.headline).foregroundStyle(Color.ccInk)
                    Text(flightTimes(f)).font(.caption).foregroundStyle(Color.ccMuted)
                    if let base = baseLine(f) { Text(base).font(.caption.monospacedDigit()).foregroundStyle(Color.ccMuted) }
                }
                Spacer()
                Menu {
                    Button { editing = EditTarget(flight: f, alarm: nil) } label: { Label("Add reminder", systemImage: "plus") }
                    Button { delaying = f } label: { Label("Departure delayed…", systemImage: "clock.arrow.circlepath") }
                    Button { editingFlight = f } label: { Label("Edit flight", systemImage: "pencil") }
                    Button { store.selectedFlightID = f.id; store.tab = 0 } label: { Label("Show in Briefing", systemImage: "airplane") }
                    Button(role: .destructive) { deleting = f } label: { Label("Delete flight", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                }
            }
            .listRowBackground(Color.ccBlueSoft)
            TimelineView(.periodic(from: .now, by: 60)) { ctx in
                CrewStepBar(nodes: store.barNodes(f, now: ctx.date), now: ctx.date, silent: store.silentTimes(f), tint: Color.ccInk, accent: Color.ccBlue)
            }
            .padding(.vertical, 6).plainRow()
            if let gap = store.groundGap(before: f) {
                Label("Ground time before · \(AppStore.gapText(gap.minutes)) since \(gap.previous.number)", systemImage: "clock")
                    .font(.footnote).foregroundStyle(Color.ccMuted).plainRow()
            }
            if let lay = store.layover(after: f) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Layover \(f.to) · \(AppStore.gapText(lay.minutes)) until \(lay.next.number)")
                        if let hotel = store.hotel(after: f) { Text(hotel).foregroundStyle(Color.ccMuted) }
                    }
                } icon: {
                    Image(systemName: "bed.double")
                }
                .font(.footnote).foregroundStyle(Color.ccMint).plainRow()
            }
        }
    }

    private func baseTime(_ d: Date) -> String { "\(store.home) \(Fmt.time(d, zone: store.homeZone))" }

    private func sameBase(_ airport: String, _ d: Date) -> Bool {
        Fmt.time(d, zone: store.homeZone) == Fmt.time(d, zone: store.zone(airport))
    }

    /// Base-station times, only where they differ from the airport's local time.
    private func baseLine(_ f: Flight) -> String? {
        guard !store.settings.displayUTC else { return nil }
        var parts: [String] = []
        if !sameBase(f.from, f.departure) { parts.append("Dep \(baseTime(f.departure))") }
        if let a = f.arrival, !sameBase(f.to, a) { parts.append("Arr \(baseTime(a))") }
        return parts.isEmpty ? nil : "Base · " + parts.joined(separator: " · ")
    }

    private func flightTimes(_ f: Flight) -> String {
        let dep = "\(f.from) \(Fmt.time(f.departure, zone: store.shown(f.from)))"
        guard let arrival = f.arrival else { return dep + " (\(store.suffix))" }
        let days = store.arrivalDays(f)
        let next = days == 0 ? "" : days > 0 ? " +\(days)" : " \(days)"
        return dep + " → \(f.to) \(Fmt.time(arrival, zone: store.shown(f.to)))\(next) (\(store.suffix))"
    }

}

/// Shows the selected day's alarms in order: the next one is drawn boldly,
/// the others stay as thin hands. The current time sits in the badge below.
struct RosterClockCard: View {
    let alarms: [DayAlarm]
    let day: Date
    var suffix = "L"

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { ctx in
            let next = alarms.first { $0.active && $0.time > ctx.date }
            HStack(spacing: 16) {
                AlarmDial(hands: hands(next: next), dateText: Fmt.format(day, "MMM d", zone: "UTC").uppercased())
                    .frame(width: 150, height: 150)
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(title(next), color: .ccBlue)
                    if let shown = next ?? alarms.first {
                        Text(Fmt.time(shown.time, zone: shown.zone) + " (\(suffix))")
                            .font(.largeTitle.weight(.heavy).monospacedDigit())
                            .foregroundStyle(next == nil ? Color.ccMuted : Color.ccInk)
                            .minimumScaleFactor(0.7).lineLimit(1)
                        Text(L(shown.label)).font(.subheadline).foregroundStyle(Color.ccMuted).lineLimit(1)
                        sequence(next: next, now: ctx.date)
                    } else {
                        Text("No flight alarms on this day").font(.subheadline).foregroundStyle(Color.ccMuted)
                    }
                    Text("Now \(Fmt.time(ctx.date, zone: TimeZone.current.identifier)) · \(Fmt.format(ctx.date, "MM/dd", zone: TimeZone.current.identifier))")
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.ccBlue.opacity(0.15), in: Capsule())
                        .foregroundStyle(Color.ccBlue)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(LinearGradient(colors: [.ccBlueSoft, .ccCard], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    private func title(_ next: DayAlarm?) -> String {
        guard let next else { return alarms.isEmpty ? L("Alarms") : L("All alarms passed") }
        return next.id == alarms.first?.id ? L("First alarm") : L("Next alarm")
    }

    private func sequence(next: DayAlarm?, now: Date) -> some View {
        HStack(spacing: 6) {
            ForEach(alarms) { a in
                Text(Fmt.time(a.time, zone: a.zone))
                    .font(.caption.weight(a.id == next?.id ? .bold : .regular).monospacedDigit())
                    .foregroundStyle(a.id == next?.id ? Color.ccBlue : Color.ccMuted)
                    .opacity(a.time < now ? 0.5 : 1)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityLabel("Alarm order")
    }

    private func hands(next: DayAlarm?) -> [AlarmDial.Hand] {
        alarms.map { a in
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: a.zone ?? "UTC") ?? TimeZone(identifier: "UTC")!
            let c = cal.dateComponents([.hour, .minute], from: a.time)
            return AlarmDial.Hand(hour: c.hour ?? 0, minute: c.minute ?? 0, primary: a.id == next?.id)
        }
    }
}

struct AlarmDial: View {
    struct Hand {
        let hour: Int
        let minute: Int
        let primary: Bool
    }
    let hands: [Hand]
    let dateText: String

    private let face = Color(red: 0.07, green: 0.13, blue: 0.22)
    private let accent = Color(red: 0.45, green: 0.72, blue: 1.0)
    private let mark = Color(red: 1.0, green: 0.85, blue: 0.47)

    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let r = min(size.width, size.height) / 2
            func point(_ angle: Double, _ length: CGFloat) -> CGPoint {
                CGPoint(x: c.x + CGFloat(sin(angle)) * length, y: c.y - CGFloat(cos(angle)) * length)
            }
            func line(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ width: CGFloat) {
                var p = Path()
                p.move(to: a)
                p.addLine(to: b)
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            let outer = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
            ctx.fill(Path(ellipseIn: outer), with: .color(face))
            ctx.stroke(Path(ellipseIn: outer.insetBy(dx: 1, dy: 1)), with: .color(accent.opacity(0.45)), lineWidth: 2)
            for i in 0..<60 {
                let angle = Double(i) * Double.pi / 30
                let major = i % 5 == 0
                let inner: CGFloat = major ? r - 13 : r - 9
                let color: Color = major ? Color.white.opacity(0.9) : Color.white.opacity(0.35)
                line(point(angle, inner), point(angle, r - 5), color, major ? 2 : 1)
            }
            for hour in 1...12 {
                let p = point(Double(hour) * Double.pi / 6, r - 25)
                let text = Text("\(hour)").font(.system(size: 12, weight: .semibold)).foregroundColor(.white.opacity(0.9))
                ctx.draw(text, at: p)
            }
            // Like a watch face, the date window sits under the hands.
            let window = CGRect(x: c.x - 24, y: c.y + r * 0.30 - 8, width: 48, height: 16)
            let shape = Path(roundedRect: window, cornerRadius: 6)
            ctx.fill(shape, with: .color(Color(red: 0.03, green: 0.06, blue: 0.1)))
            ctx.stroke(shape, with: .color(accent.opacity(0.6)), lineWidth: 1)
            let label = Text(dateText).font(.system(size: 10, weight: .bold)).foregroundColor(.white)
            ctx.draw(label, at: CGPoint(x: window.midX, y: window.midY))
            // Every alarm of the day stays visible; the next one is drawn on top.
            let ordered = hands.filter { !$0.primary } + hands.filter(\.primary)
            for hand in ordered {
                let hourAngle = (Double(hand.hour % 12) + Double(hand.minute) / 60) * Double.pi / 6
                let minuteAngle = Double(hand.minute) * Double.pi / 30
                let alpha: Double = hand.primary ? 1 : 0.4
                // Hour and minute hands of one alarm share a colour.
                let color: Color = hand.primary ? Color.white : accent.opacity(alpha)
                line(c, point(hourAngle, r * 0.48), color, hand.primary ? 5 : 1.6)
                line(c, point(minuteAngle, r * 0.72), color, hand.primary ? 3.5 : 1.6)
                line(point(minuteAngle, r - 13), point(minuteAngle, r - 5), mark.opacity(0.9), 2.4)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(accent))
        }
        .accessibilityLabel("Alarm clock for the selected day")
    }
}

/// Departure and arrival airport clocks side by side, with route, flight time and the next alarm.
struct RosterDualClockCard: View {
    @Environment(AppStore.self) private var store
    let flight: Flight
    let nextAlarm: DayAlarm?

    private func zoneName(_ airport: String) -> String {
        guard let id = store.shown(airport), let tz = TimeZone(identifier: id) else { return airport }
        let h = Double(tz.secondsFromGMT(for: flight.departure)) / 3600
        let text = h == h.rounded() ? "\(Int(h))" : String(format: "%.1f", h)
        return "\(airport) · UTC\(h >= 0 ? "+" : "")\(text)"
    }

    /// Dark face between 18:00 and 06:00 at the airport's local time.
    private func isNight(_ date: Date, _ airport: String) -> Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = store.shown(airport).flatMap { TimeZone(identifier: $0) } ?? TimeZone(identifier: "UTC")!
        let hour = cal.component(.hour, from: date)
        return hour < 6 || hour >= 18
    }

    private func clock(_ airport: String, _ date: Date, dark: Bool) -> some View {
        VStack(spacing: 6) {
            ZoneClock(date: date, zone: store.shown(airport), caption: "", dark: dark)
            Text(zoneName(airport)).font(.footnote.weight(.bold)).foregroundStyle(Color.ccInk).lineLimit(1).minimumScaleFactor(0.8)
            Text(Fmt.time(date, zone: store.shown(airport))).font(.title3.weight(.heavy).monospacedDigit()).foregroundStyle(Color.ccBlue)
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                clock(flight.from, flight.departure, dark: isNight(flight.departure, flight.from))
                VStack(spacing: 4) {
                    Image(systemName: "airplane").font(.title2).foregroundStyle(Color.ccBlue)
                    if let arrival = flight.arrival {
                        Text("FT \(Fmt.span(Int(arrival.timeIntervalSince(flight.departure) / 60)))")
                            .font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(Color.ccInk.opacity(0.75))
                            .lineLimit(1).fixedSize()
                    }
                }
                .padding(.top, 52)
                clock(flight.to, flight.arrival ?? flight.departure, dark: isNight(flight.arrival ?? flight.departure, flight.to))
            }
            Label {
                if let n = nextAlarm {
                    Text("Next Alarm \(Fmt.time(n.time, zone: n.zone)) · \(L(n.label))").lineLimit(1).minimumScaleFactor(0.8)
                } else {
                    Text("No upcoming alarm")
                }
            } icon: { Image(systemName: "bell") }
            .font(.footnote.weight(.semibold)).foregroundStyle(Color.ccInk)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color.ccBlue.opacity(0.12), in: Capsule())
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [.ccBlueSoft, .ccCard], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// Analog clock for one time zone, showing the given moment.
struct ZoneClock: View {
    let date: Date
    let zone: String?
    let caption: String
    let dark: Bool

    var body: some View {
        var cal = Calendar(identifier: .gregorian)
        let _ = cal.timeZone = TimeZone(identifier: zone ?? "UTC") ?? .gmt
        let c = cal.dateComponents([.hour, .minute], from: date)
        let hour = c.hour ?? 0, minute = c.minute ?? 0
        let fg: Color = dark ? .white : Color(red: 0.07, green: 0.13, blue: 0.22)
        return ZStack {
            Canvas { ctx, size in
                let ctr = CGPoint(x: size.width / 2, y: size.height / 2)
                let r = min(size.width, size.height) / 2
                func pt(_ a: Double, _ l: CGFloat) -> CGPoint { CGPoint(x: ctr.x + CGFloat(sin(a)) * l, y: ctr.y - CGFloat(cos(a)) * l) }
                func line(_ a: CGPoint, _ b: CGPoint, _ w: CGFloat, _ col: Color) {
                    var p = Path(); p.move(to: a); p.addLine(to: b)
                    ctx.stroke(p, with: .color(col), style: StrokeStyle(lineWidth: w, lineCap: .round))
                }
                let rect = CGRect(x: ctr.x - r, y: ctr.y - r, width: 2 * r, height: 2 * r)
                ctx.fill(Path(ellipseIn: rect), with: .color(dark ? Color(red: 0.07, green: 0.13, blue: 0.25) : Color(white: 0.96)))
                ctx.stroke(Path(ellipseIn: rect.insetBy(dx: 1, dy: 1)), with: .color(fg.opacity(0.3)), lineWidth: 2)
                for i in 0..<60 {
                    let a = Double(i) * .pi / 30, major = i % 5 == 0
                    line(pt(a, r - (major ? 10 : 6)), pt(a, r - 4), major ? 1.8 : 0.8, fg.opacity(major ? 0.85 : 0.4))
                }
                for h in [12, 3, 6, 9] {
                    ctx.draw(Text("\(h)").font(.system(size: 11, weight: .semibold)).foregroundColor(fg.opacity(0.9)),
                             at: pt(Double(h) * .pi / 6, r - 20))
                }
                let ha = (Double(hour % 12) + Double(minute) / 60) * .pi / 6, ma = Double(minute) * .pi / 30
                line(ctr, pt(ha, r * 0.45), 4.5, fg)
                line(ctr, pt(ma, r * 0.68), 3, fg)
                ctx.fill(Path(ellipseIn: CGRect(x: ctr.x - 3.5, y: ctr.y - 3.5, width: 7, height: 7)), with: .color(Color.ccBlue))
            }
            if !caption.isEmpty {
                Text(caption).font(.system(size: 11, weight: .bold)).foregroundStyle(fg).multilineTextAlignment(.center).offset(y: 26)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("\(caption) \(String(format: "%02d:%02d", hour, minute))")
    }
}


/// Month grid for the Roster: flights and duty days at a glance; tapping a day shows it below.
struct RosterMonthCard: View {
    @Environment(AppStore.self) private var store
    @Binding var month: Date

    private var locale: Locale { Locale(identifier: store.settings.language.rawValue) }
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.locale = locale
        return c
    }
    private var title: String {
        month.formatted(Date.FormatStyle(timeZone: TimeZone(identifier: "UTC")!).year().month(.wide).locale(locale))
    }
    private var weekdays: [String] {
        let c = calendar, symbols = c.shortWeekdaySymbols, shift = c.firstWeekday - 1
        return Array(symbols[shift...] + symbols[..<shift])
    }
    private var cells: [Date?] {
        let c = calendar
        guard let range = c.range(of: .day, in: .month, for: month) else { return [] }
        let lead = (c.component(.weekday, from: month) - c.firstWeekday + 7) % 7
        var out: [Date?] = Array(repeating: nil, count: lead)
        for d in range { out.append(c.date(byAdding: .day, value: d - 1, to: month)) }
        return out
    }

    var body: some View {
        let flights = Dictionary(grouping: store.flights) { Fmt.ymd($0.departure, zone: store.zone($0.from)) }
            .mapValues { $0.sorted { $0.departure < $1.departure } }
        let arrivals = Dictionary(grouping: store.flights.filter { f in
            Fmt.ymd(store.estimatedEnd(f), zone: store.zone(f.to)) != Fmt.ymd(f.departure, zone: store.zone(f.from))
        }) { Fmt.ymd(store.estimatedEnd($0), zone: store.zone($0.to)) }
        let duties = Dictionary(grouping: store.duties, by: \.date)
        let layovers = layoverDays(duties: duties)
        let today = Fmt.ymd(Date(), zone: store.deviceZone)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
        return VStack(spacing: 6) {
            HStack {
                Button { step(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                    .accessibilityLabel("Previous month")
                Spacer()
                Text(title).font(.headline)
                Spacer()
                Button("Today") {
                    store.followUpcoming = false
                    store.rosterDay = today
                }
                .font(.subheadline.weight(.semibold)).frame(minWidth: 44, minHeight: 44)
                Button { step(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                    .accessibilityLabel("Next month")
            }
            .buttonStyle(.borderless)
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, name in
                    Text(name).font(.caption.weight(.semibold)).foregroundStyle(Color.ccMuted)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, date in
                    if let date {
                        let key = Fmt.ymd(date, zone: "UTC")
                        cell(date, key: key, flights: flights[key] ?? [], arrivals: arrivals[key] ?? [], duties: duties[key] ?? [], layover: layovers[key], today: key == today)
                    } else {
                        Color.clear.frame(minHeight: 62)
                    }
                }
            }
        }
        .padding(.horizontal, 8).padding(.bottom, 8)
        .foregroundStyle(Color.ccInk)
        .background(Color.ccCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func step(_ months: Int) {
        if let next = calendar.date(byAdding: .month, value: months, to: month) { month = next }
    }

    /// Days between an arrival at an outstation and the next departure from it.
    private func layoverDays(duties: [String: [Duty]]) -> [String: String] {
        let bases = Set(store.settings.codes(domestic: false) + store.settings.codes(domestic: true))
        let list = store.sortedFlights
        var out: [String: String] = [:]
        for i in list.indices.dropLast() {
            let a = list[i], b = list[i + 1]
            guard let arr = a.arrival, a.to == b.from, !bases.contains(a.to) else { continue }
            let first = Fmt.ymd(arr, zone: store.zone(a.to)), last = Fmt.ymd(b.departure, zone: store.zone(b.from))
            guard var day = Fmt.date(ymd: first) else { continue }
            while true {
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
                let key = Fmt.ymd(day, zone: "UTC")
                if key >= last { break }
                if duties[key] == nil { out[key] = a.to }
            }
        }
        return out
    }

    /// Departure time, plus the arrival time when zoomed in and the flight lands the same day.
    private func span(_ f: Flight, _ detailed: Bool) -> String {
        let dep = Fmt.time(f.departure, zone: store.shown(f.from))
        guard detailed, let a = f.arrival,
              Fmt.ymd(a, zone: store.zone(f.to)) == Fmt.ymd(f.departure, zone: store.zone(f.from)) else { return dep }
        return "\(dep)\n\(Fmt.time(a, zone: store.shown(f.to)))"
    }

    /// Three or more departures in a day are listed one row each: departure airport and time.
    private func isMultiLeg(_ flights: [Flight], _ arrivals: [Flight]) -> Bool { flights.count >= 3 && arrivals.isEmpty }

    /// Airport and time of the day's first event (departure, or arrival on a later date); layover days show the airport only.
    private func marker(_ flights: [Flight], _ arrivals: [Flight], _ duties: [Duty], _ layover: String?, detailed: Bool = false) -> (top: String, bottom: String?) {
        if flights.count == 2, arrivals.isEmpty, flights[0].from == flights[1].to, flights[0].to == flights[1].from {
            return ("\(flights[0].from)·\(flights[0].to)", span(flights[0], detailed))
        }
        var events: [(Date, String, String)] = flights.map { ($0.departure, $0.from, Fmt.time($0.departure, zone: store.shown($0.from))) }
        events += arrivals.map { f in (store.estimatedEnd(f), f.to, (f.arrival == nil ? "~" : "") + Fmt.time(store.estimatedEnd(f), zone: store.shown(f.to))) }
        events.sort { $0.0 < $1.0 }
        if let first = events.first {
            let time = detailed && flights.first?.departure == first.0 ? span(flights[0], true) : first.2
            return (first.1, time + (events.count > 1 ? "+\(events.count - 1)" : ""))
        }
        if let duty = duties.first { return (duty.code + (duties.count > 1 ? "+" : ""), nil) }
        if let layover { return (layover, nil) }
        return (" ", nil)
    }

    private func spoken(_ date: Date, flights: [Flight], arrivals: [Flight], duties: [Duty]) -> String {
        var parts: [String] = [Fmt.displayDate(date, zone: "UTC")]
        for f in flights {
            let time = Fmt.time(f.departure, zone: store.shown(f.from))
            parts.append("\(f.number) \(f.from) \(f.to) \(time)")
        }
        for f in arrivals {
            let time = f.arrival.map { Fmt.time($0, zone: store.shown(f.to)) } ?? ""
            parts.append("\(f.number) arrives \(f.to) \(time)")
        }
        for d in duties { parts.append(d.label) }
        return parts.joined(separator: ", ")
    }

    private func cell(_ date: Date, key: String, flights: [Flight], arrivals: [Flight], duties: [Duty], layover: String? = nil, today: Bool) -> some View {
        let hasFlight = !flights.isEmpty || !arrivals.isEmpty
        let selected = key == store.rosterDay
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let off = !hasFlight && duties.first?.category == "Off / leave"
        return Button {
            store.followUpcoming = false
            store.rosterDay = key
        } label: {
            VStack(spacing: 0) {
                Text("\(calendar.component(.day, from: date))")
                    .font(.callout.weight(today || selected ? .bold : .regular).monospacedDigit())
                if isMultiLeg(flights, arrivals) {
                    ForEach(flights) { f in
                        Text(verbatim: "\(f.from) \(Fmt.time(f.departure, zone: store.shown(f.from)))")
                            .font(.caption2.weight(.semibold).monospaced()).lineLimit(1).minimumScaleFactor(0.5)
                            .foregroundStyle(selected ? Color.white : Color.ccBlue)
                            .padding(.horizontal, 1)
                    }
                    Color.clear.frame(height: 4)
                } else {
                    let mark = marker(flights, arrivals, duties, layover, detailed: true)
                    Text(mark.top)
                        .font(.caption2.weight(.semibold).monospaced()).lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(selected ? Color.white : (hasFlight ? Color.ccBlue : (layover != nil && duties.isEmpty ? Color.ccBlue.opacity(0.6) : (off || duties.isEmpty ? Color.ccMuted : Color.orange))))
                    if let bottom = mark.bottom {
                        Text(bottom).font(.caption2.monospacedDigit()).lineSpacing(-1).lineLimit(2).minimumScaleFactor(0.5)
                            .foregroundStyle(selected ? Color.white.opacity(0.9) : Color.ccMuted)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 62)
            .foregroundStyle(selected ? Color.white : (off ? Color.ccMuted : Color.ccInk))
            .background(selected ? Color.ccBlue : (hasFlight ? Color.ccBlueSoft : Color.clear), in: shape)
            .overlay { if today && !selected { shape.stroke(Color.ccBlue, lineWidth: 1.5) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken(date, flights: flights, arrivals: arrivals, duties: duties) + (layover.map { ", layover \($0)" } ?? ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
