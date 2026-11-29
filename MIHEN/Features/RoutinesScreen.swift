import SwiftUI

struct RoutinesScreen: View {
    @Environment(AppStore.self) private var store
    @State private var adding = false
    @State private var editing: RoutineRecord?
    @State private var changing: RoutineRecord?
    @State private var removing: RoutineRecord?
    private func tasks(_ id: String) -> [PlannedTaskRecord] {
        let ids = Set(store.data.routineItems.filter { $0.routineID == id }.map(\.taskID))
        return store.data.tasks.filter { ids.contains($0.id) }
    }
    var body: some View {
        List {
            if store.data.routines.isEmpty {
                Text(store.t("routine.empty"))
                Button(store.t("routine.new")) { adding = true }.buttonStyle(.borderedProminent).accessibilityIdentifier("routine.new")
            }
            ForEach(store.data.routines) { routine in
                Section {
                    let paused = store.engine.routineIsPaused(routine.id,in:store.data)
                    let hasSteps = store.data.routineItems.contains { $0.routineID == routine.id }
                    if paused { Text(store.t("routine.paused")).foregroundStyle(.secondary) }
                    if !hasSteps {
                        Text(store.t("routine.steps.empty")).foregroundStyle(.secondary)
                        Button(store.t("routine.steps.addLater")) { editing = routine }
                    }
                    ForEach(store.data.routineItems.filter { $0.routineID == routine.id }.sorted { $0.rank < $1.rank }) { item in
                        if let occurrence = store.occurrences(on: Date()).first(where: { $0.taskID == item.taskID }), !paused {
                            OccurrenceRow(occurrence: occurrence)
                        } else if let task = store.data.tasks.first(where: { $0.id == item.taskID }) {
                            Text(store.taskTitle(task.title)).foregroundStyle(.secondary)
                        }
                    }
                    NavigationLink(destination:RoutineRunScreen(routineID:routine.id)) { Text(store.t("routine.start")) }
                        .disabled(!hasSteps || !store.engine.routineIsAvailable(routine.id,on:Date(),in:store.data)).accessibilityIdentifier("routine.start")
                    Text(store.t("routine.group.help")).font(.caption)
                    Menu {
                        Button(store.t("edit")) { editing = routine }
                        Button(store.t(paused ? "routine.resume" : "routine.pause")) { changing = routine }
                        Button(store.t("routine.remove"), role: .destructive) { removing = routine }
                    } label: { Label(store.t("routine.manage"), systemImage: "ellipsis.circle") }
                } header: { Text(routine.title).accessibilityIdentifier("routine.group." + routine.id) }
            }
        }.buttonStyle(.borderless).navigationTitle(store.t("routines"))
            .toolbar { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel(store.t("routine.new")).accessibilityIdentifier("routine.add") }
            .sheet(isPresented: $adding) { RoutineEditor() }
            .sheet(item: $editing) { RoutineEditor(routine: $0) }
            .confirmationDialog(store.t("routine.pause.confirm"), isPresented: Binding(get: { changing != nil }, set: { if !$0 { changing = nil } })) {
                Button(store.t("continue")) {
                    guard let routine = changing else { return }
                    let resume=store.engine.routineIsPaused(routine.id,in:store.data)
                    let engine = store.engine
                    store.change { try engine.pauseRoutine(routine.id,paused:!resume,in:&$0) }
                    changing = nil
                }
            }
            .confirmationDialog(store.t("routine.remove"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
                Button(store.t("routine.remove"), role: .destructive) {
                    guard let id = removing?.id else { return }
                    store.change { data in
                        data.routineItems.removeAll { $0.routineID == id }; data.routines.removeAll { $0.id == id }
                        data.notificationPreferences.removeAll { $0.kind == "routine." + id }
                    }; removing = nil
                }
            }
    }
}

struct RoutineEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: RoutineRecord
    @State private var selected: [String] = []
    @State private var addStep = false
    @State private var editingStep: PlannedTaskRecord?
    @State private var previousTasks = Set<String>()
    @State private var reminder = false
    @State private var reminderTime = Date()
    @State private var weekdays=Set(1...7)
    init(routine: RoutineRecord? = nil) { _draft = State(initialValue: routine ?? .init(domainID: "health")) }
    var body: some View {
        NavigationStack {
            Form {
                Section(store.t("routine.new")) {
                    TextField(store.t("title"), text: $draft.title).accessibilityIdentifier("routine.title")
                    Picker(store.t("area"), selection: $draft.domainID) { ForEach(store.data.domains) { Text(store.title($0.id)).tag($0.id) } }
                    if draft.title.isEmpty {
                        HStack { Button(store.t("routine.morning")) { draft.title = store.t("routine.morning") }; Button(store.t("routine.evening")) { draft.title = store.t("routine.evening") } }.buttonStyle(.borderless)
                    }
                }
                Section(store.t("routine.days")) {
                    WeekdayPresets(weekdays: $weekdays)
                    ForEach(1...7,id:\.self) { day in Toggle(store.engine.calendar.weekdaySymbols[day-1],isOn:Binding(get:{ weekdays.contains(day) },set:{ if $0 { weekdays.insert(day) } else { weekdays.remove(day) } })).accessibilityIdentifier("routine.weekday.\(day)") }
                    Text(store.t("routine.group.help")).font(.footnote)
                }
                Section(store.t("routine.steps")) {
                    Text(store.t("routine.schedule.help")).font(.footnote)
                    ForEach(selected, id: \.self) { id in
                        if let task = store.data.tasks.first(where: { $0.id == id }) {
                            Button { editingStep = task } label: { VStack(alignment: .leading) { Text(store.taskTitle(task.title)); Text(store.t(task.recurrence)).font(.caption).foregroundStyle(.secondary) } }
                        }
                    }.onMove { selected.move(fromOffsets: $0, toOffset: $1) }.onDelete { selected.remove(atOffsets: $0) }
                    Button(store.t("routine.step.add")) { previousTasks = Set(store.data.tasks.map(\.id)); addStep = true }.accessibilityIdentifier("routine.step.add")
                }
                Section {
                    DisclosureGroup(store.t("routine.existing")) {
                    ForEach(store.data.tasks.filter { !$0.archived || selected.contains($0.id) }) { task in
                        Toggle(store.taskTitle(task.title), isOn: Binding(get: { selected.contains(task.id) }, set: { if $0 { if !selected.contains(task.id) { selected.append(task.id) } } else { selected.removeAll { $0 == task.id } } }))
                    }
                    }.accessibilityIdentifier("routine.existing.open")
                }
                Section(store.t("notifications")) {
                    Toggle(store.t("routine.reminder"), isOn: $reminder)
                    if reminder { DatePicker(store.t("reminder.time"), selection: $reminderTime, displayedComponents: .hourAndMinute) }
                    if !store.preferences.remindersEnabled { Text(store.t("reminder.global.off")).font(.footnote) }
                }
            }.keyboardDone().navigationTitle(store.t("routine.new"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(store.t("cancel")) { dismiss() } }
                    ToolbarItem(placement: .primaryAction) { EditButton() }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(store.t("save")) {
                            let parts = store.engine.calendar.dateComponents([.hour, .minute], from: reminderTime)
                            if store.change({ data in
                                if let i = data.routines.firstIndex(where: { $0.id == draft.id }) { data.routines[i] = draft } else { data.routines.append(draft) }
                                let paused=store.engine.routineIsPaused(draft.id,in:data)
                                data.routineSchedules.removeAll { $0.routineID == draft.id }
                                data.routineSchedules.append(.init(routineID:draft.id,weekdays:weekdays.sorted(),paused:paused))
                                data.routineItems.removeAll { $0.routineID == draft.id }
                                for (rank,id) in selected.enumerated() { data.routineItems.append(.init(routineID: draft.id, taskID: id, rank: rank)) }
                                data.notificationPreferences.removeAll { $0.kind == "routine." + draft.id }
                                if reminder { data.notificationPreferences.append(.init(kind: "routine." + draft.id, enabled: true, hour: parts.hour ?? 9, minute: parts.minute ?? 0)) }
                            }) { dismiss() }
                        }.accessibilityIdentifier("routine.save").disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || weekdays.isEmpty)
                    }
                }
                .onAppear {
                    weekdays=Set(store.data.routineSchedules.first { $0.routineID == draft.id }?.weekdays ?? Array(1...7))
                    selected = store.data.routineItems.filter { $0.routineID == draft.id }.sorted { $0.rank < $1.rank }.map(\.taskID)
                    if let pref = store.data.notificationPreferences.first(where: { $0.kind == "routine." + draft.id }) {
                        reminder = pref.enabled
                        reminderTime = store.engine.calendar.date(bySettingHour: pref.hour, minute: pref.minute, second: 0, of: Date()) ?? Date()
                    }
                }
                .sheet(item: $editingStep) { TaskEditor(task: $0) }
                .sheet(isPresented: $addStep, onDismiss: {
                    for task in store.data.tasks where !previousTasks.contains(task.id) && !selected.contains(task.id) { selected.append(task.id) }
                }) { TaskEditor(domainID: draft.domainID, routineMode: true, routineWeekdays:weekdays.sorted()) }
        }
    }
}

