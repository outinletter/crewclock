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

    /// Colleagues ordered by flights flown together; `since` limits the count to a period.
    static func people(_ duties: [IFlightDuty], now: Date = .now, since: Date? = nil) -> [CrewPerson] {
        let own = ownID(duties)
        let today = calendar.startOfDay(for: now)
        var out: [String: CrewPerson] = [:]
        for d in duties.sorted(by: isBefore) where d.isFlight {
            var seen = Set<String>()
            for m in d.crew where !m.crewId.isEmpty && m.crewId != own && seen.insert(m.crewId).inserted {
                var p = out[m.crewId] ?? CrewPerson(id: m.crewId, name: m.name, rank: m.rank)
                p.name = m.name; p.rank = m.rank
                if d.day >= today { p.ahead.append(d) }
                else if since.map({ d.day >= $0 }) ?? true { p.flown.insert(d, at: 0) }
                out[m.crewId] = p
            }
        }
        return out.values.sorted { a, b in
            if a.flown.count != b.flown.count { return a.flown.count > b.flown.count }
            let x = a.flown.first?.day ?? .distantPast, y = b.flown.first?.day ?? .distantPast
            return x != y ? x > y : a.name < b.name
        }
    }

    /// "3 flights · 11/20"; nothing for someone not flown with before.
    static func note(_ person: CrewPerson?) -> String? {
        guard let person, let last = person.flown.first else { return nil }
        return "\(LF("%d flights", person.flown.count)) · \(shortDay(last.day))"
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
        let crew = duty?.crew ?? []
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

/// One crew line. Tapping it unfolds the shared history underneath; one line per card is open at a time.
struct CrewRow: View {
    let crew: IFlightCrew
    var person: CrewPerson? = nil
    /// The flight this list belongs to: "next together" means after this one.
    var current: IFlightDuty? = nil
    @Binding var openID: String?
    /// Form for the iFlight list: ID next to the name, history under it.
    var compact = false
    @State private var showingAll = false

    private var next: IFlightDuty? { person?.next(after: current) }
    private var expandable: Bool { person.map { !$0.flown.isEmpty } == true || next != nil }
    private var isOpen: Bool { expandable && openID == crew.id }
    private var note: String? { CrewHistory.note(person) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if expandable {
                Button {
                    withoutRowAnimation { openID = isOpen ? nil : crew.id; showingAll = false }
                } label: { line }
                    .buttonStyle(.borderless)
                    .accessibilityHint(L("Crew history"))
            } else {
                line
            }
            if isOpen { history }
        }
        .sensoryFeedback(.selection, trigger: isOpen)
    }

    @ViewBuilder private var line: some View {
        if compact { compactRow } else { row }
    }

    private var history: some View {
        let flown = person?.flown ?? []
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(showingAll ? flown : Array(flown.prefix(3))) { d in
                HStack(spacing: 10) {
                    Text(CrewHistory.shortDay(d.day)).monospacedDigit().frame(width: 64, alignment: .leading)
                    Text(d.code).fontWeight(.semibold)
                    Spacer(minLength: 4)
                    if let leg = d.legTimes { Text("\(leg.from) → \(leg.to)").monospaced() }
                }
            }
            if flown.count > 3 && !showingAll {
                Button { withoutRowAnimation { showingAll = true } } label: {
                    Text(LF("View all %d", flown.count)).fontWeight(.semibold)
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

    private var badge: some View {
        Text(crew.pic.isEmpty ? crew.rank : crew.pic)
            .font(.caption.weight(.bold).monospaced())
            .frame(width: 40, height: 24)
            .background(Color.ccBlueSoft, in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(Color.ccBlue)
    }

    private var chevron: some View {
        Image(systemName: isOpen ? "chevron.up" : "chevron.down")
            .font(.caption.weight(.semibold)).foregroundStyle(Color.ccMuted)
            .frame(width: 14)
            .opacity(expandable ? 1 : 0)
            .accessibilityHidden(true)
    }

    private var compactRow: some View {
        HStack(spacing: 10) {
            badge
            VStack(alignment: .leading, spacing: 2) {
                (Text(crew.name).font(.subheadline.weight(.semibold)).foregroundColor(Color.ccInk)
                 + Text("  \(crew.crewId)").font(.subheadline.monospacedDigit()).foregroundColor(Color.ccMuted))
                    .lineLimit(2)
                if let note { Text(note).font(.caption.monospacedDigit()).foregroundStyle(Color.ccBlue) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            chevron
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var row: some View {
        HStack(spacing: 10) {
            badge
            VStack(alignment: .leading, spacing: 1) {
                (Text(crew.name).font(.subheadline.weight(.semibold)).foregroundColor(Color.ccInk)
                 + Text(Lang.isKo && crew.localName?.isEmpty == false ? " (\(crew.localName!))" : "").font(.subheadline).foregroundColor(Color.ccMuted))
                    .fixedSize(horizontal: false, vertical: true)
                if let note { Text(note).font(.caption).foregroundStyle(Color.ccMuted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            (Text(crew.crewId).font(.subheadline.monospacedDigit()).foregroundColor(Color.ccInk)
             + Text(crew.workType.isEmpty ? "" : " (\(crew.workType))").font(.caption).foregroundColor(Color.ccMuted))
                .fixedSize()
            chevron
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// Everything flown with one colleague.
struct CrewHistoryView: View {
    let crewID: String
    let name: String

    var body: some View {
        let person = CrewHistory.people(IFlightModel.loadCache().duties).first { $0.id == crewID }
        List {
            Section {
                LabeledContent(L("Employee ID"), value: crewID)
                LabeledContent(L("Flown together"), value: LF("%d flights", person?.flown.count ?? 0))
                if let last = person?.flown.first { LabeledContent(L("Last flown"), value: "\(CrewHistory.shortDay(last.day)) · \(last.code)") }
                if let next = person?.next() { LabeledContent(L("Next together"), value: "\(CrewHistory.shortDay(next.day)) · \(next.code)") }
            }
            if let flown = person?.flown, !flown.isEmpty {
                Section(L("Flights")) {
                    ForEach(flown) { d in
                        HStack(spacing: 10) {
                            Text(CrewHistory.shortDay(d.day)).monospacedDigit().frame(width: 72, alignment: .leading)
                            Text(d.code).fontWeight(.semibold)
                            Spacer()
                            if let leg = d.legTimes { Text("\(leg.from) → \(leg.to)").monospaced() }
                        }
                        .font(.subheadline)
                    }
                }
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The "Crew" tab of the iFlight screen: who the user has flown with most.
struct CrewStatsList: View {
    let duties: [IFlightDuty]
    let search: String
    @State private var thisYear = false
    @State private var rank = ""

    var body: some View {
        let start = thisYear ? CrewHistory.calendar.dateInterval(of: .year, for: .now)?.start : nil
        let all = CrewHistory.people(duties, since: start)
        let ranks = Set(all.map(\.rank)).filter { !$0.isEmpty }.sorted()
        let query = search.trimmingCharacters(in: .whitespaces).uppercased()
        let shown = all.filter { p in
            (rank.isEmpty || p.rank == rank) && (query.isEmpty || p.name.uppercased().contains(query) || p.id.contains(query))
        }
        List {
            Section {
                Picker(L("Period"), selection: $thisYear) {
                    Text(L("All time")).tag(false); Text(L("This year")).tag(true)
                }
                .pickerStyle(.segmented)
                Picker(L("Rank"), selection: $rank) {
                    Text(L("All ranks")).tag("")
                    ForEach(ranks, id: \.self) { Text($0).tag($0) }
                }
            }
            Section(LF("%d crew", shown.count)) {
                if shown.isEmpty { Text(L("No crew records")).foregroundStyle(Color.ccMuted) }
                ForEach(shown) { p in
                    NavigationLink { CrewHistoryView(crewID: p.id, name: p.name) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(.subheadline.weight(.semibold))
                                Text("\(p.rank) · \(p.id)").font(.caption).foregroundStyle(Color.ccMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(LF("%d flights", p.flown.count)).font(.subheadline.monospacedDigit().weight(.semibold))
                                if let last = p.flown.first { Text(CrewHistory.shortDay(last.day)).font(.caption).foregroundStyle(Color.ccMuted) }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }
}
