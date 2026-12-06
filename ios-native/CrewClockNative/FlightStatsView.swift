import SwiftUI

/// Offline airport coordinates (lat, lon) bundled from airportsdata.
enum AirportCoords {
    static let table: [String: [Double]] = {
        guard let url = Bundle.main.url(forResource: "airport_coords", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let dict = try? JSONDecoder().decode([String: [Double]].self, from: data) else { return [:] }
        return dict
    }()
    static let cities: [String: String] = {
        guard let url = Bundle.main.url(forResource: "airport_cities", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return dict
    }()
    static func city(_ code: String) -> String? { cities[code.uppercased()] }
    static func point(_ code: String) -> (lat: Double, lon: Double)? {
        guard let v = table[code.uppercased()], v.count == 2 else { return nil }
        return (v[0], v[1])
    }
    static func km(_ a: String, _ b: String) -> Double {
        guard let p = point(a), let q = point(b) else { return 0 }
        let r = 6371.0, rad = Double.pi / 180
        let dLat = (q.lat - p.lat) * rad, dLon = (q.lon - p.lon) * rad
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(p.lat * rad) * cos(q.lat * rad) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }
}

struct FlightStats {
    var flights = 0
    var destinations = 0
    var km = 0
    var blockMinutes = 0

    init(_ list: [Flight]) {
        flights = list.count
        destinations = Set(list.flatMap { [$0.from, $0.to] }).count
        km = Int(list.reduce(0) { $0 + AirportCoords.km($1.from, $1.to) })
        blockMinutes = list.reduce(0) { $0 + Int(max(0, ($1.arrival ?? $1.departure).timeIntervalSince($1.departure) / 60)) }
    }
    var blockText: String { "\(blockMinutes / 60)h \(String(format: "%02d", blockMinutes % 60))m" }
}

/// Route map card: arcs between airports on a dark graticule, with a stat strip.
struct FlightMapCard: View {
    let flights: [Flight]
    let title: String
    let subtitle: LocalizedStringKey
    let home: String

    /// Longitude of the base station; the map is centred on it so Europe falls to the left and the Americas to the right.
    private var centerLon: Double { AirportCoords.point(home)?.lon ?? 0 }

    private func wrapped(_ lon: Double) -> Double {
        var d = (lon - centerLon).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }

    /// Vertical extent fitted to the airports actually flown, so the map is not mostly empty.
    private var latRange: (top: Double, span: Double) {
        let lats = flights.flatMap { [$0.from, $0.to] }.compactMap { AirportCoords.point($0)?.lat }
        guard let lo = lats.min(), let hi = lats.max() else { return (80, 140) }
        var top = min(80, hi + 14), bottom = max(-60, lo - 14)
        if top - bottom < 45 { let mid = (top + bottom) / 2; top = min(80, mid + 22.5); bottom = max(-60, top - 45) }
        return (top, max(45, top - bottom))
    }

    private func project(_ p: (lat: Double, lon: Double), _ size: CGSize) -> CGPoint {
        let r = latRange
        return CGPoint(x: (wrapped(p.lon) + 180) / 360 * size.width, y: (r.top - p.lat) / r.span * size.height)
    }

    private var routes: [(String, String)] {
        var seen = Set<String>(); var out: [(String, String)] = []
        for f in flights {
            let key = [f.from, f.to].sorted().joined(separator: "-")
            if seen.insert(key).inserted { out.append((f.from, f.to)) }
        }
        return out
    }

    private struct Dot { let code: String; let point: CGPoint; let showLabel: Bool }

    /// Dots for every airport; labels are dropped where they would overlap an earlier one (home first).
    private func labelled(_ size: CGSize) -> [Dot] {
        let codes = Set(flights.flatMap { [$0.from, $0.to] }).sorted { a, b in a == home ? true : (b == home ? false : a < b) }
        var placed: [CGPoint] = []
        var out: [Dot] = []
        for code in codes {
            guard let p = AirportCoords.point(code) else { continue }
            let pt = project(p, size)
            let clash = placed.contains { hypot($0.x - pt.x, $0.y - pt.y) < 26 }
            if !clash { placed.append(pt) }
            out.append(Dot(code: code, point: pt, showLabel: !clash))
        }
        return out
    }

    var body: some View {
        let stats = FlightStats(flights)
        VStack(alignment: .leading, spacing: 10) {
            Text("CrewClock").font(.headline).foregroundStyle(.white)
            Text(title).font(.system(size: 30, weight: .heavy)).foregroundStyle(.white)
            Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.6))
            GeometryReader { geo in
                let size = geo.size
                ZStack {
                    Path { p in
                        for lon in stride(from: -150.0, through: 150, by: 30) {
                            let x = (wrapped(lon + (centerLon / 30).rounded() * 30) + 180) / 360 * size.width
                            p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                        }
                        for lat in stride(from: -60.0, through: 60, by: 30) {
                            let y = (80 - lat) / 140 * size.height
                            p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                        }
                    }
                    .stroke(Color.white.opacity(0.07), lineWidth: 0.5)
                    ForEach(Array(routes.enumerated()), id: \.offset) { _, r in
                        if let a = AirportCoords.point(r.0), let b = AirportCoords.point(r.1) {
                            let pa = project(a, size), pb = project(b, size)
                            let lift = min(size.height * 0.5, hypot(pb.x - pa.x, pb.y - pa.y) * 0.35)
                            Path { p in
                                p.move(to: pa)
                                p.addQuadCurve(to: pb, control: CGPoint(x: (pa.x + pb.x) / 2, y: min(pa.y, pb.y) - lift))
                            }
                            .stroke(Color(red: 0.4, green: 0.65, blue: 1), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                        }
                    }
                    ForEach(labelled(size), id: \.code) { item in
                        let isHome = item.code == home
                        Circle().fill(isHome ? Color(red: 0.6, green: 0.9, blue: 0.3) : .white)
                            .frame(width: isHome ? 10 : 6, height: isHome ? 10 : 6)
                            .position(item.point)
                        if item.showLabel {
                            Text(item.code).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                                .position(x: item.point.x, y: item.point.y + 10)
                        }
                    }
                }
            }
            .aspectRatio(2.2, contentMode: .fit)
            HStack {
                stat("\(stats.flights)", "FLIGHTS")
                stat("\(stats.destinations)", "AIRPORTS")
                stat(stats.km.formatted(), "KM")
                stat(stats.blockText, "BLOCK")
            }
            .padding(.vertical, 10).padding(.horizontal, 6)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(red: 0.4, green: 0.65, blue: 1).opacity(0.6), lineWidth: 1.5))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) flight map: \(stats.flights) flights, \(stats.destinations) airports, \(stats.km) kilometres, block time \(stats.blockText)")
        .padding(18)
        .background(LinearGradient(colors: [Color(red: 0.13, green: 0.2, blue: 0.4), Color(red: 0.05, green: 0.09, blue: 0.2)],
                                   startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func stat(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 17, weight: .bold).monospacedDigit()).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(label).font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
    }
}