struct WeekdayPresets: View {
    @Environment(AppStore.self) private var store
    @Binding var weekdays: Set<Int>
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(store.t("weekday.presets.help")).font(.footnote).foregroundStyle(.secondary)
            Button(store.t("weekday.all")) { weekdays = Set(1...7) }.accessibilityIdentifier("weekday.all")
            Button(store.t("weekday.workdays")) { weekdays = Set(2...6) }.accessibilityIdentifier("weekday.workdays")
            Button(store.t("weekday.weekend")) { weekdays = [1, 7] }.accessibilityIdentifier("weekday.weekend")
        }.buttonStyle(.borderless)
    }
}

struct WeeklyPlanScreen: View {
    @Environment(AppStore.self) private var store
    @State private var selected = Date()
    @State private var weeklyNote = ""
    @State private var deciding = false
    @State private var taskDay: WeeklyTaskDay?
    @State private var editingTask: PlannedTaskRecord?
    private var days: [Date] {
        let start = store.engine.calendar.dateInterval(of: .weekOfYear, for: selected)!.start
        return (0..<7).map { store.engine.addingDays($0, to: start) }
    }
    private var rows: [TaskOccurrenceRecord] { store.data.occurrences.filter { $0.day >= store.engine.key(days[0]) && $0.day <= store.engine.key(days[6]) && !["cancelled","moved","skipped"].contains($0.status) } }
    var body: some View {
        List {
            Section {
                HStack {
                    Button { selected = store.engine.addingDays(-7, to: selected) } label: { Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44) }.accessibilityLabel(store.t("week.previous"))
                    Spacer(); Text(days[0], format: .dateTime.day().month()); Text(" - "); Text(days[6], format: .dateTime.day().month()); Spacer()
                    Button { selected = store.engine.addingDays(7, to: selected) } label: { Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44) }.accessibilityLabel(store.t("week.next"))
                }.buttonStyle(.borderless)
                DatePicker(store.t("date"), selection: $selected, displayedComponents: .date)
                NavigationLink(destination: TaskListScreen()) { Label(store.t("tasks.habits"), systemImage: "checklist") }
                Text(store.t("week.edit.help")).font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(days, id: \.self) { day in
                Section {
                    let items = store.occurrences(on: day).filter { !["cancelled","moved","skipped"].contains($0.status) }
                    let load=store.engine.workload(store.data,on:day)
                    if let capacity=load.capacity {
                        Text(store.t("capacity.free")+": "+load.minutes.formatted(.number.locale(store.locale))+" / "+String(capacity)+" "+store.t("minutes"))
                        if load.excess > 0 { Text(store.t("capacity.excess")+": "+load.excess.formatted(.number.locale(store.locale))).foregroundStyle(Color.mihenRed) }
                    }
                    if load.unknown > 0 { NavigationLink(destination:DayCapacityScreen(day:day)) { Text(store.t("week.withoutTime")+": "+String(load.unknown)) } }
                    if items.isEmpty { Text(store.t("week.room")).font(.caption).foregroundStyle(.secondary) }
                    ForEach(items) { row in
                        OccurrenceRow(occurrence: row)
                        if let task = store.data.tasks.first(where: { $0.id == row.taskID && !$0.archived }) {
                            Button(store.t("task.edit")) { editingTask = task }
                                .accessibilityIdentifier("weekly.edit." + task.id)
                        }
                    }
                    Button { taskDay = WeeklyTaskDay(date: day) } label: {
                        Label(store.t("week.addTask"), systemImage: "plus.circle")
                    }.accessibilityIdentifier("weekly.add." + store.engine.key(day))
                } header: { Text(day, format: .dateTime.weekday(.wide).day().month()) }
            }
            Section(store.t("week.focus.select")) {
                let key=store.engine.key(days[0])
                let focus=store.data.weeklyFocuses.filter { $0.week == key }.sorted { $0.rank < $1.rank }
                if focus.isEmpty { Text(store.t("week.focus.empty")) }
                ForEach(focus) { row in Text(store.taskTitle(row.title)) }
                NavigationLink(destination:WeeklyFocusEditor(week:selected)) { Text(store.t("week.focus.select")) }
                NavigationLink(destination:CapacityScreen()) { Text(store.t("capacity.title")) }.accessibilityIdentifier("weekly.capacity")
            }
            Section(store.t("week.review.title")) {
                let loads = days.map { store.engine.workload(store.data, on: $0) }
                let overloaded = loads.filter { $0.excess > 0 }.count
                let unknown = loads.reduce(0) { $0 + $1.unknown }
                if loads.contains(where: { $0.capacity != nil }) {
                    Text(store.t("week.review.overloaded") + ": \(overloaded)")
                } else { Text(store.t("week.review.noCapacity")) }
                if unknown > 0 { Text(store.t("week.withoutTime") + ": \(unknown)") }
                Text(store.t("week.review.help")).font(.footnote).foregroundStyle(.secondary)
                Button(store.t("week.decide")) { deciding = true }.accessibilityIdentifier("weekly.review")
            }
            Section {
                DisclosureGroup(store.t("week.time.details")) {
                    let workloads = days.map { store.engine.workload(store.data, on: $0) }
                    let minutes = workloads.reduce(0.0) { $0 + $1.minutes }
                    Text(store.t("week.knownTime") + ": " + minutes.formatted(.number.locale(store.locale)) + " " + store.t("minutes"))
                    Text(store.t("week.withoutTime") + ": \(workloads.reduce(0) { $0 + $1.unknown })").font(.caption)
                }.accessibilityIdentifier("weekly.time.details")
            }
            Section(store.t("week.intention")) {
                TextField(store.t("week.intention.help"), text: $weeklyNote, axis: .vertical).accessibilityIdentifier("weekly.note")
                Button(store.t("save")) {
                    let start = days[0], end = store.engine.addingDays(7, to: start)
                    store.change { data in
                        if let i = data.journals.firstIndex(where: { $0.kind == "weekly" && $0.date >= start && $0.date < end && $0.domainID == nil }) { data.journals[i].text = weeklyNote }
                        else { data.journals.append(.init(date: start, kind: "weekly", text: weeklyNote)) }
                    }
                }.disabled(weeklyNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Section {
                DisclosureGroup(store.t("week.backlog")) {
                    let lower = store.engine.key(store.engine.addingDays(-30, to: days[0]))
                    let upper = min(store.engine.key(days[0]), store.engine.key(Date()))
                    ForEach(store.data.occurrences.filter { $0.day >= lower && $0.day < upper && ["planned","partial"].contains($0.status) }.sorted { $0.day > $1.day }) { row in
                        VStack(alignment: .leading) { Text(row.day).font(.caption); OccurrenceRow(occurrence: row) }
                    }
                    Text(store.t("week.backlog.help")).font(.footnote)
                }
                NavigationLink(destination: ReportsScreen()) { Text(store.t("reports")) }
                NavigationLink(destination: JournalScreen()) { Text(store.t("reviews")) }
            }
        }.navigationTitle(store.t("weekly.plan"))
            .sheet(isPresented: $deciding) { WeeklyDecisionScreen(rows: rows.filter { ["planned","partial"].contains($0.status) }) }
            .sheet(item: $taskDay, onDismiss: refreshWeek) { day in TaskEditor(startDate: day.date) }
            .sheet(item: $editingTask, onDismiss: refreshWeek) { TaskEditor(task: $0) }
            .task(id: store.engine.key(days[0])) {
                let engine = store.engine, start = days[0], end = days[6]
                store.change { engine.materialize(&$0, from: start, through: end) }
                weeklyNote = store.data.journals.first { $0.kind == "weekly" && $0.domainID == nil && $0.date >= start && $0.date < engine.addingDays(7, to: start) }?.text ?? ""
            }
    }
    private func refreshWeek() {
        let engine = store.engine, start = days[0], end = days[6]
        store.change { engine.materialize(&$0, from: start, through: end) }
    }
}
private struct WeeklyTaskDay: Identifiable {
    let id = UUID()
    let date: Date
}
