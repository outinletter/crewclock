import SwiftUI

extension IFlightModel {
    /// Aircraft type of this flight from the iFlight cache, shown as 789 / 781 (78P is the 787-9, 787-10 is 781).
    @MainActor static func savedAircraft(for flight: Flight) -> String? {
        let cache = IFlightModel.loadCache()
        let raw = cache.duties.first { d in
            d.isFlight && !d.aircraft.isEmpty && d.code.replacingOccurrences(of: " ", with: "") == flight.number.replacingOccurrences(of: " ", with: "")
                && abs(d.day.timeIntervalSince(flight.departure)) < 36 * 3600
        }?.aircraft.uppercased()
        guard let raw else { return nil }
        switch raw {
        case "78P", "787-9", "7879": return "789"
        case "787-10", "78710", "78X": return "781"
        default: return raw
        }
    }

    /// Crew saved by the iFlight sync for this flight, if any (read-only, from the on-device cache).
    @MainActor static func savedCrew(for flight: Flight) -> [IFlightCrew] { savedDuty(for: flight)?.crew ?? [] }

    @MainActor static func savedDuty(for flight: Flight) -> IFlightDuty? {
        IFlightModel.loadCache().duties.first { d in
            d.isFlight && d.code.replacingOccurrences(of: " ", with: "") == flight.number.replacingOccurrences(of: " ", with: "")
                && abs(d.day.timeIntervalSince(flight.departure)) < 36 * 3600
        }
    }
}

extension Array where Element == IFlightCrew {
    /// P1, P2, then F1, F2, then everyone else; positioning crew after the operating crew. Ties keep the portal's order.
    var byPosition: [IFlightCrew] {
        func key(_ c: IFlightCrew) -> (Int, Int, String) {
            (c.workType.isEmpty || c.workType == "FLY" ? 0 : 1, c.pic.hasPrefix("P") ? 0 : c.pic.hasPrefix("F") ? 1 : 2, c.pic)
        }
        return enumerated().sorted { a, b in
            let x = key(a.element), y = key(b.element)
            return x == y ? a.offset < b.offset : x < y
        }.map(\.element)
    }
}

// MARK: - Crew history (from the on-device iFlight cache; nothing is sent or exported)

/// One colleague and the flights shared with the user.
struct CrewPerson: Identifiable {
    let id: String
    var name: String
    var rank: String
    /// Flights already flown together, newest first.
    var flown: [IFlightDuty] = []
    /// Saved flights still to come with this person, soonest first.
    var ahead: [IFlightDuty] = []

    /// Position by flights flown together (1 = most), 0 for someone not flown with yet.
    var place = 0
    /// Trips flown together in the calendar year of `now`.
    func tripsThisYear(_ now: Date = .now) -> Int {
        let year = CrewHistory.calendar.component(.year, from: now)
        return trips.filter { CrewHistory.calendar.component(.year, from: $0[0].day) == year }.count
    }

    /// Flown flights grouped by trip (a round trip counts once), newest trip first; legs in flying order.
    var trips: [[IFlightDuty]] {
        var order: [String] = [], legs: [String: [IFlightDuty]] = [:]
        for d in flown {
            let key = CrewHistory.tripKey(d)
            if legs[key] == nil { order.append(key) }
            legs[key, default: []].insert(d, at: 0)
        }
        return order.compactMap { legs[$0] }
    }

    /// Earlier trips flown together, not counting the trip being looked at.
    func tripsBefore(_ current: IFlightDuty?) -> Int {
        guard let current else { return trips.count }
        let own = CrewHistory.tripKey(current)
        return trips.filter { CrewHistory.tripKey($0[0]) != own && CrewHistory.isBefore($0[0], current) }.count
    }

    /// The first of them later than the flight being looked at (or the soonest, with none given).
    func next(after current: IFlightDuty? = nil) -> IFlightDuty? {
        guard let current else { return ahead.first }
        return ahead.first { $0.id != current.id && CrewHistory.isBefore(current, $0) }
    }
}

