import SwiftUI
import WebKit

// Experimental: sign in to the KE iFlight Crew Web Portal in an in-app web view
// (Okta Verify approves the sign-in). After sign-in the app reads this month and
// next month from the portal's own JSON calls, fetches each flight's crew list and
// keeps everything on the device for offline lookup. Crew phone numbers are not stored.

private let portalURL = URL(string: "https://iflightke.ibsplc.aero/iflight-cwp/web/getMainPage")!

struct IFlightCrew: Codable, Hashable, Identifiable {
    var id: String { crewId + rank }
    let name, crewId, rank, pic, workType, role: String
    var localName: String? = nil
}

struct IFlightDuty: Codable, Hashable, Identifiable {
    var id: String { "\(legId)-\(allocationId)" }
    let day: Date
    let code: String
    let itemType: String
    let text: String
    let departure: String
    let arrival: String
    let reportTime: String
    let pairingCode: String
    let route: String
    let aircraft: String
    let workType: String
    let legId: Int
    let allocationId: Int
    var crew: [IFlightCrew] = []
    /// Portal day of the arrival half, for a flight the portal listed as two entries.
    var arrivalDay: Date? = nil
    var isFlight: Bool { itemType == "FLT" }
}

extension IFlightDuty {
    /// "ICN 22:41 - YVR 15:57" as (from, departure time, to, arrival time); either time may be missing.
    var legTimes: (from: String, departs: String?, to: String, arrives: String?)? {
        let pattern = #"([A-Z]{3})\s+(?:(\d{1,2}:\d{2}))?\s*-\s*([A-Z]{3})(?:\s+(\d{1,2}:\d{2}))?"#
        guard let rx = try? NSRegularExpression(pattern: pattern),
              let m = rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func group(_ i: Int) -> String? { Range(m.range(at: i), in: text).map { String(text[$0]) } }
        guard let from = group(1), let to = group(3) else { return nil }
        return (from, group(2), to, group(4))
    }

    /// A flight crossing midnight comes as a departure-only and an arrival-only entry with the same leg: join them.
    static func joiningSplitLegs(_ list: [IFlightDuty]) -> [IFlightDuty] {
        var out: [IFlightDuty] = []
        var index: [String: Int] = [:]
        for duty in list.sorted(by: { $0.day < $1.day }) {
            let key = duty.isFlight ? "\(duty.legId)|\(duty.code)" : "\(duty.id)|\(duty.day.timeIntervalSince1970)"
            guard let i = index[key] else { index[key] = out.count; out.append(duty); continue }
            guard duty.isFlight, let a = out[i].legTimes, let b = duty.legTimes else { continue }
            let departure = a.departs != nil ? out[i] : duty
            guard let departs = a.departs ?? b.departs, let arrives = a.arrives ?? b.arrives else { continue }
            var joined = IFlightDuty(day: departure.day, code: departure.code, itemType: departure.itemType,
                                     text: "\(a.from) \(departs) - \(a.to) \(arrives)", departure: departure.departure, arrival: departure.arrival,
                                     reportTime: departure.reportTime, pairingCode: departure.pairingCode, route: departure.route,
                                     aircraft: departure.aircraft, workType: departure.workType, legId: departure.legId, allocationId: departure.allocationId)
            joined.arrivalDay = max(out[i].day, duty.day)
            out[i] = joined
        }
        return out
    }
}

struct IFlightCache: Codable {
    var duties: [IFlightDuty] = []
    var syncedAt: Date?
    /// Finished months ("yyyy-MM", Seoul) already downloaded with crew; they are final and not requested again.
    var pastMonths: [String]? = nil
    /// Every month downloaded at least once, including ones that came back empty.
    var fetched: [String]? = nil
    /// Layover hotel names by "station|yyyy-MM-dd" (the portal's day).
    var hotels: [String: String]? = nil
}

