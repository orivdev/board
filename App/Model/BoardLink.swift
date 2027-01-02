import Foundation
import Security

struct BoardError: LocalizedError, Sendable {
    var text: String
    var unpaired = false
    var status: Int?
    var outcome: ChiefOutcome?
    /// Seconds iCloud asked to wait before the next try.
    var retryAfter: Double?
    var errorDescription: String? { text }
    var refused: Bool { status.map { (400..<500).contains($0) && ![408, 425, 429].contains($0) } ?? false }
    var finalHubReply: Bool { (status == 200 || refused) && outcome?.terminal == true }
    static let questionAnswered = "This question was already answered. Open the chat to see."
    static let unclearStatus = 504
    static let updateChief = "Update the Board to use this"
    static let chiefOff = "Switch on the Chief first"
    static let changed = "This changed. Read it again."

    static func fromRelay(status: Int, body: Data, outcome: String? = nil) -> Self {
        Self(text: String(data: body, encoding: .utf8) ?? "The Board had a problem",
             unpaired: status == 401, status: status, outcome: outcome.flatMap(ChiefOutcome.init(rawValue:)))
    }
}

/// A way to reach the Board. Each call is one request and its answer.
protocol BoardLink: Sendable {
    func call(_ method: String, _ path: String, body: Data?) async throws -> Data
}

enum ChiefKeyRoute {
    static let path = "/v1/chief/key"
    static let relayHeader = "X-Oriv-Relay"

    static func takeInput(_ input: inout String, removing: Bool) -> String? {
        defer { input = "" }
        return removing ? nil : input
    }

    static func matches(_ path: String) -> Bool {
        URLComponents(string: path)?.path == Self.path
    }

    static func allowRelay(_ path: String) throws {
        if matches(path) { throw BoardError(text: "Use a direct Mac connection to change the Claude key", status: 403) }
    }
}

private final class NoKeyRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// Directly over the network: this Mac, or a private network such as Tailscale.
struct DirectLink: BoardLink {
    var address: URL
    var key: String
    var relayed = false

    func call(_ method: String, _ path: String, body: Data?) async throws -> Data {
        if relayed { try ChiefKeyRoute.allowRelay(path) }
        guard let url = URL(string: path, relativeTo: address) else { throw BoardError(text: "The address is not right") }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        if relayed { request.setValue("icloud", forHTTPHeaderField: ChiefKeyRoute.relayHeader) }
        let (data, response): (Data, URLResponse)
        do {
            if ChiefKeyRoute.matches(path) {
                let configuration = URLSessionConfiguration.ephemeral
                configuration.httpShouldSetCookies = false
                let session = URLSession(configuration: configuration)
                defer { session.finishTasksAndInvalidate() }
                (data, response) = try await session.data(for: request, delegate: NoKeyRedirects())
            } else {
                (data, response) = try await URLSession.shared.data(for: request)
            }
        } catch let error as URLError where error.code != .cancelled {
            switch error.code {
            case .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
                throw BoardError(text: "Couldn't connect to the Board", outcome: .refused)
            default:
                throw BoardError(text: "The Board isn't answering")
            }
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let response = try? JSONDecoder().decode([String: String].self, from: data)
            let text = ChiefKeyRoute.matches(path) ? "The Board did not confirm the Claude key change"
                : response?["error"] ?? "The Board had a problem (\(status))"
            throw BoardError(text: text, unpaired: status == 401, status: status,
                             outcome: response?["outcome"].flatMap(ChiefOutcome.init(rawValue:)))
        }
        return data
    }

    /// Swaps a one-time code for this device's own key.
    static func pair(address: URL, code: String, name: String) async throws -> String {
        let body = try JSONEncoder().encode(["code": code, "name": name])
        let reply = try await DirectLink(address: address, key: "").call("POST", "/v1/pair", body: body)
        guard let key = try JSONDecoder().decode([String: String].self, from: reply)["key"] else { throw BoardError(text: "The Board sent no key") }
        return key
    }
}

/// The device's key lives in the keychain, on this device only.
enum Keychain {
    /// Builds without a developer team can't use the newer keychain, so fall back to the Mac's older one.
    private static let kinds = [true, false]

    private static func item(_ modern: Bool) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Bundle.main.bundleIdentifier ?? "dev.oriv.board", kSecAttrAccount as String: "board", kSecUseDataProtectionKeychain as String: modern]
    }

    #if DEBUG
    /// Test runs keep the key in memory, so they never touch the keychain.
    private static let testing: Bool = {
        let process = ProcessInfo.processInfo
        return process.environment["ORIV_BOARD_PICTURES"] != nil ||
            process.environment["ORIV_BOARD_HEADLESS_TEST"] == "1" ||
            process.environment["XCTestConfigurationFilePath"] != nil ||
            process.environment["XCTestBundlePath"] != nil ||
            process.environment["ORIV_BOARD_SAMPLE_STATE"] != nil ||
            process.arguments.contains("-sample") || process.arguments.contains("-unpaired-sample")
    }()
    nonisolated(unsafe) private static var forNow: String?
    #endif

    static func read() -> String? {
        #if DEBUG
        if testing { return forNow }
        #endif
        for kind in kinds {
            var query = item(kind)
            query[kSecReturnData as String] = true
            var found: CFTypeRef?
            if SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data { return String(data: data, encoding: .utf8) }
        }
        return nil
    }

    static func save(_ key: String) throws {
        #if DEBUG
        if testing { forNow = key; return }
        #endif
        remove()
        for kind in kinds {
            var new = item(kind)
            new[kSecValueData as String] = Data(key.utf8)
            new[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            if SecItemAdd(new as CFDictionary, nil) == errSecSuccess { return }
        }
        throw BoardError(text: "The key could not be saved in the keychain")
    }

    static func remove() {
        #if DEBUG
        if testing { forNow = nil; return }
        #endif
        for kind in kinds { SecItemDelete(item(kind) as CFDictionary) }
    }
}
