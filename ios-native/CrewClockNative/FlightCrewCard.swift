import SwiftUI

extension IFlightModel {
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
                    ForEach(crew) { c in
                        HStack(spacing: 10) {
                            Text(c.pic.isEmpty ? c.rank : c.pic)
                                .font(.caption.weight(.bold).monospaced())
                                .frame(width: 40, height: 28)
                                .background(Color.ccBlueSoft, in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(Color.ccBlue)
                            Text(c.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ccInk)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(c.crewId).font(.subheadline.monospacedDigit()).foregroundStyle(Color.ccInk)
                                Text(c.workType).font(.caption).foregroundStyle(Color.ccMuted)
                            }
                            .fixedSize()
                        }
                    }
                }
            }
        }
    }
}
