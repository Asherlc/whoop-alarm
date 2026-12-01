import Foundation
import Security
import Observation

/// Dofek account authentication service using password grant flow.
/// Stores only the session token in the app's Keychain.
@MainActor
@Observable
final class DofekAccount {

    // MARK: - Constants

    private static let baseURL = "https://dofek.fit"
    private static let loginPath = "/auth/login/password"
    private static let logoutPath = "/auth/logout"

    private static let keychainService = "com.asherlc.wristalarm.dofek"
    private static let keychainAccount = "session"

    // MARK: - State

    private(set) var session: String?
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    var isSignedIn: Bool { session != nil }

    // MARK: - Init

    init() {
        loadSessionFromKeychain()
    }

    // MARK: - Public API

    /// Sign in with email and password via Dofek password grant.
    /// Persists the session to Keychain before updating isSignedIn.
    /// Never erases a valid session due to a transport error.
    /// Password is cleared from local state by the caller after completion.
    func signIn(email: String, password: String) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let response = try await performLogin(email: email, password: password)
            // Persist successful session before flipping isSignedIn.
            try saveSessionToKeychain(response.session)
            session = response.session
        } catch {
            // Transport / auth errors: keep any existing valid session.
            errorMessage = error.localizedDescription
        }
    }

    /// Sign out: calls server logout, then deletes local session and Keychain entry.
    /// A 401 (already revoked) is treated as successful revocation.
    /// Never erases a valid session due to a transport or unexpected server error.
    func signOut() async {
        guard !isLoading else { return }
        guard let token = session else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            try await performLogout(token: token)
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        do {
            try deleteSessionFromKeychain()
        } catch {
            errorMessage = "Keychain error: \(error.localizedDescription)"
            return
        }

        session = nil
    }

    // MARK: - Alarm API

    func alarmSchedule(timezone: String) async throws -> DofekAlarmState {
        try await performAlarmRequest(
            procedure: "whoopAlarm.schedule",
            method: .get,
            input: AlarmTimezoneInput(timezone: timezone)
        )
    }

    func saveAlarmSchedule(_ schedule: DofekAlarmSchedule, timezone: String) async throws -> DofekAlarmState {
        try await performAlarmRequest(
            procedure: "whoopAlarm.save",
            method: .post,
            input: SaveAlarmInput(schedule: schedule, timezone: timezone)
        )
    }

    func setAlarmScheduleEnabled(_ enabled: Bool, timezone: String) async throws -> DofekAlarmState {
        try await performAlarmRequest(
            procedure: "whoopAlarm.setEnabled",
            method: .post,
            input: SetEnabledInput(enabled: enabled, timezone: timezone)
        )
    }

    func skipAlarm(_ expectedWake: DofekAlarmWake, timezone: String) async throws -> DofekAlarmState {
        try await performAlarmRequest(
            procedure: "whoopAlarm.skipNext",
            method: .post,
            input: SkipNextInput(expectedWake: expectedWake, timezone: timezone)
        )
    }

    // MARK: - Network

    /// One persistent ephemeral session with all cookie storage disabled.
    private let urlSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        return URLSession(configuration: config, delegate: RedirectRejectingDelegate(), delegateQueue: nil)
    }()

    private func performLogin(email: String, password: String) async throws -> LoginResponse {
        guard let url = URL(string: Self.baseURL + Self.loginPath) else {
            throw DofekError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body = LoginRequest(email: email, password: password)
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await urlSession.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw DofekError.invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            if httpResponse.statusCode == 401 {
                throw DofekError.unauthorized
            }
            if let errorResponse = try? JSONDecoder().decode(ErrorResponse.self, from: data),
               let error = errorResponse.error {
                throw DofekError.serverError(error)
            }
            throw DofekError.httpError(httpResponse.statusCode)
        }

        let loginResponse = try JSONDecoder().decode(LoginResponse.self, from: data)
        guard !loginResponse.session.isEmpty else {
            throw DofekError.missingSession
        }
        return loginResponse
    }

    private func performLogout(token: String) async throws {
        guard let url = URL(string: Self.baseURL + Self.logoutPath) else {
            throw DofekError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (_, response) = try await urlSession.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw DofekError.invalidResponse
        }

        if httpResponse.statusCode == 401 {
            // Already revoked – treat as successful revocation.
            return
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw DofekError.httpError(httpResponse.statusCode)
        }
    }

    private enum AlarmHTTPMethod: String {
        case get = "GET"
        case post = "POST"
    }

    private func performAlarmRequest<Input: Encodable>(
        procedure: String,
        method: AlarmHTTPMethod,
        input: Input
    ) async throws -> DofekAlarmState {
        guard let token = session, !token.isEmpty else {
            throw DofekError.loginRequired
        }
        let requestToken = token

        let request = try makeAlarmRequest(procedure: procedure, method: method, input: input, token: requestToken)
        let (data, response) = try await urlSession.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw DofekError.invalidResponse
        }

        if httpResponse.statusCode == 401 {
            handleUnauthorizedAlarmResponse(for: requestToken)
            throw DofekError.loginRequired
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            if let failure = try? JSONDecoder().decode(TRPCFailureEnvelope.self, from: data),
               let message = failure.error.message, !message.isEmpty {
                throw DofekError.serverError(message)
            }
            throw DofekError.httpError(httpResponse.statusCode)
        }

        let envelope = try JSONDecoder().decode(TRPCSuccessEnvelope<DofekAlarmState>.self, from: data)
        guard let state = envelope.result.data else {
            throw DofekError.invalidResponse
        }

        guard session == requestToken else {
            throw DofekError.sessionChanged
        }

        return state
    }

    private func makeAlarmRequest<Input: Encodable>(
        procedure: String,
        method: AlarmHTTPMethod,
        input: Input,
        token: String
    ) throws -> URLRequest {
        let endpoint = Self.baseURL + "/api/trpc/" + procedure
        guard var components = URLComponents(string: endpoint) else {
            throw DofekError.invalidURL
        }

        let inputData = try JSONEncoder().encode(input)
        guard let inputString = String(data: inputData, encoding: .utf8) else {
            throw DofekError.invalidResponse
        }

        var request: URLRequest
        switch method {
        case .get:
            components.queryItems = [URLQueryItem(name: "input", value: inputString)]
            guard let url = components.url else { throw DofekError.invalidURL }
            request = URLRequest(url: url)
            request.httpMethod = "GET"
        case .post:
            guard let url = components.url else { throw DofekError.invalidURL }
            request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.httpBody = inputData
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func handleUnauthorizedAlarmResponse(for requestToken: String) {
        guard session == requestToken else { return }
        try? deleteSessionFromKeychain()
        guard session == requestToken else { return }
        session = nil
        errorMessage = DofekError.loginRequired.localizedDescription
    }

    // MARK: - Keychain

    /// Reads the persisted session. Explicitly ignores "not found"; throws on other errors.
    private func loadSessionFromKeychain() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.keychainService,
            kSecAttrAccount as String: Self.keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecSuccess,
           let data = result as? Data,
           let session = String(data: data, encoding: .utf8) {
            self.session = session
        } else if status != errSecItemNotFound {
            errorMessage = "Failed to load session from Keychain: \(status)"
        }
    }

    /// One query: update the existing item, otherwise add it.
    private func saveSessionToKeychain(_ session: String) throws {
        let data = Data(session.utf8)

        let updateQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.keychainService,
            kSecAttrAccount as String: Self.keychainAccount
        ]
        let updateAttributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(updateQuery as CFDictionary, updateAttributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus == errSecItemNotFound {
            let addQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: Self.keychainService,
                kSecAttrAccount as String: Self.keychainAccount,
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            ]
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus != errSecSuccess {
                throw DofekError.keychainFailure(addStatus)
            }
            return
        }
        throw DofekError.keychainFailure(updateStatus)
    }

    private func deleteSessionFromKeychain() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.keychainService,
            kSecAttrAccount as String: Self.keychainAccount
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw DofekError.keychainFailure(status)
        }
    }

    // MARK: - Types

    private struct LoginRequest: Encodable {
        let email: String
        let password: String
    }

    private struct LoginResponse: Decodable {
        let session: String
        let redirect: String?
        let isNewUser: Bool?
    }

    private struct ErrorResponse: Decodable {
        let error: String?
    }

    private struct AlarmTimezoneInput: Encodable {
        let timezone: String
    }

    private struct SaveAlarmInput: Encodable {
        let schedule: DofekAlarmSchedule
        let timezone: String
    }

    private struct SetEnabledInput: Encodable {
        let enabled: Bool
        let timezone: String
    }

    private struct SkipNextInput: Encodable {
        let expectedWake: DofekAlarmWake
        let timezone: String
    }

    private struct TRPCSuccessEnvelope<T: Decodable>: Decodable {
        let result: TRPCResult<T>
    }

    private struct TRPCResult<T: Decodable>: Decodable {
        let data: T?
    }

    private struct TRPCFailureEnvelope: Decodable {
        let error: TRPCErrorPayload
    }

    private struct TRPCErrorPayload: Decodable {
        let message: String?
    }

    private enum DofekError: LocalizedError {
        case invalidURL
        case invalidResponse
        case unauthorized
        case loginRequired
        case sessionChanged
        case httpError(Int)
        case missingSession
        case serverError(String)
        case keychainFailure(OSStatus)

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Invalid server URL"
            case .invalidResponse: return "Invalid server response"
            case .unauthorized: return "Invalid email or password"
            case .loginRequired: return "Please sign in to Dofek again"
            case .sessionChanged: return "Dofek session changed; please retry"
            case .httpError(let code): return "Server error (HTTP \(code))"
            case .missingSession: return "Server did not return a session token"
            case .serverError(let msg): return msg
            case .keychainFailure(let status): return "Keychain error (OSStatus \(status))"
            }
        }
    }

    /// Rejects redirects for credentialed requests. Allows same-origin HTTPS
    /// redirects only for non-credentialed requests to the canonical Dofek host.
    private final class RedirectRejectingDelegate: NSObject, URLSessionTaskDelegate {
        private static let allowedHost = "dofek.fit"

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            let original = task.originalRequest
            let carriesCredentials = original?.value(forHTTPHeaderField: "Authorization") != nil || original?.httpBody != nil
            guard !carriesCredentials else { return nil }

            guard let url = request.url,
                  url.scheme?.lowercased() == "https",
                  url.host?.lowercased() == Self.allowedHost else {
                return nil
            }
            return request
        }
    }
}

struct DofekAlarmState: Decodable, Equatable {
    let enabled: Bool
    let schedules: [DofekAlarmSchedule]
    let nextWake: DofekAlarmWake?
    let skippedWake: DofekAlarmWake?
    let canSkip: Bool
    let hasOtherActiveAlarms: Bool
}

struct DofekAlarmSchedule: Codable, Equatable {
    let id: String?
    let wakeTime: String
    let enabled: Bool
    let days: [String]
}

struct DofekAlarmWake: Codable, Equatable {
    let scheduleId: String
    let at: String

    var date: Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: at) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: at)
    }
}
