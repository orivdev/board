import Foundation
import Security

struct BoardError: LocalizedError, Sendable {
    var text: String
    var unpaired = false
    var errorDescription: String? { text }
}

/// A way to reach the Board. Each call is one request and its answer.
protocol BoardLink: Sendable {
    func call(_ method: String, _ path: String, body: Data?) async throws -> Data
}

/// Directly over the network: this Mac, or a private network such as Tailscale.
struct DirectLink: BoardLink {
    var address: URL
    var key: String

    func call(_ method: String, _ path: String, body: Data?) async throws -> Data {
        guard let url = URL(string: path, relativeTo: address) else { throw BoardError(text: "The address is not right") }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code != .cancelled {
            throw BoardError(text: "The Board isn't answering")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let said = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            throw BoardError(text: said ?? "The Board had a problem (\(status))", unpaired: status == 401)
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
    private static let testing = ProcessInfo.processInfo.environment["ORIV_BOARD_PICTURES"] != nil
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
