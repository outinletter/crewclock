import SwiftUI

struct BriefingView: View {
    @Environment(AppStore.self) private var store
    @Environment(ImportCoordinator.self) private var importer
    @State private var newTask = ""
    @State private var editMode = EditMode.inactive
    @State private var editingReminder: AlarmRecord?
    @State private var addingReminder = false
    @State private var delaying = false
    @State private var renaming: PrepTask?
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            Group {
                if let f = store.briefingFlight {
                    content(f)
                } else {
                    ContentUnavailableView {
                        Label("No upcoming flights", systemImage: "airplane")
                    } description: {
                        Text("Add your roster to see the briefing, preparation reminders and in-flight rest.")
                    } actions: {
                        AddRosterMenu { Text("Add Roster") }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .screenBackground()
            .navigationTitle("Briefing")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                AddRosterToolbar()
            }
        }
    }

    private func content(_ f: Flight) -> some View {
        let steps = store.flightAlarms(f)
        let next = steps.first { $0.active && $0.time > Date() }
        let state = store.briefing(f)
        let showUp = store.settings.reportMinutes > 0 ? f.departure.addingTimeInterval(-Double(store.settings.reportMinutes) * 60) : nil
        return List {
            Section {
                ForEach(store.expiringDocuments) { d in
                    Label(d.daysLeft < 0 ? "\(d.name) expired on \(Fmt.ymd(d.expiry, zone: store.deviceZone))"
                                         : "\(d.name) expires in \(d.daysLeft) days · \(Fmt.ymd(d.expiry, zone: store.deviceZone))",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .cardRow()
                }
                flightPicker(f).cardRow()
                hero(f).cardRow()
                stayCard(f)
                DutyRibbonView(ribbon: store.dutyRibbon(f)).cardRow()
                localNow(f).cardRow()
                FlightCrewCard(flight: f).cardRow()
            }
            Section {
                ForEach(steps.filter { a in showUp.map { a.time <= $0 } ?? true }) { a in stepRow(a, f, isNext: a.id == next?.id) }
                if let showUp {
                    showUpRow(showUp, f)
                    ForEach(steps.filter { $0.time > showUp }) { a in stepRow(a, f, isNext: a.id == next?.id) }
                }
                if steps.isEmpty {
                    Text("No preparation reminders. Configure them in Settings.").foregroundStyle(Color.ccMuted).plainRow()
                }
                if store.isShown(f) {
                    Button { addingReminder = true } label: { Label("Add reminder", systemImage: "plus") }.plainRow()
                    Button { delaying = true } label: { Label("Departure delayed…", systemImage: "clock.arrow.circlepath") }.plainRow()
                }
            } header: {
                Text("Preparation reminders")
            }
            Section {
                ForEach(state.tasks) { task in taskRow(task, f) }
                    .onDelete { offsets in store.updateBriefing(f) { $0.tasks.remove(atOffsets: offsets) } }
                    .onMove { from, to in store.updateBriefing(f) { $0.tasks.move(fromOffsets: from, toOffset: to) } }
                if state.tasks.count < 12 {
                    HStack {
                        TextField("New preparation item", text: $newTask).onSubmit { addTask(f) }
                        Button("Add") { addTask(f) }
                            .disabled(newTask.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .plainRow()
                }
            } header: {
                HStack {
                    Text("Personal preparation · \(state.tasks.filter { $0.checkedAt != nil }.count) / \(state.tasks.count) checked")
                    Spacer()
                    EditButton().font(.footnote)
                }
            } footer: {
                Text("Personal organization only. Use your airline’s official operational procedures and roster.")
            }
        }
        .listStyle(.insetGrouped)
            .contentMargins(.top, 4, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .environment(\.editMode, $editMode)
        .refreshable { await store.refresh() }
        .sheet(item: $editingReminder) { a in ReminderSheet(flight: f, existing: a) }
        .sheet(isPresented: $addingReminder) { ReminderSheet(flight: f, existing: nil) }
        .sheet(isPresented: $delaying) { DelaySheet(flight: f) }
        .alert("Rename item", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Preparation item", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let name = renameText.trimmingCharacters(in: .whitespaces)
                guard let id = renaming?.id, !name.isEmpty, name.count <= 100 else { return }
                store.updateBriefing(f) { s in
                    if let i = s.tasks.firstIndex(where: { $0.id == id }) { s.tasks[i].label = name }
                }
            }
        }
    }

    private func addTask(_ f: Flight) {
        let label = newTask.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty, label.count <= 100 else { return }
        store.updateBriefing(f) { s in
            if s.tasks.count < 12 { s.tasks.append(PrepTask(id: "task_\(store.newID())", label: label)) }
        }
        newTask = ""
    }

    private func flightPicker(_ f: Flight) -> some View {
        let list = store.sortedFlights
        // The menu keeps the last ten finished flights; the arrows reach all of them.
        let menu = list.filter { !store.isShown($0) }.suffix(10) + list.filter(store.isShown)
        let idx = list.firstIndex { $0.id == f.id }
        let canPrev = (idx ?? 0) > 0
        let canNext = idx.map { $0 < list.count - 1 } ?? !list.isEmpty
        return HStack {
            Button {
                if let i = idx, i > 0 { store.selectedFlightID = list[i - 1].id }
            } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.borderless)
                .disabled(!canPrev)
                .accessibilityLabel("Previous flight")
            Spacer(minLength: 0)
            Menu {
                ForEach(Array(menu)) { option in
                    Button {
                        store.selectedFlightID = option.id
                    } label: {
                        if option.id == f.id { Label(store.flightLabel(option), systemImage: "checkmark") } else { Text(store.flightLabel(option)) }
                    }
                }
            } label: {
                VStack(spacing: 2) {
                    Text(store.flightLabel(f)).font(.headline).foregroundStyle(Color.ccInk).lineLimit(1).minimumScaleFactor(0.7)
                    Text("Tap to choose a flight").font(.caption).foregroundStyle(Color.ccMuted)
                }
            }
            .buttonStyle(.borderless)
            Spacer(minLength: 0)
            Button {
                if let i = idx { if i < list.count - 1 { store.selectedFlightID = list[i + 1].id } }
                else if let first = list.first { store.selectedFlightID = first.id }
            } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.borderless)
                .disabled(!canNext)
                .accessibilityLabel("Next flight")
        }
        .padding(.horizontal, 4)
        .background(Color.ccCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func hero(_ f: Flight) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                CrewLargeFlightView(payload: store.cardPayload(f), now: ctx.date,
                                    badge: countdown(to: f.departure, now: ctx.date) + (store.settings.displayUTC ? " · UTC" : ""))
            }
            .frame(height: 310)
            .background { CrewSkyBackground(name: "WidgetSkySquare") }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            nextAlarmLine(f)
        }
    }