enum CrewHistory {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return c
    }

    /// Outbound and return share the portal's pairing code.
    static func tripKey(_ d: IFlightDuty) -> String { d.pairingCode.isEmpty ? d.id : d.pairingCode }

    /// Order of two flights: by day, then departure time for legs on the same day.
    static func isBefore(_ a: IFlightDuty, _ b: IFlightDuty) -> Bool {
        func time(_ d: IFlightDuty) -> Int {
            let t = (d.legTimes?.departs ?? "").split(separator: ":").compactMap { Int($0) }
            return t.count == 2 ? t[0] * 60 + t[1] : 0
        }
        return a.day != b.day ? a.day < b.day : time(a) < time(b)
    }

    /// The user is the one on (nearly) every saved crew list.
    static func ownID(_ duties: [IFlightDuty]) -> String? {
        let lists = duties.filter { $0.isFlight && !$0.crew.isEmpty }
        var count: [String: Int] = [:]
        for d in lists { for id in Set(d.crew.map(\.crewId)) where !id.isEmpty { count[id, default: 0] += 1 } }
        guard let top = count.max(by: { $0.value < $1.value }), top.value >= 3, top.value * 10 >= lists.count * 8 else { return nil }
        return top.key
    }

    /// Colleagues ordered by trips flown together.
    static func people(_ duties: [IFlightDuty], now: Date = .now) -> [CrewPerson] {
        let own = ownID(duties)
        let today = calendar.startOfDay(for: now)
        var out: [String: CrewPerson] = [:]
        for d in duties.sorted(by: isBefore) where d.isFlight {
            var seen = Set<String>()
            for m in d.crew where !m.crewId.isEmpty && m.crewId != own && seen.insert(m.crewId).inserted {
                var p = out[m.crewId] ?? CrewPerson(id: m.crewId, name: m.name, rank: m.rank)
                p.name = m.name; p.rank = m.rank
                if d.day >= today { p.ahead.append(d) }
                else { p.flown.insert(d, at: 0) }
                out[m.crewId] = p
            }
        }
        var sorted = out.values.sorted { a, b in
            let m = a.trips.count, n = b.trips.count
            if m != n { return m > n }
            let x = a.flown.first?.day ?? .distantPast, y = b.flown.first?.day ?? .distantPast
            return x != y ? x > y : a.name < b.name
        }
        for i in sorted.indices where !sorted[i].flown.isEmpty { sorted[i].place = i + 1 }
        return sorted
    }

    /// "KE031·032" for the legs of one trip.
    static func tripCodes(_ legs: [IFlightDuty]) -> String {
        let codes = legs.map { $0.code.replacingOccurrences(of: " ", with: "") }
        guard let first = codes.first else { return "" }
        let airline = String(first.prefix(2))
        return ([first] + codes.dropFirst().map { $0.hasPrefix(airline) ? String($0.dropFirst(2)) : $0 }).joined(separator: "·")
    }

    /// The pairing's route, e.g. "ICN-DFW-ICN".
    static func tripRoute(_ legs: [IFlightDuty]) -> String {
        if let route = legs.first?.route, !route.isEmpty { return route }
        let stations = legs.compactMap(\.legTimes)
        return ((stations.first.map { [$0.from] } ?? []) + stations.map(\.to)).joined(separator: "-")
    }

    /// "11/20", with the year for other years.
    static func shortDay(_ date: Date, now: Date = .now) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let md = "\(c.month ?? 0)/\(c.day ?? 0)"
        return c.year == calendar.component(.year, from: now) ? md : "\((c.year ?? 0) % 100).\(md)"
    }
}

// MARK: - Views

/// Crew list inside the flight card area; hidden when no crew has been synced.
struct FlightCrewCard: View {
    let flight: Flight
    @State private var openID: String?
    var body: some View {
        let duty = IFlightModel.savedDuty(for: flight)
        let crew = (duty?.crew ?? []).byPosition
        if !crew.isEmpty {
            let cache = IFlightModel.loadCache().duties
            let own = CrewHistory.ownID(cache)
            let history = Dictionary(CrewHistory.people(cache).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Crew · \(flight.number)")
                    VStack(spacing: 0) {
                        ForEach(Array(crew.enumerated()), id: \.element.id) { i, c in
                            if i > 0 { Divider() }
                            CrewRow(crew: c, person: c.crewId == own ? nil : history[c.crewId], current: duty, openID: $openID)
                                .padding(.vertical, 3)
                        }
                    }
                }
            }
        }
    }
}

/// For anything that changes the height of a list row: an animated resize makes the whole card jump and
/// the new content overlap the line above, so the change is applied at once.
func withoutRowAnimation(_ change: () -> Void) {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction, change)
}

