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
    @MainActor static func savedCrew(for flight: Flight) -> [IFlightCrew] {
        let cache = IFlightModel.loadCache()
        return cache.duties.first { d in
            d.isFlight && d.code.replacingOccurrences(of: " ", with: "") == flight.number.replacingOccurrences(of: " ", with: "")
                && abs(d.day.timeIntervalSince(flight.departure)) < 36 * 3600
        }?.crew ?? []
    }
}

/// Crew list inside the flight card area; hidden when no crew has been synced.
struct FlightCrewCard: View {
    let flight: Flight
    var body: some View {
        let crew = IFlightModel.savedCrew(for: flight)
        if !crew.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Crew · \(flight.number)")
                    VStack(spacing: 0) {
                        ForEach(Array(crew.enumerated()), id: \.element.id) { i, c in
                            if i > 0 { Divider() }
                            CrewRow(crew: c).padding(.vertical, 3)
                        }
                    }
                }
            }
        }
    }
}

/// One crew line: position badge, name (with Korean name when synced), right-aligned ID and duty type.
struct CrewRow: View {
    let crew: IFlightCrew
    var body: some View {
        HStack(spacing: 10) {
            Text(crew.pic.isEmpty ? crew.rank : crew.pic)
                .font(.caption.weight(.bold).monospaced())
                .frame(width: 40, height: 24)
                .background(Color.ccBlueSoft, in: RoundedRectangle(cornerRadius: 6))
                .foregroundStyle(Color.ccBlue)
            (Text(crew.name).font(.subheadline.weight(.semibold)).foregroundColor(Color.ccInk)
             + Text(Lang.isKo && crew.localName?.isEmpty == false ? " (\(crew.localName!))" : "").font(.subheadline).foregroundColor(Color.ccMuted))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            (Text(crew.crewId).font(.subheadline.monospacedDigit()).foregroundColor(Color.ccInk)
             + Text(crew.workType.isEmpty ? "" : " (\(crew.workType))").font(.caption).foregroundColor(Color.ccMuted))
                .fixedSize()
        }
        .frame(minHeight: 28)
    }
}