    @ViewBuilder
    private func nextAlarmLine(_ f: Flight) -> some View {
        if let next = store.flightAlarms(f).first(where: { $0.active && $0.time > Date() }) {
            let status = store.status(next)
            let ok = status == "Scheduled"
            if !ok {
            HStack(spacing: 6) {
                Image(systemName: ok ? "alarm.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(ok ? Color.ccMint : Color.orange)
                Text("Next alarm \(Fmt.time(next.time, zone: store.shown(f.from))) (\(store.suffix)) · \(L(next.label))")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.ccInk).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Text(L(status)).font(.caption.weight(.semibold))
                    .foregroundStyle(Color.orange).lineLimit(1)
            }
            }
        } else {
            Label("No upcoming alarm for this flight", systemImage: "alarm")
                .font(.subheadline).foregroundStyle(Color.ccMuted)
        }
    }

    private func countdown(to d: Date, now: Date) -> String {
        let s = d.timeIntervalSince(now)
        if s <= 0 { return L("Departed") }
        let days = Int(s / 86400), hours = Int(s / 3600) % 24, minutes = Int(s / 60) % 60
        return days > 0 ? LF("in %dd %dh", days, hours) : LF("in %dh %dm", hours, minutes)
    }

    /// The hotel stay before or after this flight, with the hotel opening in Maps.
    @ViewBuilder private func stayCard(_ f: Flight) -> some View {
        if let stay = store.stayContext(for: f) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "bed.double").foregroundStyle(Color.ccMint).padding(.top, 2)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Layover \(stay.arriving.to) · \(AppStore.gapText(stay.minutes)) until \(stay.next.number)")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Color.ccMint)
                        .padding(.vertical, 4)
                    if let hotel = store.hotel(after: stay.arriving) { HotelLine(hotel: hotel, code: stay.arriving.to) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Color.ccMint.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .cardRow()
        }
    }

    private func localNow(_ f: Flight) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            Label("\(f.to) local time now \(Fmt.time(ctx.date, zone: store.zone(f.to))) · \(Fmt.badge(ctx.date, zone: store.zone(f.to)))",
                  systemImage: "clock")
                .font(.footnote.weight(.semibold)).foregroundStyle(Color.ccInk.opacity(0.8))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
        }
    }

    private func tile(_ label: String, _ time: String, highlight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.weight(.semibold)).lineLimit(1)
            Text(time).font(.headline.monospacedDigit()).minimumScaleFactor(0.7).lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(highlight ? Color.white : Color.ccInk)
        .background(highlight ? Color.ccBlue : Color.ccBlueSoft.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func stepRow(_ a: AlarmRecord, _ f: Flight, isNext: Bool) -> some View {
        let status = store.status(a)
        let offset = Int(f.departure.timeIntervalSince(a.time) / 60)
        return Button { editingReminder = a } label: {
            HStack(spacing: 10) {
                Circle().fill(isNext ? Color.ccBlue : Color.clear)
                    .overlay(Circle().stroke(isNext ? Color.ccBlue : Color.ccMuted, lineWidth: 2))
                    .frame(width: 10, height: 10)
                Text(Fmt.time(a.time, zone: store.shown(f.from)) + " (\(store.suffix))")
                    .font(.headline.monospacedDigit()).foregroundStyle(Color.ccBlue)
                Text(L(a.label)).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ccInk).lineLimit(1)
                Spacer()
                Text(Fmt.offset(offset)).font(.caption).foregroundStyle(Color.ccMuted)
                if !["Scheduled", "Done", "Paused"].contains(status) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(Color.orange)
                        .accessibilityLabel(L(status))
                }
            }
            .opacity(a.armed ? 1 : 0.4)
        }
        .accessibilityValue(a.armed ? "" : L("Paused"))
        .listRowBackground(isNext ? Color.ccBlueSoft : Color.ccCard)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { Task { await store.run { try await store.deleteAlarm(a.id) } } } label: {
                Label("Delete", systemImage: "trash")
            }
            Button { Task { await store.run { try await store.toggleAlarm(a.id, armed: !a.armed) } } } label: {
                Label(a.armed ? "Pause" : "Resume", systemImage: a.armed ? "pause" : "play")
            }
            .tint(.ccGround)
        }
    }

    /// Show-up time from Settings, listed in time order with the reminders; it is not an alarm.
    private func showUpRow(_ time: Date, _ f: Flight) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "diamond.fill").font(.system(size: 9)).foregroundStyle(Color.ccMuted).frame(width: 10)
            Text(Fmt.time(time, zone: store.shown(f.from)) + " (\(store.suffix))")
                .font(.headline.monospacedDigit()).foregroundStyle(Color.ccBlue)
            Text(L("Show-Up")).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ccInk).lineLimit(1)
            Spacer()
            Text(Fmt.offset(store.settings.reportMinutes)).font(.caption).foregroundStyle(Color.ccMuted)
        }
        .plainRow()
        .accessibilityElement(children: .combine)
    }

    private func taskRow(_ task: PrepTask, _ f: Flight) -> some View {
        Button {
            if editMode.isEditing {
                renameText = task.label
                renaming = task
            } else {
                store.updateBriefing(f) { s in
                    if let i = s.tasks.firstIndex(where: { $0.id == task.id }) {
                        s.tasks[i].checkedAt = s.tasks[i].checkedAt == nil ? Date() : nil
                    }
                }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: task.checkedAt == nil ? "circle" : "checkmark.circle.fill")
                    .font(.title3).foregroundStyle(task.checkedAt == nil ? Color.ccMuted : Color.ccMint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L(task.label)).foregroundStyle(Color.ccInk)
                    if let at = task.checkedAt {
                        Text("Checked \(Fmt.stamp(at, zone: store.zone(f.from))) \(f.from)")
                            .font(.caption).foregroundStyle(Color.ccMuted)
                    }
                }
            }
        }
        .plainRow()
    }
}

