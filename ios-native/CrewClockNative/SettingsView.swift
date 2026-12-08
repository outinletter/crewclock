import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var choosingSound = false
    @State private var soundLabel = AlarmEngine.soundLabel
    @State private var editingPreset: PresetTarget?
    @State private var confirmingReset = false
    @State private var editingDocument: DocumentItem?

    private var iflightStatus: String {
        if let at = IFlightModel.loadCache().syncedAt { return "Last saved \(at.formatted(date: .abbreviated, time: .shortened))" }
        return "Sign in to download crew lists"
    }

    struct PresetTarget: Identifiable {
        let group: PresetGroup
        let preset: Preset
        var id: String { group.rawValue + preset.id }
    }

    private func update(_ change: @escaping (inout AppSettings) -> Void) {
        Task { await store.run { try await store.updateSettings(change) } }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { IFlightView(embedded: true) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.3.fill").font(.title3).foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(Color.ccBlue, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("iFlight crew sync").font(.headline).foregroundStyle(Color.ccInk)
                                Text(iflightStatus).font(.subheadline).foregroundStyle(Color.ccMuted).lineLimit(2)
                            }
                        }
                        .frame(minHeight: 52)
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Color.ccBlueSoft.opacity(0.6))
                } footer: {
                    Text("Sign in to the crew portal to save this and next month's crew lists. They appear on the Briefing flight card.")
                }

                Section {
                    LabeledContent {
                        Text(AlarmEngine.authorized ? L("Allowed") : (AlarmEngine.undetermined ? L("Not requested yet") : L("Not allowed")))
                            .foregroundStyle(AlarmEngine.authorized ? Color.ccMint : .orange)
                    } label: {
                        Label("System alarms", systemImage: "alarm")
                    }
                    if !AlarmEngine.authorized {
                        Button("Retry alarm scheduling") { Task { await store.retryScheduling() } }.disabled(store.busy)
                    }
                    Button { choosingSound = true } label: {
                        LabeledContent {
                            Text(soundLabel).foregroundStyle(Color.ccMuted)
                        } label: {
                            Label("Alarm sound", systemImage: "speaker.wave.2").foregroundStyle(Color.ccInk)
                        }
                    }
                    Toggle(isOn: Binding(get: { store.settings.liveActivity }, set: { v in update { $0.liveActivity = v } })) {
                        Label("Live Activity", systemImage: "lock.iphone")
                    }
                } header: {
                    Text("Alarms")
                } footer: {
                    if let message = store.surfaceError { Text(message).foregroundStyle(.orange) }
                    else { Text("Live Activity shows the next alarm on the Lock Screen and in the Dynamic Island.") }
                }
                .plainRow()

                Section {
                    HomeBaseRow(domestic: false)
                    HomeBaseRow(domestic: true)
                } header: {
                    Text("Home bases")
                } footer: {
                    Text("Three-letter airport codes separated by commas. The first one is your home time zone.")
                }
                .plainRow()

                Section {
                    Stepper(value: Binding(get: { store.settings.reportMinutes }, set: { v in update { $0.reportMinutes = v } }),
                            in: 0...300, step: 5) {
                        LabeledContent {
                            Text(store.settings.reportMinutes == 0 ? L("Off") : Fmt.short(store.settings.reportMinutes))
                                .font(.body.monospacedDigit()).foregroundStyle(Color.ccBlue)
                        } label: {
                            Label("Show-up before departure", systemImage: "person.badge.clock")
                        }
                    }
                    HStack(spacing: 8) {
                        ForEach([60, 75, 90, 120], id: \.self) { m in
                            let on = store.settings.reportMinutes == m
                            Button { update { $0.reportMinutes = m } } label: {
                                Text(LF("%dm", m)).font(.subheadline.weight(.semibold).monospacedDigit())
                                    .lineLimit(1).frame(maxWidth: .infinity, minHeight: 36)
                                    .background(on ? Color.ccBlue : Color.ccBlue.opacity(0.12), in: Capsule())
                                    .foregroundStyle(on ? Color.white : Color.ccBlue)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    Toggle(isOn: Binding(get: { store.settings.displayUTC }, set: { v in update { $0.displayUTC = v } })) {
                        Label("Show times in UTC", systemImage: "globe")
                    }
                } header: {
                    Text("Flight duty")
                } footer: {
                    Text("Show-up (report) time and FDP appear on the Briefing card. UTC shows Z times instead of airport-local time. Check your operator's limits; this is not an official calculation.")
                }
                .plainRow()

                ForEach(PresetGroup.allCases) { group in presetSection(group) }

                Section {
                    Picker(selection: Binding(get: { store.settings.language }, set: { v in update { $0.language = v } })) {
                        ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                    } label: {
                        Label("Language", systemImage: "globe")
                    }
                    Picker(selection: Binding(get: { store.settings.appearance }, set: { v in update { $0.appearance = v } })) {
                        ForEach(Appearance.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    } label: {
                        Label("Appearance", systemImage: "moon")
                    }
                } header: {
                    Text("Display")
                }
                .plainRow()

                Section {
                    ForEach(store.documents) { d in
                        Button { editingDocument = d } label: {
                            LabeledContent {
                                Text(d.daysLeft < 0 ? L("Expired") : LF("%d days", d.daysLeft))
                                    .foregroundStyle(d.daysLeft <= 90 ? Color.orange : Color.ccMuted)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(d.name).foregroundStyle(Color.ccInk)
                                    Text(Fmt.ymd(d.expiry, zone: store.deviceZone)).font(.caption).foregroundStyle(Color.ccMuted)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        for id in offsets.map({ store.documents[$0].id }) { store.deleteDocument(id) }
                    }
                    Button {
                        editingDocument = DocumentItem(id: store.newID(), name: "", expiry: Date().addingTimeInterval(365 * 86400))
                    } label: {
                        Label("Add document", systemImage: "plus")
                    }
                } header: {
                    Text("Document expiry")
                } footer: {
                    Text("Passport, visa, medical and licence dates. Briefing warns from 90 days before expiry.")
                }
                .plainRow()

                Section {
                    Button(role: .destructive) { confirmingReset = true } label: {
                        Label("Delete all roster", systemImage: "trash")
                    }
                    .disabled(store.busy || store.flights.isEmpty)
                } header: {
                    Text("Reset roster data")
                } footer: {
                    Text("Removes flights and their linked flight alarms. Personal alarms, repeating reminders and settings are kept.")
                }
                .plainRow()

                Section {
                    NavigationLink { GlossaryView() } label: { Label("Terms and abbreviations", systemImage: "character.book.closed") }
                    NavigationLink { PhotoCreditsView() } label: { Label("City photo credits", systemImage: "photo") }
                    Link(destination: URL(string: "https://outinletter.github.io/crewclock/privacy.html")!) {
                        Label("Privacy policy", systemImage: "arrow.up.right.square")
                    }
                    Link(destination: URL(string: "https://outinletter.github.io/crewclock/support.html")!) {
                        Label("Support", systemImage: "arrow.up.right.square")
                    }
                    LabeledContent("Version", value: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                } header: {
                    Text("About")
                } footer: {
                    Text("Schedules and preparation notes stay on this device. Roster files and images are read on the device only.\n\nPersonal organization only. Use your airline’s official procedures and roster.")
                }
                .plainRow()
            }
            .listStyle(.insetGrouped)
            .contentMargins(.top, 4, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .screenBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Settings")
            .toolbarTitleDisplayMode(.inlineLarge)
            .sheet(item: $editingDocument) { d in DocumentSheet(existing: d) }
            .sheet(item: $editingPreset) { target in PresetSheet(group: target.group, preset: target.preset) }
            .confirmationDialog("Alarm Sound", isPresented: $choosingSound, titleVisibility: .visible) {
                ForEach(AlarmEngine.soundChoices, id: \.name) { choice in
                    Button(choice.label) {
                        do {
                            try AlarmEngine.chooseSound(choice.name)
                            soundLabel = choice.label
                            Task { await store.retryScheduling() }
                        } catch {
                            store.notice = error.localizedDescription
                        }
                    }
                }
            }
            .confirmationDialog("Delete all roster?", isPresented: $confirmingReset, titleVisibility: .visible) {
                Button("Delete all", role: .destructive) { Task { await store.run { try await store.clearRoster() } } }
            } message: {
                Text("Delete all \(store.flights.count) flights, their flight alarms and preparation lists? This cannot be undone.")
            }
        }
    }

    private func presetSection(_ group: PresetGroup) -> some View {
        let presets = store.settings.presetList(group)
        return Section {
            ForEach(presets) { preset in
                HStack(spacing: 20) {
                    Button { editingPreset = PresetTarget(group: group, preset: preset) } label: {
                        LabeledContent {
                            Text(Fmt.offset(preset.minutes)).monospacedDigit().foregroundStyle(Color.ccMuted)
                        } label: {
                            Text(L(preset.label)).foregroundStyle(preset.enabled ? Color.ccInk : Color.ccMuted)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Toggle("", isOn: Binding(
                        get: { preset.enabled },
                        set: { on in
                            update { s in
                                var list = s.presets[group.rawValue] ?? group.defaults
                                if let i = list.firstIndex(where: { $0.id == preset.id }) { list[i].enabled = on }
                                s.presets[group.rawValue] = list
                            }
                        }))
                        .labelsHidden()
                        .accessibilityLabel(L(preset.label))
                }
            }
            .onDelete { offsets in
                let ids = Set(offsets.map { presets[$0].id })
                update { s in
                    s.presets[group.rawValue] = (s.presets[group.rawValue] ?? group.defaults).filter { !ids.contains($0.id) }
                }
            }
            Button {
                editingPreset = PresetTarget(group: group, preset: Preset(id: "p\(store.newID())", label: "New reminder", minutes: 60))
            } label: {
                Label("Add preparation preset", systemImage: "plus")
            }
        } header: {
            Text("Presets · \(group.title)")
        } footer: {
            if group == .intl { Text("Changes apply to existing flights automatically. Swipe a preset to delete it.") }
        }
        .plainRow()
    }
}

struct HomeBaseRow: View {
    @Environment(AppStore.self) private var store
    let domestic: Bool
    @State private var text = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    private var saved: String { store.settings.codes(domestic: domestic).joined(separator: ", ") }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(domestic ? L("Domestic") : L("International")).foregroundStyle(Color.ccInk)
                TextField(domestic ? "GMP, CJU" : "ICN, PUS", text: $text)
                    .multilineTextAlignment(.trailing)
                    .font(.body.monospaced())
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .onSubmit(save)
                if text != saved {
                    Button("Save", action: save).buttonStyle(.borderedProminent).controlSize(.small)
                }
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .onAppear { text = saved }
        .onChange(of: saved) { _, value in if !focused { text = value } }
    }

    private func save() {
        var seen = Set<String>()
        let codes = text.uppercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        guard !codes.isEmpty, codes.allSatisfy({ $0.count == 3 && store.zone($0) != nil }) else {
            error = "Enter known airport codes separated by commas."
            return
        }
        error = nil
        focused = false
        let value = codes.joined(separator: ", ")
        Task {
            await store.run {
                try await store.updateSettings { s in
                    if domestic { s.domesticBaseApt = value } else { s.baseApt = value }
                }
            }
            text = saved
        }
    }
}

/// Short explanations of the abbreviations used on the cards, widgets and crew lists.
struct GlossaryView: View {
    private struct Term: Identifiable { let id: String; let name: LocalizedStringKey; let text: LocalizedStringKey }
    private let terms: [Term] = [
        Term(id: "FT", name: "FT · Flight time", text: "Total block time of the flight from the roster (departure to arrival), not an official flight-time calculation."),
        Term(id: "FDP", name: "FDP · Flight duty period", text: "Time from the show-up (report) to the arrival of the flight, using the show-up minutes set in Settings. Check your operator's limits."),
        Term(id: "Report", name: "Report · Show-up", text: "The time duty starts: departure time minus the show-up setting."),
        Term(id: "Block", name: "Block time", text: "Scheduled time from departure to arrival."),
        Term(id: "LT", name: "LT / L · Local time", text: "Airport-local time. Z or UTC shows universal time instead (Settings > Flight duty)."),
        Term(id: "WOCL", name: "WOCL · Window of circadian low", text: "The body-clock low, about 02:00–06:00 at your home base. Shown for reference only."),
        Term(id: "FLY", name: "FLY / TVL", text: "FLY is operating crew; TVL is a crew member travelling as a passenger."),
        Term(id: "Pos", name: "P1 · P2 · F1 · F2", text: "Position badges of the iFlight crew list: P1/P2 captains, F1/F2 first officers."),
        Term(id: "Rest", name: "My rest", text: "The in-flight rest period you selected in the rest planner."),
    ]
    var body: some View {
        List(terms) { t in
            VStack(alignment: .leading, spacing: 4) {
                Text(t.name).font(.headline).foregroundStyle(Color.ccInk)
                Text(t.text).font(.subheadline).foregroundStyle(Color.ccMuted)
            }
            .padding(.vertical, 4)
        }
        .navigationTitle("Terms and abbreviations")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PhotoCreditsView: View {
    private var text: String {
        Bundle.main.url(forResource: "city_photo_credits", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
    var body: some View {
        ScrollView { Text(text).font(.caption).textSelection(.enabled).padding() }
            .navigationTitle("City photo credits")
            .navigationBarTitleDisplayMode(.inline)
    }
}
