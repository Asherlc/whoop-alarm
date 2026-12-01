import Observation
import SwiftUI
import WhoopBLE

@MainActor
@Observable
final class AlarmModel {
    private let client = WhoopBleClient()
    private var device: WhoopDevice?
    private var connectionState: WhoopBleClientState = .idle
    private var alarmNeedsRefresh = false
    private var lastVibrationTap: Date?

    private(set) var isBusy = false
    private(set) var scheduledAlarm: Date?
    private(set) var hasReadAlarm = false
    private(set) var alarmEventsAvailable = false
    private(set) var isVibrating = false
    private(set) var lastEvent: String?
    private(set) var lastFiredWake: Date?
    private(set) var message: String?

    var isConnected: Bool { connectionState == .ready || connectionState == .streaming }
    var connectedDeviceID: UUID? { isConnected ? device?.id : nil }

    var connectionLabel: String {
        if isConnected { return device?.name ?? "WHOOP connected" }
        if isBusy && device == nil { return "Looking for WHOOP…" }
        if device != nil { return "Connecting to WHOOP…" }
        return "No strap connected"
    }

    func connect() async {
        await perform {
            guard let found = await client.discover() else {
                throw ConnectionIssue.strapNotFound(bluetoothAvailable: client.isBluetoothAvailable)
            }
            device = found
            do {
                try await client.connect(to: found)
            } catch {
                client.disconnect()
                device = nil
                connectionState = .idle
                throw error
            }
            connectionState = client.state
            try await readAlarm()
        }
    }

    func disconnect() {
        client.disconnect()
        device = nil
        connectionState = .idle
        alarmEventsAvailable = false
        isVibrating = false
        lastEvent = nil
        lastFiredWake = nil
        lastVibrationTap = nil
        alarmNeedsRefresh = false
        message = nil
        forgetAlarm()
    }

    func refresh() async {
        guard isConnected else { return }
        await perform { try await readAlarm() }
    }

    func program(at date: Date) async -> Bool {
        guard isConnected, let peripheralID = device?.id else { return false }
        return await perform {
            forgetAlarm()
            try await client.setAlarm(at: date)
            let state = client.state
            guard device?.id == peripheralID, state == .ready || state == .streaming else {
                throw WhoopBleAlarmError.disconnected
            }
            scheduledAlarm = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
            hasReadAlarm = true
        }
    }

    @discardableResult
    func clear() async -> Bool {
        guard isConnected, let peripheralID = device?.id else { return false }
        return await perform {
            forgetAlarm()
            try await client.clearScheduledAlarm()
            let state = client.state
            guard device?.id == peripheralID, state == .ready || state == .streaming else {
                throw WhoopBleAlarmError.disconnected
            }
            hasReadAlarm = true
        }
    }

    func stopVibration() async {
        guard isConnected else { return }
        await perform {
            try await client.stopAlarmVibration()
            guard device != nil else { return }
            isVibrating = false
            lastEvent = "Vibration stopped"
        }
    }

    func observeEvents() async {
        for await event in client.alarmEvents() {
            guard event.peripheralID == device?.id else { continue }
            switch event.kind {
            case .doubleTap:
                lastEvent = "Double tap detected"
                if isVibrating { lastVibrationTap = event.timestamp }
            case .fired:
                lastEvent = "Alarm fired"
                isVibrating = true
                lastVibrationTap = nil
                if let scheduledAlarm, scheduledAlarm <= event.timestamp {
                    lastFiredWake = scheduledAlarm
                    forgetAlarm()
                }
                alarmNeedsRefresh = true
            case .hapticsFired:
                isVibrating = true
            case .hapticsTerminated:
                isVibrating = false
                let tapToStop = lastVibrationTap.map { event.timestamp.timeIntervalSince($0) }
                lastEvent = tapToStop.map { (0...1).contains($0) } == true
                    ? "Vibration dismissed on strap"
                    : "Vibration ended"
                lastVibrationTap = nil
            case .scheduled, .cleared:
                alarmNeedsRefresh = true
            }
        }
    }

    func monitorConnection() async {
        while !Task.isCancelled {
            if device != nil {
                let wasConnected = isConnected
                connectionState = client.state
                alarmEventsAvailable = isConnected && client.alarmEventsAvailable
                if wasConnected && !isConnected {
                    isVibrating = false
                    lastEvent = nil
                    lastFiredWake = nil
                    lastVibrationTap = nil
                    forgetAlarm()
                } else if isConnected && !isBusy && (!wasConnected || alarmNeedsRefresh) {
                    alarmNeedsRefresh = false
                    await refresh()
                }
            }
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
        }
    }

    private func readAlarm() async throws {
        forgetAlarm()
        do {
            let date = try await client.scheduledAlarm()
            guard device != nil else { return }
            scheduledAlarm = date
        } catch WhoopBleAlarmError.alarmStateUnknown {
            guard device != nil else { return }
        }
        hasReadAlarm = true
    }

    private func forgetAlarm() {
        hasReadAlarm = false
        scheduledAlarm = nil
    }

    @discardableResult
    private func perform(_ work: () async throws -> Void) async -> Bool {
        guard !isBusy else { return false }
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

    private enum ConnectionIssue: LocalizedError {
        case strapNotFound(bluetoothAvailable: Bool)

        var errorDescription: String? {
            switch self {
            case .strapNotFound(true):
                "Keep your strap nearby and connected in the WHOOP app, then try again."
            case .strapNotFound(false):
                "Turn on Bluetooth and allow Wrist Alarm to use it in Settings, then try again."
            }
        }
    }
}
