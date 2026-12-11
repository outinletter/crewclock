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

/// Route map drawing ported from FlightBoard: Pacific-centred equirectangular projection to unit coordinates
/// and great-circle arcs over Natural Earth 1:110m land (public domain), bundled with the app.
enum MapProjection {
    static let centerLongitude = 150.0
    static let topLatitude = 80.0, bottomLatitude = -58.0
    static func x(_ lon: Double) -> Double {
        var s = (lon - (centerLongitude - 180)).truncatingRemainder(dividingBy: 360)
        if s < 0 { s += 360 }
        return s / 360
    }
    static func y(_ lat: Double) -> Double { (topLatitude - lat) / (topLatitude - bottomLatitude) }
    /// Makes x continuous along a path (no jump across the seam); values may leave 0...1.
    static func unwrap(_ xs: [Double]) -> [Double] {
        var out: [Double] = []
        for x in xs {
            guard let last = out.last else { out.append(x); continue }
            var v = x
            while v - last > 0.5 { v -= 1 }
            while last - v > 0.5 { v += 1 }
            out.append(v)
        }
        return out
    }
    /// Points along the great circle between two coordinates.
    static func greatCircle(_ a: (lat: Double, lon: Double), _ b: (lat: Double, lon: Double), steps: Int = 48) -> [(lat: Double, lon: Double)] {
        func vec(_ p: (lat: Double, lon: Double)) -> (Double, Double, Double) {
            let la = p.lat * .pi / 180, lo = p.lon * .pi / 180
            return (cos(la) * cos(lo), cos(la) * sin(lo), sin(la))
        }
        let (ax, ay, az) = vec(a), (bx, by, bz) = vec(b)
        let d = acos(max(-1, min(1, ax * bx + ay * by + az * bz)))
        guard d > 1e-6 else { return [a, b] }
        return (0...steps).map { i in
            let f = Double(i) / Double(steps)
            let s1 = sin((1 - f) * d) / sin(d), s2 = sin(f * d) / sin(d)
            let x = s1 * ax + s2 * bx, y = s1 * ay + s2 * by, z = s1 * az + s2 * bz
            return (atan2(z, sqrt(x * x + y * y)) * 180 / .pi, atan2(y, x) * 180 / .pi)
        }
    }
    /// Land polygons in unit coordinates, unwrapped across the seam (computed once).
    static let land: [[CGPoint]] = {
        guard let url = Bundle.main.url(forResource: "world_land", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let polygons = try? JSONDecoder().decode([[[Double]]].self, from: data) else { return [] }
        return polygons.map { poly in
            let xs = unwrap(poly.map { x($0[0]) })
            return zip(xs, poly).map { CGPoint(x: $0, y: y($1[1])) }
        }
    }()
}

/// The routes flown, drawn like FlightBoard's route map and framed to fit them. The next flight's route is highlighted.
struct RouteMapCanvas: View {
    let flights: [Flight]
    let home: String

    var body: some View {
        let ocean = Color(red: 0x13 / 255, green: 0x26 / 255, blue: 0x4A / 255)
        let land = Color(red: 0x24 / 255, green: 0x41 / 255, blue: 0x6E / 255)
        let accent = Color(red: 0xE0 / 255, green: 0xC8 / 255, blue: 0xA8 / 255)
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(ocean))
            let homeX = AirportCoords.point(home).map { MapProjection.x($0.lon) } ?? 0.5
            /// Unit position of an airport, on the copy of the world nearest the base.
            func unit(_ code: String) -> CGPoint? {
                guard let c = AirportCoords.point(code) else { return nil }
                let x = MapProjection.x(c.lon)
                return CGPoint(x: x + (homeX - x).rounded(), y: MapProjection.y(c.lat))
            }
            func arc(_ from: String, _ to: String) -> [CGPoint]? {
                guard let a = AirportCoords.point(from), let b = AirportCoords.point(to), let start = unit(from) else { return nil }
                let points = MapProjection.greatCircle(a, b, steps: 32)
                let xs = MapProjection.unwrap([Double(start.x)] + points.dropFirst().map { MapProjection.x($0.lon) })
                return zip(xs, points).map { CGPoint(x: $0, y: MapProjection.y($1.lat)) }
            }
            var seen = Set<String>()
            let routes = flights.filter { seen.insert([$0.from, $0.to].sorted().joined(separator: "-")).inserted }
                .compactMap { arc($0.from, $0.to) }
            var visits: [String: Int] = [:]
            for f in flights { visits[f.from, default: 0] += 1; visits[f.to, default: 0] += 1 }
            let next = flights.filter { $0.departure > Date() }.min { $0.departure < $1.departure }

