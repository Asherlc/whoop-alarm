import Foundation
import Observation

@MainActor
@Observable
final class RecurringAlarmModel {
    private let account: DofekAccount
    private let strap: AlarmModel

    private(set) var state: DofekAlarmState?
    private(set) var isBusy = false
    private(set) var message: String?
    private var pendingClear: Date?

    init(account: DofekAccount, strap: AlarmModel) {
        self.account = account
        self.strap = strap
    }

    var canSkip: Bool {
        guard let state, let wake = state.nextWake?.date else { return false }
        return state.canSkip && wake > .now && strap.scheduledAlarm == wake
            && strap.isConnected && !strap.isBusy && !isBusy
    }

    var needsStrapSync: Bool {
        guard let state, !state.hasOtherActiveAlarms else { return false }
        return state.nextWake?.date.map { $0 != strap.scheduledAlarm }
            ?? (pendingClear != nil && (pendingClear == strap.scheduledAlarm || !strap.hasReadAlarm))
    }

    func accountChanged(timezone: TimeZone) async {
        state = nil
        pendingClear = nil
        message = nil
        await refresh(timezone: timezone)
    }

    func refresh(timezone: TimeZone) async {
        await perform {
            state = try await account.alarmSchedule(timezone: timezone.identifier)
        }
    }

    func save(_ schedule: DofekAlarmSchedule, timezone: TimeZone) async -> Bool {
        await changeSchedule {
            try await account.saveAlarmSchedule(schedule, timezone: timezone.identifier)
        }
    }

    func setEnabled(_ enabled: Bool, timezone: TimeZone) async {
        _ = await changeSchedule {
            try await account.setAlarmScheduleEnabled(enabled, timezone: timezone.identifier)
        }
    }

    func skip(timezone: TimeZone) async {
        guard canSkip, let wake = state?.nextWake, let device = strap.connectedDeviceID else { return }
        await perform {
            let updated = try await account.skipAlarm(wake, timezone: timezone.identifier)
            state = updated
            guard strap.connectedDeviceID == device, strap.scheduledAlarm == wake.date else {
                message = "Dofek recorded the skip. Sync the strap to finish."
                return
            }
            await applyToStrap(updated)
        }
    }

    func armAfterFiring(_ firedWake: Date, timezone: TimeZone) async {
        guard state?.nextWake?.date == firedWake, let device = strap.connectedDeviceID else { return }
        await perform {
            let updated = try await account.alarmSchedule(timezone: timezone.identifier)
            state = updated
            guard strap.connectedDeviceID == device, strap.scheduledAlarm == nil else { return }
            await applyToStrap(updated)
        }
    }

    func synchronize(timezone: TimeZone) async {
        await perform {
            let updated = try await account.alarmSchedule(timezone: timezone.identifier)
            state = updated
            if pendingClear != nil && !strap.hasReadAlarm { await strap.refresh() }
            await applyToStrap(updated)
        }
    }

    private func changeSchedule(_ change: () async throws -> DofekAlarmState) async -> Bool {
        let previousWake = state?.nextWake?.date
        let previousDevice = strap.connectedDeviceID
        return await perform {
            let updated = try await change()
            state = updated
            pendingClear = updated.nextWake == nil ? previousWake : nil
            guard let previousDevice, strap.connectedDeviceID == previousDevice else { return }
            await applyToStrap(updated)
        }
    }

    private func applyToStrap(_ updated: DofekAlarmState) async {
        guard strap.isConnected, !updated.hasOtherActiveAlarms else { return }
        if let wake = updated.nextWake?.date {
            guard wake > .now, strap.scheduledAlarm != wake else { return }
            if !(await strap.program(at: wake)) {
                message = "The schedule is saved in Dofek. The strap still needs to be synced."
            }
        } else if let pendingClear, strap.scheduledAlarm == pendingClear {
            if await strap.clear() {
                self.pendingClear = nil
            } else {
                message = "The schedule is off in Dofek. The strap did not confirm the change."
            }
        }
    }

    @discardableResult
    private func perform(_ work: () async throws -> Void) async -> Bool {
        guard account.isSignedIn, !isBusy else { return false }
        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            try await work()
            return true
        } catch is CancellationError {
            return false
        } catch {
            message = error.localizedDescription
            return false
        }
    }
}