struct DutyRibbonView: View {
    let ribbon: DutyRibbon
    private let labelWidth: CGFloat = 40
    private let rowHeight: CGFloat = 18
    private let barTop: CGFloat = 4

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Time zones")
                        .font(.headline).foregroundStyle(Color.ccInk)
                    Spacer()
                    if let wocl = ribbon.woclFlightMinutes {
                        Text(wocl > 0 ? "WOCL \(Fmt.span(wocl))" : "No WOCL in flight")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.ccMuted)
                    }
                }
                GeometryReader { g in
                    chart(width: g.size.width - labelWidth)
                }
                .frame(height: 30 + rowHeight * CGFloat(ribbon.axes.count))
                HStack(spacing: 14) {
                    legend(.ccGround, "Preparation")
                    legend(.ccBlue, "Flight")
                    legend(.ccSand, "WOCL · \(ribbon.home) 02–06")
                }
                .font(.caption).foregroundStyle(Color.ccMuted)
                Text("Home-base body-clock low, for reference only.").font(.caption).foregroundStyle(Color.ccMuted)
            }
        }
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
            Text(text)
        }
    }

    private func x(_ fraction: Double, _ width: CGFloat) -> CGFloat { labelWidth + CGFloat(fraction) * width }

    private func segment(_ from: Double, _ to: Double, _ width: CGFloat, _ color: Color) -> some View {
        Capsule().fill(color)
            .frame(width: max(0, CGFloat(to - from) * width), height: 14)
            .offset(x: x(from, width), y: barTop)
    }

    private func chart(width: CGFloat) -> some View {
        let height = 30 + rowHeight * CGFloat(ribbon.axes.count)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(ribbon.wocl.enumerated()), id: \.offset) { _, band in
                Rectangle().fill(Color.ccSand.opacity(0.35))
                    .frame(width: max(2, CGFloat(band.to - band.from) * width), height: height)
                    .offset(x: x(band.from, width))
            }
            segment(0, 1, width, Color.ccBlueSoft)
            segment(ribbon.prep, ribbon.dep, width, .ccGround)
            if let arr = ribbon.arr { segment(ribbon.dep, arr, width, .ccBlue) }
            ForEach(Array(ribbon.steps.enumerated()), id: \.offset) { _, s in
                Circle().fill(Color.white).overlay(Circle().stroke(Color.ccBlue, lineWidth: 2))
                    .frame(width: 9, height: 9)
                    .offset(x: x(s, width) - 4.5, y: barTop + 2.5)
            }
            if let now = ribbon.now {
                Rectangle().fill(Color.red).frame(width: 2, height: height).offset(x: x(now, width) - 1)
            }
            ForEach(Array(ribbon.axes.enumerated()), id: \.element.id) { index, axis in
                axisRow(axis, y: 30 + rowHeight * CGFloat(index), width: width)
            }
        }
    }

    private func axisRow(_ axis: RibbonAxis, y: CGFloat, width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Text(axis.label).font(.caption.weight(.semibold)).foregroundStyle(Color.ccMuted)
                .frame(width: labelWidth, alignment: .leading).offset(y: y)
            ForEach(Array(axis.ticks.enumerated()), id: \.offset) { _, tick in
                Text(tick.text).font(.caption.monospacedDigit()).foregroundStyle(Color.ccInk)
                    .fixedSize().frame(width: 40).offset(x: x(tick.x, width) - 20, y: y)
            }
        }
    }
}