/// Pressing shows a light background; the line itself never fades, which read as a flicker.
struct CrewRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.ccBlueSoft.opacity(configuration.isPressed ? 0.6 : 0), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// One crew line. Tapping it unfolds the shared history underneath; one line per card is open at a time.
struct CrewRow: View {
    let crew: IFlightCrew
    var person: CrewPerson? = nil
    /// The flight this list belongs to: "next together" means after this one.
    var current: IFlightDuty? = nil
    @Binding var openID: String?
    @State private var showingAll = false

    private var next: IFlightDuty? { person?.next(after: current) }
    private var expandable: Bool { person.map { !$0.flown.isEmpty } == true || next != nil }
    private var isOpen: Bool { expandable && openID == crew.id }
    /// "(3×)" after the name when this person was flown with before; empty otherwise.
    private var times: String {
        let n = person?.tripsBefore(current) ?? 0
        return n > 0 ? "  " + LF("(%d×)", n) : ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if expandable {
                line
                    .onTapGesture { withoutRowAnimation { openID = isOpen ? nil : crew.id; showingAll = false } }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(L("Crew history"))
            } else {
                line
            }
            if isOpen { history }
        }
        .sensoryFeedback(.selection, trigger: isOpen)
    }

    private var history: some View {
        let trips = person?.trips ?? []
        return VStack(alignment: .leading, spacing: 6) {
            if let person, !trips.isEmpty {
                HStack(alignment: .top, spacing: 0) {
                    stat(L("Together"), LF("%d×", trips.count))
                    stat(L("This year"), LF("%d×", person.tripsThisYear()))
                    stat(L("Place"), LF("#%d", person.place))
                    if !person.rank.isEmpty { stat(L("Rank"), person.rank) }
                }
                .padding(.bottom, 4)
            }
            ForEach(showingAll ? trips : Array(trips.prefix(3)), id: \.first?.id) { legs in
                HStack(spacing: 10) {
                    Text(CrewHistory.shortDay(legs[0].day)).monospacedDigit().frame(width: 52, alignment: .leading)
                    Text(CrewHistory.tripCodes(legs)).fontWeight(.semibold)
                    Spacer(minLength: 4)
                    Text(CrewHistory.tripRoute(legs)).monospaced()
                }
                .lineLimit(1).minimumScaleFactor(0.7)
            }
            if trips.count > 3 && !showingAll {
                Button { withoutRowAnimation { showingAll = true } } label: {
                    Text(LF("View all %d", trips.count)).fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
            }
            if let next { Text("\(L("Next together")) \(CrewHistory.shortDay(next.day)) · \(next.code)").foregroundStyle(Color.ccBlue) }
        }
        .font(.caption)
        .foregroundStyle(Color.ccInk)
        .padding(10)
        .background(Color.ccBlueSoft.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .padding(.leading, 50)
        .padding(.bottom, 6)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(Color.ccMuted)
            Text(value).font(.subheadline.weight(.bold).monospacedDigit())
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var badge: some View {
        Text(crew.pic.isEmpty ? crew.rank : crew.pic)
            .font(.caption.weight(.bold).monospaced())
            .frame(width: 40, height: 24)
            .background(operating ? Color.ccBlueSoft : Color.ccMuted.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(operating ? Color.ccBlue : Color.ccMuted)
    }

    private var operating: Bool { crew.workType.isEmpty || crew.workType == "FLY" }

    private var chevron: some View {
        Image(systemName: isOpen ? "chevron.up" : "chevron.down")
            .font(.caption.weight(.semibold)).foregroundStyle(Color.ccMuted)
            .frame(width: 14)
            .opacity(expandable ? 1 : 0)
            .accessibilityHidden(true)
    }

    /// Position, name with the times flown together, employee ID at the right edge, fold-out arrow.
    private var line: some View {
        HStack(spacing: 8) {
            badge
            (Text(crew.name).font(.subheadline.weight(.semibold)).foregroundColor(Color.ccInk)
             + Text(Lang.isKo && crew.localName?.isEmpty == false ? " (\(crew.localName!))" : "").font(.subheadline).foregroundColor(Color.ccMuted)
             + Text(times).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundColor(Color.ccBlue))
                .lineLimit(2).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(crew.crewId).font(.subheadline.monospacedDigit()).foregroundStyle(Color.ccMuted)
                .fixedSize()
            chevron
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}