@MainActor @Observable
final class IFlightModel: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    var cache = IFlightCache()
    var log: [String] = []
    var status = ""
    var syncing = false
    var failed = false
    /// Month offset being downloaded, so its button shows the progress.
    var activeOffset: Int?
    /// Called after each successful sync with the fetched duties so the app roster can follow the portal.
    @ObservationIgnored var onImport: (([IFlightDuty]) async -> Void)?
    @ObservationIgnored private var headers: [String: String] = [:]
    @ObservationIgnored private var autoSynced = false
    @ObservationIgnored lazy var webView: WKWebView = makeWebView()

    nonisolated private static var fileURL: URL {
        URL.applicationSupportDirectory.appending(path: "iflight-cache.json")
    }

    nonisolated static func loadCache() -> IFlightCache {
        guard let data = try? Data(contentsOf: fileURL), let saved = try? decoder.decode(IFlightCache.self, from: data) else { return IFlightCache() }
        return saved
    }

    override init() {
        super.init()
        if let data = try? Data(contentsOf: Self.fileURL),
           let saved = try? Self.decoder.decode(IFlightCache.self, from: data) { cache = saved }
    }

    nonisolated private static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()

    private func save() {
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        if let data = try? Self.encoder.encode(cache) {
            try? data.write(to: Self.fileURL, options: [.atomic, .completeFileProtection])
        }
    }

    /// Deletes the saved schedule and crew cache and the portal's sign-in data (cookies, storage).
    static func eraseSaved() async {
        try? FileManager.default.removeItem(at: fileURL)
        let store = WKWebsiteDataStore.default()
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    func eraseAll() async {
        await Self.eraseSaved()
        cache = IFlightCache()
        headers = [:]
        autoSynced = false
        log = []
        status = "Saved iFlight data deleted"
        webView.load(URLRequest(url: portalURL))
    }

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        // Records the portal's own request headers (session token) so the app can make the same calls.
        let hook = """
        (function(){
          const h = XMLHttpRequest.prototype.setRequestHeader, s = XMLHttpRequest.prototype.send;
          XMLHttpRequest.prototype.setRequestHeader = function(k,v){ (this.__h = this.__h || {})[k] = v; return h.apply(this, arguments); };
          XMLHttpRequest.prototype.send = function(b){
            if (this.__h && this.__h['_token_']) { try { window.webkit.messageHandlers.iflight.postMessage({headers: this.__h}); } catch(e) {} }
            return s.apply(this, arguments);
          };
        })();
        """
        config.userContentController.addUserScript(WKUserScript(source: hook, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController.add(self, name: "iflight")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.load(URLRequest(url: portalURL))
        return view
    }

    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // Header values can be booleans (Json_Only: true); keep them all as strings.
        guard let dict = message.body as? [String: Any], let raw = dict["headers"] as? [String: Any] else { return }
        var headers = raw.mapValues { "\($0)" }
        if let flag = raw["Json_Only"] as? NSNumber { headers["Json_Only"] = flag.boolValue ? "true" : "false" }
        headers["Content-Type"] = headers["Content-Type"] ?? "application/json;charset=utf-8"
        Task { @MainActor in
            self.headers = headers
            if !self.autoSynced { self.autoSynced = true; await self.sync(months: [0, 1]) }
        }
    }

    // Okta Verify is launched by a custom scheme or a universal link; WKWebView ignores both.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .allow }
        let scheme = url.scheme?.lowercased() ?? ""
        if !["http", "https", "about", "blob", "data"].contains(scheme) {
            note("open external: \(url.absoluteString.prefix(80))")
            await UIApplication.shared.open(url)
            return .cancel
        }
        let text = url.absoluteString.lowercased()
        if text.contains("okta-verify") || text.contains("oktaverify") || text.contains("launch-authenticator") {
            note("okta link: \(url.absoluteString.prefix(80))")
            if await UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { return .cancel }
        }
        return .allow
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { webView.load(URLRequest(url: url)) }
        return nil
    }

    private func note(_ text: String) {
        log.insert("\(Date.now.formatted(Date.FormatStyle(date: .omitted, time: .standard).locale(Lang.displayLocale))) \(text)", at: 0)
        if log.count > 50 { log.removeLast() }
    }

    private func post(_ path: String, _ body: [String: Any]) async throws -> Any {
        let bodyText = String(decoding: try JSONSerialization.data(withJSONObject: body), as: UTF8.self)
        let js = """
        const r = await fetch(path, {method: 'POST', headers: hdrs, body: body, credentials: 'same-origin'});
        return r.status + '|' + await r.text();
        """
        let result = try await webView.callAsyncJavaScript(js, arguments: ["path": "/iflight-cwp/web/" + path, "hdrs": headers, "body": bodyText], contentWorld: .page) as? String ?? ""
        guard result.hasPrefix("200|") else { throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "\(path) \(result.prefix(60))"]) }
        return try JSONSerialization.jsonObject(with: Data(result.dropFirst(4).utf8))
    }

    private static var seoul: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return c
    }

    private static func monthKey(_ date: Date) -> String {
        let c = seoul.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    /// First day of the month `offset` months from the current one (Seoul).
    func monthStart(_ offset: Int) -> Date {
        let cal = Self.seoul
        return cal.date(byAdding: .month, value: offset, to: cal.date(from: cal.dateComponents([.year, .month], from: .now))!)!
    }

    /// Month names are read in Seoul time, so a phone abroad does not show the neighbouring month.
    func monthName(_ offset: Int, withYear: Bool) -> String {
        var style = Date.FormatStyle(timeZone: TimeZone(identifier: "Asia/Seoul")!).month(.abbreviated).locale(Lang.displayLocale)
        if withYear { style = style.year(.twoDigits) }
        return monthStart(offset).formatted(style)
    }

    /// The portal's history starts in September 2024; next month is the latest roster.
    var monthOffsets: [Int] {
        let cal = Self.seoul
        let first = cal.date(from: DateComponents(year: 2024, month: 9, day: 1))!
        let back = cal.dateComponents([.month], from: first, to: monthStart(0)).month ?? 12
        return Array(-max(1, back)...1)
    }

    /// A finished month counts once it came through with crew; this and next month once anything is stored.
    func isSaved(_ offset: Int) -> Bool {
        let key = Self.monthKey(monthStart(offset))
        if offset < 0 { return (cache.pastMonths ?? []).contains(key) }
        return (cache.fetched ?? []).contains(key) || cache.duties.contains { Self.monthKey($0.day) == key }
    }

    func noteAlreadySaved(_ offset: Int) {
        failed = false
        status = LF("%@ already saved", monthName(offset, withYear: true))
    }

    /// offsets: 0 = this month, 1 = next month, negative = past months. Replaces only those months in the saved cache.
    func sync(months offsets: [Int]) async {
        guard !syncing else { return }
        guard headers["_token_"] != nil else { status = "Sign in first"; return }
        syncing = true; failed = false; activeOffset = offsets.first
        defer { syncing = false; activeOffset = nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let thisMonth = cal.date(from: cal.dateComponents([.year, .month], from: .now))!
        var duties: [String: IFlightDuty] = [:]
        var ranges: [ClosedRange<Date>] = []
        var hotels: [String: String] = [:]
        do {
            for offset in offsets {
                let start = cal.date(byAdding: .month, value: offset, to: thisMonth)!
                let end = cal.date(byAdding: DateComponents(month: 1, day: -1), to: start)!
                status = LF("Schedule %@…", start.formatted(Date.FormatStyle(timeZone: cal.timeZone).month().year().locale(Lang.displayLocale)))
                let json = try await post("getMySchedule", [
                    "fromDate": Self.stamp(start, cal), "toDate": Self.stamp(end, cal),
                    "timeModeData": ["currentTimeMode": "UTC", "toTimeMode": "LOCAL"],
                    "isPublished": true, "baseStation": NSNull(),
                    "previousPeriodSelector": false, "nextPeriodSelector": false, "sltMode": true,
                ])
                ranges.append(start...end)
                hotels.merge(Self.parseHotels(json, cal)) { a, _ in a }
                let month = start...end
                for duty in IFlightDuty.joiningSplitLegs(Self.parseSchedule(json, cal))
                where duties[duty.id] == nil && (month.contains(duty.day) || duty.arrivalDay.map(month.contains) == true) { duties[duty.id] = duty }
            }
            var list = duties.values.sorted { $0.day < $1.day }
            let old = Dictionary(cache.duties.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let today = cal.startOfDay(for: .now)
            let flights = list.indices.filter { list[$0].isFlight }
            var missing = 0
            for (n, i) in flights.enumerated() {
                // A past flight's crew is final: keep what is saved instead of asking the portal again.
                if list[i].day < today, let saved = old[list[i].id]?.crew, !saved.isEmpty { list[i].crew = saved; continue }
                status = LF("Crew %d/%d %@", n + 1, flights.count, list[i].code)
                if let json = try? await post("getCrewListAndCrewContact", ["flightLegInfoId": list[i].legId, "crewAllocationId": list[i].allocationId]) {
                    list[i].crew = Self.parseCrew(json)
                } else {
                    missing += 1
                }
            }
            // Keep crew already saved: past flights often return no crew (or vanish) on a later sync.
            for i in list.indices where list[i].crew.isEmpty { if let c = old[list[i].id]?.crew, !c.isEmpty { list[i].crew = c } }
            let kept = cache.duties.filter { d in
                !list.contains { $0.id == d.id } && (!ranges.contains { $0.contains(d.day) } || (d.day < .now && !d.crew.isEmpty))
            }
            // Months that are over and came through completely are not downloaded again.
            var pastMonths = Set(cache.pastMonths ?? [])
            if missing == 0 { for r in ranges where r.upperBound < today { pastMonths.insert(Self.monthKey(r.lowerBound)) } }
            let fetched = Set(cache.fetched ?? []).union(ranges.map { Self.monthKey($0.lowerBound) })
            // Downloaded months replace their hotels; other months keep what was saved.
            let replaced = Set(ranges.map { Self.monthKey($0.lowerBound) })
            let keptHotels = (cache.hotels ?? [:]).filter { !replaced.contains(String($0.key.suffix(10).prefix(7))) }
            cache = IFlightCache(duties: (kept + list).sorted { $0.day < $1.day }, syncedAt: .now, pastMonths: pastMonths.sorted(), fetched: fetched.sorted(),
                                 hotels: keptHotels.merging(hotels) { _, new in new })
            save()
            await onImport?(list)
            let names = ranges.map { $0.lowerBound.formatted(Date.FormatStyle(timeZone: cal.timeZone).month(.abbreviated).locale(Lang.displayLocale)) }.joined(separator: ", ")
            status = LF("Saved %@: %d flights", names, flights.count) + (missing == 0 ? "" : LF(" · crew missing %d", missing))
            note(status)
        } catch {
            failed = true
            status = LF("Sync failed: %@", error.localizedDescription)
            note(status)
        }
    }

    private static func stamp(_ date: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02dT00:00:00.0", c.year!, c.month!, c.day!)
    }

    private static func int(_ v: Any?) -> Int? { (v as? NSNumber)?.intValue ?? (v as? String).flatMap(Int.init) }

    static func parseSchedule(_ json: Any, _ cal: Calendar) -> [IFlightDuty] {
        guard let days = ((json as? [String: Any])?["rcData"] as? [String: Any])?["calendarData"] as? [String: Any] else { return [] }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = cal; f.timeZone = cal.timeZone; f.dateFormat = "d MMM yyyy"
        var out: [IFlightDuty] = []
        for (key, value) in days {
            guard let day = f.date(from: key), let acts = (value as? [String: Any])?["activities"] as? [[String: Any]] else { continue }
            for a in acts {
                guard let leg = int(a["flightOrAcyId"]), let alloc = int(a["crewAllocationId"]) else { continue }
                out.append(IFlightDuty(
                    day: day, code: a["type"] as? String ?? a["activityCode"] as? String ?? "?",
                    itemType: a["itemType"] as? String ?? "", text: (a["text"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                    departure: a["departureStation"] as? String ?? "", arrival: a["arrivalStation"] as? String ?? "",
                    reportTime: a["reportTime"] as? String ?? "", pairingCode: a["pairingCode"] as? String ?? "",
                    route: a["pairingRoute"] as? String ?? "", aircraft: a["pairingAircraftSubTypes"] as? String ?? "",
                    workType: a["workType"] as? String ?? "", legId: leg, allocationId: alloc))
            }
        }
        return out
    }

    static func parseHotels(_ json: Any, _ cal: Calendar) -> [String: String] {
        guard let days = ((json as? [String: Any])?["rcData"] as? [String: Any])?["calendarData"] as? [String: Any] else { return [:] }
        let input = DateFormatter(), output = DateFormatter()
        for f in [input, output] { f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = cal; f.timeZone = cal.timeZone }
        input.dateFormat = "d MMM yyyy"; output.dateFormat = "yyyy-MM-dd"
        var out: [String: String] = [:]
        for (key, value) in days {
            guard let day = input.date(from: key), let acts = (value as? [String: Any])?["activities"] as? [[String: Any]] else { continue }
            for a in acts {
                let name = (a["hotelName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let station = String((a["text"] as? String ?? "").trimmingCharacters(in: .whitespaces).prefix(3))
                if !name.isEmpty && station.count == 3 { out["\(station)|\(output.string(from: day))"] = name }
            }
        }
        return out
    }

    static func parseCrew(_ json: Any) -> [IFlightCrew] {
        guard let list = (json as? [String: Any])?["cwpCrewDetailsDTOList"] as? [[String: Any]] else { return [] }
        return list.map {
            let local = $0.values.compactMap { $0 as? String }.first { v in v.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) } }
            return IFlightCrew(name: "\($0["lastName"] as? String ?? "") \($0["firstName"] as? String ?? "")",
                        crewId: $0["crewIdentifier"] as? String ?? "",
                        rank: $0["overridenRank"] as? String ?? $0["rankCode"] as? String ?? "",
                        pic: $0["picCode"] as? String ?? "",
                        workType: $0["workType"] as? String ?? "",
                        role: ($0["crewRole"] as? [String] ?? []).joined(separator: ","),
                        localName: local?.trimmingCharacters(in: .whitespaces))
        }
    }
}

private struct PortalWebView: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct IFlightView: View {
    var embedded = false
    @State private var model = IFlightModel()
    @State private var mode = 1
    @State private var search = ""
    @State private var confirmingErase = false
    @Environment(AppStore.self) private var store

    private var flights: [IFlightDuty] {
        let all = model.cache.duties.filter(\.isFlight).sorted { a, b in
            let pa = Self.isPast(a), pb = Self.isPast(b)
            return pa != pb ? !pa : (pa ? a.day > b.day : a.day < b.day)
        }
        let q = search.trimmingCharacters(in: .whitespaces).uppercased()
        guard !q.isEmpty else { return all }
        return all.filter { d in
            d.code.uppercased().contains(q) || d.departure.contains(q) || d.arrival.contains(q)
                || d.crew.contains { $0.name.uppercased().contains(q) || $0.crewId.contains(q) }
        }
    }

    static func isPast(_ d: IFlightDuty) -> Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return d.day < cal.startOfDay(for: .now)
    }

    var body: some View {
        if embedded { content } else { NavigationStack { content } }
    }

    private var content: some View {
            VStack(spacing: 0) {
                Picker("", selection: $mode) {
                    Text("Sign in").tag(0)
                    Text("Flights (\(model.cache.duties.filter(\.isFlight).count))").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)

                if mode == 0 {
                    PortalWebView(webView: model.webView)
                    IFlightSyncBar(model: model)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Color.ccMuted)
                        TextField("Flight, airport or crew", text: $search)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        if !search.isEmpty {
                            Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.ccMuted) }
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("Clear")
                        }
                    }
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Color.ccCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal, 20).padding(.bottom, 4)
                    // A plain scroll view: list rows jumped and flickered when a crew line unfolded.
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            IFlightStatusLine(model: model)
                            if flights.isEmpty {
                                Card { Text(model.cache.syncedAt == nil ? "Sign in once to download this month and next month." : "No flights").foregroundStyle(Color.ccMuted) }
                            }
                            let own = CrewHistory.ownID(model.cache.duties)
                            let history = Dictionary(CrewHistory.people(model.cache.duties).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                            // Upcoming and past flights sit under their own headings.
                            ForEach([false, true], id: \.self) { past in
                                let group = flights.filter { IFlightView.isPast($0) == past }
                                if !group.isEmpty {
                                    Text("\(L(past ? "Past flights" : "Upcoming flights")) \(group.count)")
                                        .font(.headline).foregroundStyle(past ? Color.ccMuted : Color.ccBlue)
                                        .padding(.leading, 16).padding(.top, 8)
                                        .accessibilityAddTraits(.isHeader)
                                    ForEach(group) { d in
                                        IFlightCard(duty: d, ownID: own, history: history, foldable: past,
                                                    searching: !search.trimmingCharacters(in: .whitespaces).isEmpty)
                                            .opacity(past ? 0.75 : 1)
                                    }
                                }
                            }
                            Button(role: .destructive) { confirmingErase = true } label: {
                                Label("Delete saved iFlight data and sign out", systemImage: "trash")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .padding(.top, 8)
                            if !model.log.isEmpty {
                                Card {
                                    VStack(alignment: .leading, spacing: 6) {
                                        SectionLabel("Log")
                                        ForEach(model.log, id: \.self) { Text($0).font(.caption.monospaced()).foregroundStyle(Color.ccMuted) }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .screenBackground()
            .navigationTitle("iFlight crew sync")
            .toolbarTitleDisplayMode(.inline)
        .onAppear {
            model.onImport = { duties in await store.importIFlight(duties) }
            if model.cache.syncedAt == nil { mode = 0 }
        }
        .confirmationDialog("Delete saved iFlight data?", isPresented: $confirmingErase, titleVisibility: .visible) {
            Button("Delete and sign out", role: .destructive) { Task { await model.eraseAll() } }
        } message: {
            Text("Removes the saved schedule and crew lists and signs you out of the portal. Flights already in your roster stay.")
        }
    }
}

private struct IFlightStatusLine: View {
    let model: IFlightModel
    var body: some View {
        HStack(spacing: 8) {
            if model.syncing { ProgressView().controlSize(.small) }
            else { Image(systemName: model.failed ? "exclamationmark.triangle.fill" : "checkmark.icloud") }
            VStack(alignment: .leading, spacing: 1) {
                if let at = model.cache.syncedAt {
                    Text("Saved \(at.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Lang.displayLocale))) · offline ready").font(.caption.weight(.semibold))
                }
                if !model.status.isEmpty { Text(L(model.status)).font(.caption).lineLimit(2) }
            }
            Spacer()
        }
        .foregroundStyle(model.failed ? Color.orange : Color.ccMuted)
        .padding(.horizontal, 4)
    }
}

/// One row of months: tap to download, a check marks what is already stored.
private struct IFlightSyncBar: View {
    let model: IFlightModel

    private func chip(_ offset: Int, first: Bool) -> some View {
        let saved = model.isSaved(offset)
        let current = offset == 0
        let final = saved && offset < 0
        let january = Calendar(identifier: .gregorian).dateComponents(in: TimeZone(identifier: "Asia/Seoul")!, from: model.monthStart(offset)).month == 1
        let icon = final ? "checkmark" : saved ? "arrow.clockwise" : "arrow.down"
        return Button {
            if final { model.noteAlreadySaved(offset) } else { Task { await model.sync(months: [offset]) } }
        } label: {
            HStack(spacing: 3) {
                if model.activeOffset == offset { ProgressView().controlSize(.mini) }
                else { Image(systemName: icon).font(.caption2.weight(.bold)).foregroundStyle(current ? Color.white : saved ? Color.ccBlue : Color.ccMuted) }
                Text(model.monthName(offset, withYear: january || first)).font(.footnote.weight(.semibold))
            }
            .foregroundStyle(current ? Color.white : saved ? Color.ccInk : Color.ccMuted)
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background(current ? Color.ccBlue : saved ? Color.ccBlueSoft.opacity(0.6) : Color.ccCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.ccMuted.opacity(current || saved ? 0 : 0.25), lineWidth: 1))
            // Small chip, full-size touch area.
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.syncing)
        .accessibilityLabel("\(model.monthName(offset, withYear: true)), \(L(saved ? "Saved" : "Not downloaded"))")
    }

    var body: some View {
        VStack(spacing: 2) {
            if !model.status.isEmpty {
                Text(L(model.status)).font(.caption).lineLimit(2)
                    .foregroundStyle(model.failed ? Color.orange : Color.ccMuted)
                    .padding(.horizontal)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    let months = model.monthOffsets
                    ForEach(months, id: \.self) { chip($0, first: $0 == months.first) }
                }
                .padding(.horizontal)
            }
            // Open on the newest months.
            .defaultScrollAnchor(.trailing)
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}

private struct IFlightCard: View {
    let duty: IFlightDuty
    /// The user's own crew ID, for the position badge next to the flight number.
    let ownID: String?
    let history: [String: CrewPerson]
    /// Past flights keep their crew folded until tapped (or while searching).
    let foldable: Bool
    let searching: Bool
    @State private var expanded = false
    @State private var openCrew: String?
    @Environment(AppStore.self) private var store

    private var me: IFlightCrew? { duty.crew.first { $0.crewId == ownID } }
    private var showsCrew: Bool { !foldable || expanded || searching }

    private func crew(operating: Bool) -> [IFlightCrew] {
        duty.crew.filter { ($0.workType == "FLY") == operating }.byPosition
    }

    private var routeText: String {
        guard let leg = duty.legTimes else { return duty.text }
        let from = [leg.from, leg.departs].compactMap { $0 }.joined(separator: " ")
        let to = [leg.to, leg.arrives].compactMap { $0 }.joined(separator: " ")
        let days = store.arrivalDayOffset(duty)
        return "\(from) → \(to)" + (days == 0 ? "" : days > 0 ? " +\(days)" : " \(days)")
    }

    private var details: String {
        [duty.reportTime.isEmpty ? "" : LF("Show-Up %@", duty.reportTime), duty.aircraft, duty.route]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if showsCrew {
                rule
                if duty.crew.isEmpty {
                    Text("No crew list saved").font(.subheadline).foregroundStyle(Color.ccMuted)
                } else {
                    crewGroup(nil, crew(operating: true))
                    crewGroup("Positioning", crew(operating: false))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, showsCrew ? 12 : 16)
        // Same corner as the app's other cards; a smaller one gets cut by the list section's rounding.
        .background(Color.ccCard, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var rule: some View { Rectangle().fill(Color.ccMuted.opacity(0.15)).frame(height: 1) }

    @ViewBuilder private var header: some View {
        if foldable && !searching {
            Button { withoutRowAnimation { expanded.toggle() } } label: { summary.contentShape(Rectangle()) }
                .buttonStyle(CrewRowButtonStyle())
                .accessibilityHint(L(expanded ? "Hide crew" : "Show crew"))
        } else {
            summary
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(duty.code).font(.title3.weight(.bold)).foregroundStyle(Color.ccInk)
                if let me {
                    Text(me.workType != "FLY" ? L("Positioning") : me.pic.isEmpty ? me.rank : me.pic)
                        .font(.caption.weight(.bold).monospaced()).foregroundStyle(Color.ccBlue)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.ccBlueSoft, in: RoundedRectangle(cornerRadius: 6))
                }
                Spacer()
                Text(duty.day.formatted(.dateTime.month(.abbreviated).day().weekday(.abbreviated).locale(Lang.displayLocale)))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.ccBlue)
                if foldable && !searching {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold)).foregroundStyle(Color.ccMuted)
                }
            }
            if !duty.text.isEmpty {
                Text(routeText).font(.headline.monospacedDigit()).foregroundStyle(Color.ccInk)
            }
            if !details.isEmpty {
                Text(details).font(.caption.weight(.medium)).foregroundStyle(Color.ccMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func crewGroup(_ title: LocalizedStringKey?, _ list: [IFlightCrew]) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                if let title {
                    HStack(spacing: 8) {
                        Text(title).font(.caption.weight(.semibold)).foregroundStyle(Color.ccMuted)
                        rule
                    }
                    .padding(.top, 8).padding(.bottom, 4)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                    if i > 0 { rule }
                    CrewRow(crew: c, person: history[c.crewId], current: duty, openID: $openCrew)
                }
            }
        }
    }
}


// MARK: Roster link

extension AppStore {
    private static func localDate(_ ymd: String, _ hour: Int, _ minute: Int, zone: String, dayOffset: Int = 0) -> Date? {
        guard let tz = TimeZone(identifier: zone) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = tz; f.dateFormat = "yyyy-MM-dd"
        guard let day = f.date(from: ymd) else { return nil }
        var c = cal.dateComponents([.year, .month, .day], from: day)
        c.hour = hour; c.minute = minute
        guard let base = cal.date(from: c) else { return nil }
        return cal.date(byAdding: .day, value: dayOffset, to: base)
    }

    private static func dutyCategory(_ code: String) -> String {
        let up = code.uppercased()
        if up.rxTest("^(DO|RDO|ATDO|OFF|ALV|ALM|DONGBAN)$") { return "Off / leave" }
        if up.rxTest("RESERVE|STANDBY|SBY") { return "Reserve" }
        if up.rxTest("CRM|UPRT|EMER|SAFE_MT|SIM|TRAIN|REC|GS\\d|^COM") { return "Training" }
        return "Other duty"
    }

    /// Local calendar days between departure and arrival (the "+1" next to the arrival time).
    func arrivalDayOffset(_ d: IFlightDuty) -> Int {
        guard let leg = d.legTimes, let departs = leg.departs, let arrives = leg.arrives,
              let fromZone = zone(leg.from), let toZone = zone(leg.to) else { return 0 }
        var seoul = Calendar(identifier: .gregorian)
        seoul.timeZone = TimeZone(identifier: "Asia/Seoul")!
        func ymd(_ date: Date, _ cal: Calendar) -> String {
            let c = cal.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        }
        let key = ymd(d.day, seoul)
        func options(_ time: String, _ zone: String, _ offsets: ClosedRange<Int>) -> [Date] {
            let t = time.split(separator: ":").compactMap { Int($0) }
            guard t.count == 2 else { return [] }
            return offsets.compactMap { Self.localDate(key, t[0], t[1], zone: zone, dayOffset: $0) }
        }
        guard let dep = options(departs, fromZone, -1...1).first(where: { ymd($0, seoul) == key }),
              let arr = options(arrives, toZone, -1...2).filter({ $0.timeIntervalSince(dep) >= 1800 }).min() else { return 0 }
        // Compare the two local calendar dates.
        var from = Calendar(identifier: .gregorian), to = from, utc = from
        from.timeZone = TimeZone(identifier: fromZone)!; to.timeZone = TimeZone(identifier: toZone)!; utc.timeZone = TimeZone(identifier: "UTC")!
        func noon(_ date: Date, _ cal: Calendar) -> Date {
            var c = cal.dateComponents([.year, .month, .day], from: date)
            c.hour = 12
            return utc.date(from: c)!
        }
        return utc.dateComponents([.day], from: noon(dep, from), to: noon(arr, to)).day ?? 0
    }

    /// Brings flights and non-flight duties fetched from the iFlight portal into the roster
    /// (Briefing, Roster, alarms, widgets). Existing flights keep their arrival time when the portal omits it.
    func importIFlight(_ list: [IFlightDuty]) async {
        var seoul = Calendar(identifier: .gregorian)
        seoul.timeZone = TimeZone(identifier: "Asia/Seoul")!
        var parsed: [ParsedFlight] = []
        var duties: [Duty] = []
        for d in list {
            let c = seoul.dateComponents([.year, .month, .day], from: d.day)
            let key = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
            if d.isFlight {
                let number = d.code.replacingOccurrences(of: " ", with: "")
                guard number.rxTest("^[A-Z0-9]{2}\\d{1,4}[A-Z]?$"),
                      let m = d.text.rxFirst(#"([A-Z]{3})\s+(?:(\d{1,2}):(\d{2}))?\s*-\s*([A-Z]{3})(?:\s+(\d{1,2}):(\d{2}))?"#),
                      let from = m[1], let to = m[4], let fromZone = zone(from), zone(to) != nil else { continue }
                // The portal lists a flight on its local departure date at the departure airport
                // (checked against every saved flight pair: layovers come out right only with this date).
                var dep: Date?
                if let h = m[2].flatMap(Int.init), let mi = m[3].flatMap(Int.init) {
                    dep = Self.localDate(key, h, mi, zone: fromZone)
                } else {
                    // Return sectors list only the arrival time: take the departure from the roster flight already stored.
                    dep = flights.first { $0.number == number && $0.from == from && $0.to == to && Fmt.ymd($0.departure, zone: fromZone) == key }?.departure
                }
                guard let dep else { continue }
                var arrival: Date?
                if let toZone = zone(to), let ah = m[5].flatMap(Int.init), let am = m[6].flatMap(Int.init) {
                    let options = (-1...2).compactMap { Self.localDate(key, ah, am, zone: toZone, dayOffset: $0) }
                        .filter { $0.timeIntervalSince(dep) >= 1800 }
                    arrival = options.min()
                }
                var p = ParsedFlight(id: "\(number)|\(from)|\(Int(dep.timeIntervalSince1970))", number: number, from: from, to: to, departure: dep, arrival: arrival)
                if p.arrival == nil, let old = try? matchingFlight(p), old.departure == dep { p.arrival = old.arrival }
                parsed.append(p)
            } else if d.itemType == "ACY" {
                duties.append(Duty(date: key, label: d.code, category: Self.dutyCategory(d.code)))
            }
        }
        guard !parsed.isEmpty || !duties.isEmpty else { return }
        do { try await importFlights(parsed, duties: duties.isEmpty ? nil : duties) } catch { notice = error.localizedDescription; return }
        // A copy of a listed flight saved on another date (an older import or sync) is outdated: the portal is current.
        let stale = flights.filter { old in
            let same = parsed.filter { $0.number == old.number && $0.from == old.from && $0.to == old.to }
            let gaps = same.map { abs($0.departure.timeIntervalSince(old.departure)) }
            return !gaps.isEmpty && !gaps.contains { $0 < 60 } && gaps.contains { $0 <= 36 * 3600 }
        }
        for old in stale { try? await deleteFlight(old) }
    }
}
