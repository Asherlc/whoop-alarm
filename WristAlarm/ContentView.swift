import SwiftUI

struct ContentView: View {
    let model: AlarmModel
    let recurring: RecurringAlarmModel

    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .largeTitle) private var alarmTimeSize = 60.0
    @State private var showClearConfirmation = false
    @State private var wakeTime = Date.now
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var editorMode: EditorMode?
    @State private var repeatDays: Set<Int> = []

    private enum EditorMode: Identifiable {
        case oneTime
        case repeating

        var id: Self { self }
    }

    private static let weekdays = [2, 3, 4, 5, 6, 7, 1]
    private static let privacyPolicy = URL(string: "https://raw.githubusercontent.com/Asherlc/whoop-alarm/refs/heads/main/PRIVACY.md")!

    private let alarmGreen = Color(red: 0.11, green: 0.24, blue: 0.18)

    private var canControlAlarm: Bool { model.isConnected && !model.isBusy && !recurring.isBusy }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                alarmCard
                controls

                if let event = model.lastEvent {
                    Label(event, systemImage: "waveform")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if model.isConnected && !model.alarmEventsAvailable {
                    Text("Live tap feedback unavailable")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let message = model.message {
                    Text(message)
                        .font(.footnote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Link("Privacy Policy", destination: Self.privacyPolicy)
                    .font(.footnote)
                    .frame(minHeight: 44)
            }
            .frame(maxWidth: 520)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .sheet(item: $editorMode) { mode in
            editor(repeating: mode == .repeating)
        }
        .confirmationDialog("Turn off the programmed alarm?", isPresented: $showClearConfirmation, titleVisibility: .visible) {
            Button("Turn off", role: .destructive) {
                Task {
                    if recurring.schedule?.enabled == true {
                        await recurring.setEnabled(false, calendar: calendar)
                    } else {
                        await model.clear()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(recurring.schedule?.enabled == true
                ? "The repeat alarm turns off on your iPhone. Connect the strap to clear its programmed wake."
                : "This clears the wake time stored on the strap.")
        }
        .task { await model.observeEvents() }
        .task { await model.monitorConnection() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await recurring.synchronize(calendar: calendar) }
            }
        }
        .onChange(of: model.lastFiredWake) { _, wake in
            if let wake {
                Task { await recurring.armAfterFiring(wake, calendar: calendar) }
            }
        }
        .onChange(of: model.hasReadAlarm) { _, hasReadAlarm in
            if hasReadAlarm {
                Task { await recurring.synchronize(calendar: calendar) }
            }
        }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                title.fixedSize(horizontal: true, vertical: false)
                Spacer()
                connectionButton.fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 8) {
                title
                connectionButton
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: some View {
        Text("Wrist Alarm")
            .font(.title2.bold())
            .accessibilityAddTraits(.isHeader)
    }

    private var connectionButton: some View {
        Button {
            if model.isConnected {
                model.disconnect()
            } else {
                Task { await model.connect() }
            }
        } label: {
            HStack(spacing: 6) {
                if model.isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: model.isConnected ? "checkmark.circle.fill" : "dot.radiowaves.left.and.right")
                        .accessibilityHidden(true)
                }
                Text(model.isConnected || model.isBusy ? model.connectionLabel : "Connect WHOOP")
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        .disabled(model.isBusy)
        .accessibilityHint(model.isConnected ? "Disconnects the strap" : "Finds and connects your strap")
    }

    private var alarmCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(model.isVibrating ? "Strap alarm" : "Next alarm", systemImage: "alarm")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.mint)
                .accessibilityAddTraits(.isHeader)

            if model.isVibrating {
                Text("Vibrating now").font(.largeTitle.bold())
            } else if let alarm = model.scheduledAlarm, alarm > .now {
                Text(alarm, format: .dateTime.hour().minute())
                    .font(.system(size: alarmTimeSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                Text(alarm, format: .dateTime.weekday().month(.abbreviated).day())
                    .font(.subheadline)
            } else if let alarm = model.scheduledAlarm {
                Text("Wake time has passed").font(.title2.bold())
                Text(alarm.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline)
            } else if model.hasReadAlarm {
                Text("No wake time reported").font(.title2.bold())
            } else {
                Text(model.isConnected ? "Alarm state unknown" : "Strap disconnected")
                    .font(.title2.bold())
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .background(alarmGreen.gradient, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }

    private var controls: some View {
        let row = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        let schedule = recurring.schedule
        let repeating = schedule?.enabled == true

        return VStack(alignment: .leading, spacing: 12) {
            if let schedule {
                repeatHeader(schedule)
            }

            if !repeating {
                if model.scheduledAlarm != nil && !recurring.canSyncConnectedStrap {
                    Toggle(isOn: Binding(get: { true }, set: { if !$0 { showClearConfirmation = true } })) {
                        Text("One-time alarm").font(.headline)
                    }
                    .tint(.green)
                    .disabled(!canControlAlarm)
                    .accessibilityHint("Turn off to clear the stored wake time")
                } else if schedule == nil {
                    Text("One-time alarm").font(.headline)
                        .accessibilityAddTraits(.isHeader)
                }

                if let alarm = model.scheduledAlarm, alarm > .now, !dynamicTypeSize.isAccessibilitySize {
                    weekStrip(for: alarm)
                }
            }

            if model.isVibrating {
                stopButton.buttonStyle(.borderedProminent)
            }

            row {
                if repeating {
                    Button {
                        Task { await recurring.skip(calendar: calendar) }
                    } label: {
                        Text("Skip next").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(recurring.isBusy || recurring.upcomingSkip(calendar: calendar) != nil
                              || recurring.nextWake(calendar: calendar) == nil)
                } else {
                    Button { edit(repeating: false) } label: {
                        Text(model.scheduledAlarm == nil ? "Set alarm" : "Edit time")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canControlAlarm || recurring.canSyncConnectedStrap)
                }

                Button { edit(repeating: true) } label: {
                    Text(schedule == nil ? "Repeat days" : "Edit schedule")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(recurring.isBusy)
            }

            if recurring.needsStrapSync(calendar: calendar) {
                if recurring.canSyncConnectedStrap {
                    Button("Sync strap") { Task { await recurring.synchronize(calendar: calendar, explicit: true) } }
                        .buttonStyle(.bordered)
                        .disabled(!canControlAlarm)
                } else {
                    Text("Connect your strap to sync the alarm change.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            row { secondaryControls }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private var secondaryControls: some View {
        Button {
            Task { await model.refresh() }
        } label: {
            Label("Read alarm", systemImage: "arrow.clockwise")
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .disabled(!canControlAlarm)

        if !model.isVibrating {
            stopButton.buttonStyle(.bordered)
        }
    }

    private func repeatHeader(_ schedule: RepeatAlarmSchedule) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { schedule.enabled }, set: { enabled in
                if enabled {
                    Task { await recurring.setEnabled(true, calendar: calendar) }
                } else {
                    showClearConfirmation = true
                }
            })) {
                Text("Repeat alarm").font(.headline)
            }
            .tint(.green)
            .disabled(recurring.isBusy)

            repeatRow(schedule.weekdays, editable: false)

            if let skipped = recurring.upcomingSkip(calendar: calendar) {
                Text("Skip planned for \(skipped.formatted(.dateTime.weekday().month(.abbreviated).day()))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let next = recurring.nextWake(calendar: calendar), next != model.scheduledAlarm {
                Text("Next repeat wake: \(next.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func repeatRow(_ enabledDays: Set<Int>, editable: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 75 : 38), spacing: 4)], spacing: 4) {
            ForEach(Self.weekdays, id: \.self) { day in
                let weekday = day - 1
                let selected = enabledDays.contains(day)
                if editable {
                    Button {
                        if selected { repeatDays.remove(day) } else { repeatDays.insert(day) }
                    } label: {
                        Text(calendar.veryShortWeekdaySymbols[weekday])
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                    .background(selected ? Color.accentColor.opacity(0.22) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel(calendar.weekdaySymbols[weekday])
                    .accessibilityAddTraits(selected ? .isSelected : [])
                } else {
                    Text(calendar.veryShortWeekdaySymbols[weekday])
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(selected ? Color.accentColor.opacity(0.22) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel(calendar.weekdaySymbols[weekday])
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .accessibilityLabel("Repeat days")
    }

    private var stopButton: some View {
        Button {
            Task { await model.stopVibration() }
        } label: {
            Label("Stop vibration", systemImage: "stop.circle")
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .disabled(!canControlAlarm)
    }

    @ViewBuilder
    private func weekStrip(for alarm: Date) -> some View {
        let today = calendar.startOfDay(for: .now)
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        if days.contains(where: { calendar.isDate($0, inSameDayAs: alarm) }) {
            HStack(spacing: 4) {
                ForEach(days, id: \.self) { day in
                    let isAlarmDay = calendar.isDate(day, inSameDayAs: alarm)
                    VStack(spacing: 2) {
                        Text(day, format: .dateTime.weekday(.narrow))
                        Text(day, format: .dateTime.day()).monospacedDigit()
                    }
                    .font(.caption2.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .foregroundStyle(isAlarmDay ? Color.white : Color.primary)
                    .background(
                        isAlarmDay ? alarmGreen : Color(uiColor: .tertiarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.formatted(.dateTime.weekday().month().day()))
                    .accessibilityAddTraits(isAlarmDay ? .isSelected : [])
                }
            }
        }
    }

    private func editor(repeating: Bool) -> some View {
        NavigationStack {
            Form {
                if repeating {
                    DatePicker("Wake time", selection: $wakeTime, displayedComponents: .hourAndMinute)
                    Section("Repeat days") {
                        repeatRow(repeatDays, editable: true)
                    }
                    .disabled(isSaving)
                } else {
                    DatePicker("Wake time", selection: $wakeTime, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .accessibilityLabel("Wake time")
                        .disabled(isSaving)
                }

                if let saveError {
                    Text(saveError).font(.footnote).foregroundStyle(.red)
                }
            }
            .navigationTitle("Wake time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { editorMode = nil }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : "Save", action: repeating ? saveRecurring : save)
                        .disabled(isSaving || (repeating ? repeatDays.isEmpty || recurring.isBusy : !canControlAlarm))
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
        .onAppear { prepareEditor(repeating: repeating) }
    }

    private func edit(repeating: Bool) {
        editorMode = repeating ? .repeating : .oneTime
    }

    private func prepareEditor(repeating: Bool) {
        let schedule = recurring.schedule
        repeatDays = schedule?.weekdays ?? Set(Self.weekdays.prefix(5))
        let defaultWake = calendar.nextDate(
            after: .now,
            matching: DateComponents(hour: 7, minute: 0),
            matchingPolicy: .nextTime
        ) ?? .now.addingTimeInterval(3600)
        if repeating, let schedule {
            wakeTime = calendar.nextDate(
                after: .now,
                matching: DateComponents(hour: schedule.hour, minute: schedule.minute),
                matchingPolicy: .strict
            ) ?? defaultWake
        } else {
            wakeTime = model.scheduledAlarm.flatMap { $0 > .now ? $0 : nil } ?? defaultWake
        }
        saveError = nil
    }

    private func save() {
        guard !isSaving, canControlAlarm else { return }
        guard let minute = calendar.dateInterval(of: .minute, for: wakeTime)?.start, minute > .now else {
            saveError = "Choose a future wake time."
            return
        }

        isSaving = true
        saveError = nil
        Task {
            defer { isSaving = false }
            if await model.program(at: minute) {
                editorMode = nil
            } else {
                saveError = model.message ?? "Couldn't program the wake time. Try again."
            }
        }
    }

    private func saveRecurring() {
        guard !isSaving, !repeatDays.isEmpty else { return }
        let time = calendar.dateComponents([.hour, .minute], from: wakeTime)
        let schedule = RepeatAlarmSchedule(
            enabled: recurring.schedule?.enabled ?? true,
            hour: time.hour ?? 7,
            minute: time.minute ?? 0,
            weekdays: repeatDays
        )
        isSaving = true
        Task {
            defer { isSaving = false }
            await recurring.save(schedule, calendar: calendar)
            editorMode = nil
        }
    }
}