/// Roster-page statistics: route map plus month / year / all-time totals and this flight's share.
struct FlightStatsSection: View {
    @Environment(AppStore.self) private var store
    let day: Date
    let dayFlights: [Flight]
    @State private var period = 0
    @State private var includePlanned = true
    @State private var image: UIImage?

    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    private func inPeriod(_ f: Flight, _ p: Int) -> Bool {
        guard includePlanned || f.departure <= Date() else { return false }
        switch p {
        case 0: return cal.isDate(f.departure, equalTo: day, toGranularity: .month)
        case 1: return cal.isDate(f.departure, equalTo: day, toGranularity: .year)
        default: return true
        }
    }

    private var scoped: [Flight] { store.flights.filter { inPeriod($0, period) } }
    private var title: String {
        switch period {
        case 0: return Fmt.format(day, "MMMM yyyy", zone: "UTC")
        case 1: return Fmt.format(day, "yyyy", zone: "UTC")
        default: return "All time"
        }
    }

    var body: some View {
        Picker("Period", selection: $period) {
            Text("Month").tag(0); Text("Year").tag(1); Text("All time").tag(2)
        }
        .pickerStyle(.segmented).cardRow()
        Toggle("Include planned flights", isOn: $includePlanned).padding(.horizontal, 4).cardRow()
        FlightMapCard(flights: scoped, title: title, subtitle: "My flights", home: store.home).cardRow()
            .task(id: renderKey) { render() }
        summary.cardRow()
        if let image {
            ShareLink(item: Image(uiImage: image), preview: SharePreview("CrewClock flight map", image: Image(uiImage: image))) {
                Label("Share picture", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent).cardRow()
        }
    }

    private var renderKey: String { "\(period)-\(includePlanned)-\(scoped.count)-\(title)" }

    @MainActor private func render() {
        let renderer = ImageRenderer(content:
            FlightMapCard(flights: scoped, title: title, subtitle: "My flights", home: store.home)
                .frame(width: 360).environment(\.colorScheme, .dark))
        renderer.scale = 3
        image = renderer.uiImage
    }

    @ViewBuilder private var summary: some View {
        let month = FlightStats(store.flights.filter { cal.isDate($0.departure, equalTo: day, toGranularity: .month) && (includePlanned || $0.departure <= Date()) })
        let year = FlightStats(store.flights.filter { cal.isDate($0.departure, equalTo: day, toGranularity: .year) && (includePlanned || $0.departure <= Date()) })
        VStack(alignment: .leading, spacing: 8) {
            ForEach(dayFlights) { f in
                let s = FlightStats([f])
                HStack {
                    Image(systemName: "airplane").foregroundStyle(Color.ccBlue)
                    Text("\(f.number) · \(f.from) → \(f.to)").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(s.blockText) · \(s.km.formatted()) km").font(.subheadline.monospacedDigit()).foregroundStyle(Color.ccMuted)
                }
            }
            if period != 0 { row("This month", month.blockText, "\(month.flights) flights") }
            if period != 1 { row("This year", year.blockText, "\(year.flights) flights") }
        }
        .foregroundStyle(Color.ccInk)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.ccCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func row(_ label: LocalizedStringKey, _ value: String, _ detail: LocalizedStringKey) -> some View {
        HStack {
            Text(label).font(.subheadline)
            Spacer()
            Text(value).font(.headline.monospacedDigit())
            Text(detail).font(.caption).foregroundStyle(Color.ccMuted)
        }
    }
}

/// Statistics as its own screen (opened from the Roster toolbar).
struct FlightStatsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    let day: Date
    let dayFlights: [Flight]
    /// Flight closest to the current date (past or upcoming); statistics open on its month, year and route.
    private var nearest: Flight? {
        let now = Date()
        return store.flights.min { abs($0.departure.timeIntervalSince(now)) < abs($1.departure.timeIntervalSince(now)) }
    }
    var body: some View {
        NavigationStack {
            List {
                if let f = nearest { FlightStatsSection(day: f.departure, dayFlights: [f]) }
                else { FlightStatsSection(day: day, dayFlights: dayFlights) }
            }
                .listStyle(.insetGrouped).scrollContentBackground(.hidden).screenBackground()
                .navigationTitle("Flight statistics")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDragIndicator(.visible)
    }
}