            // Fit every route, with the same scale in degrees on both axes so the map keeps its true proportions.
            let all = routes.flatMap { $0 } + [unit(home)].compactMap { $0 }
            let allX = all.map { Double($0.x) }, allY = all.map { Double($0.y) }
            let minX = allX.min() ?? homeX, maxX = allX.max() ?? homeX
            let minY = allY.min() ?? 0.3, maxY = allY.max() ?? 0.3
            let height = MapProjection.topLatitude - MapProjection.bottomLatitude
            let spanLon = max(45, (maxX - minX) * 360 * 1.18), spanLat = max(30, (maxY - minY) * height * 1.3)
            let perDegree = max(min(size.width / spanLon, size.height / spanLat), size.width / 360)
            let kx = perDegree * 360, ky = perDegree * height
            let midX = (minX + maxX) / 2
            var midY = (minY + maxY) / 2
            let half = size.height / 2 / ky
            midY = half < 0.5 ? min(max(midY, half), 1 - half) : 0.5
            func project(_ u: CGPoint) -> CGPoint {
                CGPoint(x: size.width / 2 + (u.x - midX) * kx, y: size.height / 2 + (u.y - midY) * ky)
            }
            func path(_ points: [CGPoint], shift: CGFloat, close: Bool) -> Path {
                var p = Path()
                for (i, pt) in points.enumerated() {
                    let q = project(CGPoint(x: pt.x + shift, y: pt.y))
                    if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
                }
                if close { p.closeSubpath() }
                return p
            }
            // Antarctica lies wholly below the framed latitudes and would only show as a stripe.
            for shape in MapProjection.land where shape.contains(where: { $0.y < 1 }) {
                for shift in [-1.0, 0, 1] { ctx.fill(path(shape, shift: shift, close: true), with: .color(land)) }
            }
            for route in routes { ctx.stroke(path(route, shift: 0, close: false), with: .color(accent.opacity(0.55)), lineWidth: 1.2) }
            if let next, let route = arc(next.from, next.to) {
                ctx.stroke(path(route, shift: 0, close: false), with: .color(accent), lineWidth: 2.8)
            }
            func dot(_ p: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)) }
            let highlighted = next.map { $0.to == home ? $0.from : $0.to }
            for code in visits.keys where code != home {
                if let u = unit(code) { ctx.fill(dot(project(u), code == highlighted ? 4 : 2.8), with: .color(accent)) }
            }
            // Names where they fit: the next destination first, then the most visited airports.
            var taken: [CGRect] = []
            if let u = unit(home) { let p = project(u); taken.append(CGRect(x: p.x - 20, y: p.y - 10, width: 40, height: 34)) }
            let order = [highlighted].compactMap { $0 } + visits.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
            let bounds = CGRect(origin: .zero, size: size)
            var named = Set<String>()
            for code in order where code != home && named.insert(code).inserted {
                guard let u = unit(code) else { continue }
                let p = project(u)
                // Above the dot, or to a side or below when that spot is taken (airports close to the base).
                let w = CGFloat(code.count) * 7 + 4
                let spots = [CGPoint(x: 0, y: -10), CGPoint(x: -w / 2 - 6, y: 0), CGPoint(x: w / 2 + 6, y: 0), CGPoint(x: 0, y: 11)]
                    .map { CGPoint(x: p.x + $0.x, y: p.y + $0.y) }
                func box(_ c: CGPoint) -> CGRect { CGRect(x: c.x - w / 2, y: c.y - 6.5, width: w, height: 13) }
                guard let spot = spots.first(where: { s in bounds.contains(box(s)) && !taken.contains { $0.intersects(box(s)) } }) else { continue }
                taken.append(box(spot))
                ctx.draw(Text(code).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundColor(.white), at: spot)
            }
            if let u = unit(home) {
                let p = project(u)
                ctx.fill(dot(p, 5.5), with: .color(accent))
                ctx.stroke(dot(p, 8.5), with: .color(accent.opacity(0.6)), lineWidth: 1.5)
                ctx.draw(Text(home).font(.system(size: 12, weight: .heavy, design: .monospaced)).foregroundColor(.white),
                         at: CGPoint(x: p.x, y: p.y + 17))
            }
        }
    }
}

/// Route map card: arcs between airports on a dark graticule, with a stat strip.
struct FlightMapCard: View {
    let flights: [Flight]
    let title: String
    let subtitle: LocalizedStringKey
    let home: String

    var body: some View {
        let stats = FlightStats(flights)
        VStack(alignment: .leading, spacing: 10) {
            Text("CrewClock").font(.headline).foregroundStyle(.white)
            Text(title).font(.system(size: 30, weight: .heavy)).foregroundStyle(.white)
            Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.6))
            RouteMapCanvas(flights: flights, home: home)
                .aspectRatio(1.7, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
        FlightMapCard(flights: scoped, title: title, subtitle: "My flights", home: store.home)
            .overlay(alignment: .topTrailing) {
                if let image {
                    ShareLink(item: Image(uiImage: image), preview: SharePreview("CrewClock flight map", image: Image(uiImage: image))) {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    // Without this the List makes the whole card a share button.
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Share picture")
                    .padding(8)
                }
            }
            .cardRow()
            .task(id: renderKey) { render() }
        summary.cardRow()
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
