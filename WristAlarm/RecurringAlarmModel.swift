import Foundation
import Observation

struct RepeatAlarmSchedule: Codable, Equatable {
    var enabled: Bool
    let hour: Int
    let minute: Int
    let weekdays: Set<Int>

    func nextWake(after now: Date, calendar: Calendar, skipping skippedDay: DateComponents?) -> Date? {
        guard enabled else { return nil }
        let today = calendar.startOfDay(for: now)
        let time = DateComponents(hour: hour, minute: minute, second: 0)
        for offset in 0...14 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  weekdays.contains(calendar.component(.weekday, from: day)),
                  calendar.dateComponents([.era, .year, .month, .day], from: day) != skippedDay,
                  let wake = calendar.nextDate(
                      after: day.addingTimeInterval(-1), matching: time,
                      matchingPolicy: .nextTimePreservingSmallerComponents, repeatedTimePolicy: .first
                  ),
                  calendar.isDate(wake, inSameDayAs: day), wake > now else { continue }
            return wake
        }
        return nil
    }
}

@MainActor
@Observable
final class RecurringAlarmModel {
    private struct ArmedWake: Codable {
        let deviceID: UUID
        let date: Date
    }

    private struct Settings: Codable {
        var schedule: RepeatAlarmSchedule?
        var skippedDay: DateComponents?
        var armedWake: ArmedWake?
    }

    private static let settingsKey = "repeatAlarmSettings"
    private let strap: AlarmModel
    private let defaults: UserDefaults
    private var settings: Settings
    private(set) var isBusy = false

    init(strap: AlarmModel, defaults: UserDefaults = .standard) {
        self.strap = strap
        self.defaults = defaults
        settings = defaults.data(forKey: Self.settingsKey)
            .flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }

    var schedule: RepeatAlarmSchedule? { settings.schedule }

    var canSyncConnectedStrap: Bool {
        guard let deviceID = strap.connectedDeviceID else { return false }
        return schedule?.enabled == true || settings.armedWake?.deviceID == deviceID
    }

    func nextWake(calendar: Calendar, after now: Date = .now) -> Date? {
        schedule?.nextWake(after: now, calendar: calendar, skipping: settings.skippedDay)
    }

    func upcomingSkip(calendar: Calendar) -> Date? {
        guard let components = settings.skippedDay,
              let day = calendar.date(from: components),
              day >= calendar.startOfDay(for: .now) else { return nil }
        return day
    }

    func needsStrapSync(calendar: Calendar) -> Bool {
        guard let next = nextWake(calendar: calendar) else { return settings.armedWake != nil }
        if let deviceID = strap.connectedDeviceID, strap.hasReadAlarm {
            return strap.scheduledAlarm != next || settings.armedWake?.deviceID != deviceID
        }
        return settings.armedWake?.date != next
    }

    func save(_ schedule: RepeatAlarmSchedule, calendar: Calendar) async {
        guard !isBusy else { return }
        settings.schedule = schedule
        settings.skippedDay = nil
        persist()
        await synchronize(calendar: calendar, explicit: true)
    }

    func setEnabled(_ enabled: Bool, calendar: Calendar) async {
        guard !isBusy, settings.schedule != nil else { return }
        settings.schedule?.enabled = enabled
        settings.skippedDay = nil
        persist()
        await synchronize(calendar: calendar, explicit: enabled)
    }

    func skip(calendar: Calendar) async {
        guard !isBusy, upcomingSkip(calendar: calendar) == nil,
              let wake = nextWake(calendar: calendar) else { return }
        settings.skippedDay = calendar.dateComponents([.era, .year, .month, .day], from: wake)
        persist()
        await synchronize(calendar: calendar)
    }

    func armAfterFiring(_ wake: Date, calendar: Calendar) async {
        guard settings.armedWake?.date == wake, settings.armedWake?.deviceID == strap.connectedDeviceID else { return }
        await synchronize(calendar: calendar, firedWake: wake)
    }

    func synchronize(calendar: Calendar, explicit: Bool = false, firedWake: Date? = nil) async {
        guard !isBusy, !strap.isBusy, let deviceID = strap.connectedDeviceID else { return }
        isBusy = true
        defer { isBusy = false }

        let armed = settings.armedWake
        if !strap.hasReadAlarm && firedWake == nil {
            guard explicit else { return }
            await strap.refresh()
            guard strap.connectedDeviceID == deviceID, strap.hasReadAlarm else { return }
        }

        if let next = nextWake(calendar: calendar, after: max(.now, firedWake ?? .distantPast)) {
            let existing = strap.scheduledAlarm
            if !explicit {
                guard armed == nil || armed?.deviceID == deviceID else { return }
                guard existing == nil || existing == next || existing == armed?.date else { return }
            }
            if existing != next {
                guard await strap.program(at: next) else { return }
            }
            settings.armedWake = ArmedWake(deviceID: deviceID, date: next)
        } else {
            guard let armed, armed.deviceID == deviceID, strap.hasReadAlarm else { return }
            if strap.scheduledAlarm == armed.date {
                guard await strap.clear() else { return }
            }
            settings.armedWake = nil
        }
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Self.settingsKey)
    }
}
