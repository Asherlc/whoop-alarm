import SwiftUI

struct ContentView: View {
    let model: AlarmModel
    let account: DofekAccount
    let recurring: RecurringAlarmModel

    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.timeZone) private var timezone
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .largeTitle) private var alarmTimeSize = 60.0
    @State private var showClearConfirmation = false
    @State private var wakeTime = Date.now
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var sheetRoute: SheetRoute?
    @State private var editingRecurring = false
    @State private var repeatDays: Set<String> = []
    @State private var editedSchedule: DofekAlarmSchedule?

    private enum SheetRoute: Identifiable {
        case account
        case editor

        var id: Self { self }
    }

    private static let weekdays = [
        "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY", "SUNDAY",
    ]

    private let alarmGreen = Color(red: 0.11, green: 0.24, blue: 0.18)

    private var canControlAlarm: Bool { model.isConnected && !model.isBusy }
    private var skipLabel: String {
        if let wake = recurring.state?.nextWake?.date, !calendar.isDateInToday(wake) {
            return "Skip next"
        }
        return "Skip today"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                alarmCard
                accountEntry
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

                if let message = recurring.message {
                    Text(message)
                        .font(.footnote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: 520)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .sheet(item: $sheetRoute) { route in
            switch route {
            case .account:
                DofekAccountSheet()
                    .environment(account)
            case .editor:
                editor
            }
        }
        .confirmationDialog("Turn off the programmed alarm?", isPresented: $showClearConfirmation, titleVisibility: .visible) {
            Button("Turn off", role: .destructive) {
                Task {
                    if recurring.state?.enabled == true {
                        await recurring.setEnabled(false, timezone: timezone)
                    } else {
                        await model.clear()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(recurring.state?.enabled == true
                ? "This turns off your WHOOP schedule in Dofek and clears its programmed wake on the connected strap."
                : "This clears the wake time stored on the strap.")
        }
        .task { await model.observeEvents() }
        .task { await model.monitorConnection() }
        .task(id: account.isSignedIn) { await recurring.accountChanged(timezone: timezone) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await recurring.refresh(timezone: timezone) }
            }
        }
        .onChange(of: model.lastFiredWake) { _, wake in
            if let wake {
                Task { await recurring.armAfterFiring(wake, timezone: timezone) }
            }
        }
        .onChange(of: model.connectedDeviceID) { _, device in
            if device != nil {
                Task { await recurring.refresh(timezone: timezone) }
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

    // Dofek account entry — compact, accessible, near alarm settings
    private var accountEntry: some View {
        Button(action: { sheetRoute = .account }) {
            HStack(spacing: 10) {
                Image(systemName: account.isSignedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                    .foregroundStyle(account.isSignedIn ? .green : .secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dofek account")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(account.isSignedIn ? "Signed in" : "Sign in to sync alarms")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityLabel(account.isSignedIn ? "Dofek account, signed in" : "Sign in to Dofek account")
        .accessibilityHint("Opens Dofek account settings")
        .disabled(recurring.isBusy)
    }

    private var controls: some View {
        let row = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))

        return VStack(alignment: .leading, spacing: 12) {
            if let state = recurring.state {
                recurringHeader(state)
            } else if model.scheduledAlarm != nil {
                Toggle(isOn: Binding(get: { true }, set: { if !$0 { showClearConfirmation = true } })) {
                    Text("One-time alarm").font(.headline)
                }
                .tint(.green)
                .disabled(!canControlAlarm)
                .accessibilityHint("Turn off to clear the stored wake time")
            } else {
                Text("One-time alarm").font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }

            if recurring.state == nil, let alarm = model.scheduledAlarm, alarm > .now, !dynamicTypeSize.isAccessibilitySize {
                weekStrip(for: alarm)
            }

            if model.isVibrating {
                stopButton.buttonStyle(.borderedProminent)
            }

            row {
                Button {
                    Task { await recurring.skip(timezone: timezone) }
                } label: {
                    Text(skipLabel)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!recurring.canSkip)

                Button(action: edit) {
                    Text(recurring.state != nil ? "Edit schedule" : (model.scheduledAlarm == nil ? "Set alarm" : "Edit time"))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(recurring.state != nil ? recurring.isBusy : !canControlAlarm)
            }

            if recurring.state == nil {
                Text(account.isSignedIn ? "Load your Dofek schedule to skip a wake." : "Sign in to Dofek to manage repeat days and skip a wake.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if recurring.needsStrapSync {
                Button("Sync strap") { Task { await recurring.synchronize(timezone: timezone) } }
                    .buttonStyle(.bordered)
                    .disabled(!canControlAlarm || recurring.isBusy)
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
            Task {
                await model.refresh()
                await recurring.refresh(timezone: timezone)
            }
        } label: {
            Label(account.isSignedIn ? "Refresh" : "Read alarm", systemImage: "arrow.clockwise")
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .disabled(recurring.isBusy || (!canControlAlarm && !account.isSignedIn))

        if !model.isVibrating {
            stopButton.buttonStyle(.bordered)
        }
    }

    private func recurringHeader(_ state: DofekAlarmState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { state.enabled }, set: { enabled in
                if enabled {
                    Task { await recurring.setEnabled(true, timezone: timezone) }
                } else {
                    showClearConfirmation = true
                }
            })) {
                Text("Wake schedule").font(.headline)
            }
            .tint(.green)
            .disabled(recurring.isBusy)

            if let schedule = state.schedules.first(where: { $0.id == state.nextWake?.scheduleId })
                ?? state.schedules.first {
                repeatRow(Set(schedule.days), editable: false)
            }

            if let skipped = state.skippedWake?.date {
                let synchronized = state.nextWake?.date.map { $0 == model.scheduledAlarm } ?? false
                Text(synchronized
                    ? "Skipped \(skipped.formatted(.dateTime.weekday().month(.abbreviated).day()))"
                    : "Skip saved in Dofek. Sync the strap to finish.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let next = state.nextWake?.date, next != model.scheduledAlarm {
                Text("Dofek next wake: \(next.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if state.hasOtherActiveAlarms {
                Text("Other WHOOP alarms are active. Manage them in the WHOOP app.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !state.enabled && model.scheduledAlarm != nil && !recurring.needsStrapSync {
                Button("Clear strap wake", role: .destructive) { showClearConfirmation = true }
                    .buttonStyle(.bordered)
                    .disabled(!canControlAlarm || recurring.isBusy)
            }
        }
    }

    private func repeatRow(_ enabledDays: Set<String>, editable: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 75 : 38), spacing: 4)], spacing: 4) {
            ForEach(Self.weekdays.indices, id: \.self) { index in
                let day = Self.weekdays[index]
                let weekday = (index + 1) % 7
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

    private var editor: some View {
        NavigationStack {
            Form {
                if editingRecurring {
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
                    Button("Cancel") { sheetRoute = nil }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : "Save", action: save)
                        .disabled(isSaving || (editingRecurring ? repeatDays.isEmpty || recurring.isBusy : !canControlAlarm))
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
    }

    private func edit() {
        editingRecurring = recurring.state != nil
        let state = recurring.state
        editedSchedule = state?.schedules.first(where: { $0.id == state?.nextWake?.scheduleId })
            ?? state?.schedules.first
        repeatDays = Set(editedSchedule?.days ?? Array(Self.weekdays.prefix(5)))

        let components = editedSchedule?.wakeTime.split(separator: ":").compactMap { Int($0) } ?? []
        let time = components.count == 3
            ? calendar.date(bySettingHour: components[0], minute: components[1], second: 0, of: .now)
            : nil
        wakeTime = time ?? model.scheduledAlarm.flatMap { $0 > .now ? $0 : nil }
            ?? calendar.nextDate(after: .now, matching: DateComponents(hour: 7, minute: 0), matchingPolicy: .nextTime)
            ?? .now.addingTimeInterval(3600)
        saveError = nil
        sheetRoute = .editor
    }

    private func save() {
        if editingRecurring {
            saveRecurring()
            return
        }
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
                sheetRoute = nil
            } else {
                saveError = model.message ?? "Couldn't program the wake time. Try again."
            }
        }
    }

    private func saveRecurring() {
        guard !isSaving, !repeatDays.isEmpty else { return }
        let time = calendar.dateComponents([.hour, .minute], from: wakeTime)
        let schedule = DofekAlarmSchedule(
            id: editedSchedule?.id,
            wakeTime: String(format: "%02d:%02d:00", time.hour ?? 7, time.minute ?? 0),
            enabled: editedSchedule?.enabled ?? true,
            days: Self.weekdays.filter { repeatDays.contains($0) }
        )
        isSaving = true
        Task {
            defer { isSaving = false }
            if await recurring.save(schedule, timezone: timezone) {
                sheetRoute = nil
            } else {
                saveError = recurring.message ?? "Couldn’t save the Dofek schedule."
            }
        }
    }
}
