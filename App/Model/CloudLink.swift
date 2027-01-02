import CloudKit
import Foundation

// Reaches the Board through the owner's private iCloud storage, so no private network is needed.
//
// A device leaves a request there. A Mac that can reach the Board (the "relay") picks it up, passes it
// on and leaves the answer. The request carries the device's own Board key, so the Board decides what
// is allowed; the relay adds no access of its own. CloudKit encrypts every field that says anything.

enum Cloud {
    /// Set in builds that are signed for iCloud. Other builds simply don't offer it.
    static var container: CKContainer? {
        guard let name = Bundle.main.object(forInfoDictionaryKey: "OrivCloudContainer") as? String, name.hasPrefix("iCloud.") else { return nil }
        return CKContainer(identifier: name)
    }

    static let zone = CKRecordZone(zoneName: "Board")
    static let request = "Request"
    static let reply = "Reply"
    /// A request older than this is dropped, so nothing happens long after you asked for it.
    static let patience: TimeInterval = 45

    /// How long to wait before looking for a reply again: short at first, so a quick reply shows
    /// quickly, then longer, and never shorter than iCloud asked for.
    static func replyPause(after lookups: Int, retryAfter: Double? = nil) -> Duration {
        let grown = min(4, 0.5 * pow(1.5, Double(lookups)))
        return .milliseconds(Int(max(grown, retryAfter ?? 0) * 1000))
    }

    /// iCloud is slowing us down and says for how long. Nothing was saved.
    static func slowedDown(_ error: CKError) -> Double? {
        [.requestRateLimited, .zoneBusy, .serviceUnavailable].contains(error.code) ? error.retryAfterSeconds ?? 0 : nil
    }

    static func pack(_ data: Data) throws -> Data { data.isEmpty ? data : try (data as NSData).compressed(using: .zlib) as Data }
    static func unpack(_ data: Data) throws -> Data { data.isEmpty ? data : try (data as NSData).decompressed(using: .zlib) as Data }

    static func ready() async throws -> CKDatabase {
        guard let container else { throw BoardError(text: "This build of Oriv Board has no iCloud link") }
        switch try await container.accountStatus() {
        case .available: break
        case .noAccount: throw BoardError(text: "Sign in to iCloud in Settings first")
        default: throw BoardError(text: "iCloud is not available right now")
        }
        return container.privateCloudDatabase
    }
}

struct CloudLink: BoardLink {
    var key: String

    func call(_ method: String, _ path: String, body: Data?) async throws -> Data {
        try ChiefKeyRoute.allowRelay(path)
        let database: CKDatabase
        let packed: Data
        do {
            database = try await Cloud.ready()
            packed = try Cloud.pack(body ?? Data())
        } catch {
            throw BoardError(text: error.localizedDescription, outcome: .refused)
        }
        let id = UUID().uuidString
        let request = CKRecord(recordType: Cloud.request, recordID: CKRecord.ID(recordName: "request-\(id)", zoneID: Cloud.zone.zoneID))
        request.encryptedValues["method"] = method
        request.encryptedValues["path"] = path
        request.encryptedValues["key"] = key
        request.encryptedValues["body"] = packed
        do {
            _ = try await database.save(request)
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            throw BoardError(text: "No Mac is passing messages on yet. On a Mac that reaches the Board, switch on Settings, iCloud link.", outcome: .refused)
        } catch let error as CKError where Cloud.slowedDown(error) != nil {
            let seconds = Cloud.slowedDown(error) ?? 0
            throw BoardError(text: seconds > 0 ? "iCloud asked to wait \(Int(seconds.rounded(.up))) seconds. Try again then." : "iCloud is busy. Try again in a moment.",
                             outcome: .refused, retryAfter: seconds)
        } catch let error as CKError {
            switch error.code {
            case .notAuthenticated:
                throw BoardError(text: "Sign in to iCloud in Settings first", outcome: .refused)
            case .networkUnavailable:
                throw BoardError(text: "You're offline", outcome: .refused)
            case .permissionFailure, .quotaExceeded, .invalidArguments, .serverRejectedRequest:
                throw BoardError(text: "iCloud refused the request: \(error.localizedDescription)", outcome: .refused)
            default:
                throw BoardError(text: "iCloud did not confirm the request", outcome: .unclear)
            }
        }
        let answer = CKRecord.ID(recordName: "reply-\(id)", zoneID: Cloud.zone.zoneID)
        let started = ContinuousClock.now
        var lookups = 0, asked: Double?
        while ContinuousClock.now - started < .seconds(Cloud.patience) {
            do {
                try await Task.sleep(for: Cloud.replyPause(after: lookups, retryAfter: asked))
            } catch {
                // Nobody waits for this any more: take the request and any reply away.
                let asked = request.recordID
                Task.detached { _ = try? await database.deleteRecord(withID: asked); _ = try? await database.deleteRecord(withID: answer) }
                throw error
            }
            lookups += 1
            let record: CKRecord
            do { record = try await database.record(for: answer); asked = nil } catch {
                asked = (error as? CKError)?.retryAfterSeconds
                continue
            }
            Task { try? await database.deleteRecord(withID: answer) }
            let status = record.encryptedValues["status"] as Int? ?? 0
            let data = try Cloud.unpack(record.encryptedValues["body"] as Data? ?? Data())
            guard status == 200 else { throw BoardError.fromRelay(status: status, body: data, outcome: record.encryptedValues["outcome"] as String?) }
            return data
        }
        _ = try? await database.deleteRecord(withID: request.recordID)
        throw BoardError(text: "The Mac that passes messages on didn't answer in time. Look at the chat before you send it again.", status: BoardError.unclearStatus)
    }

    /// The one-time code travels the same way; no key exists yet.
    static func pair(code: String, name: String) async throws -> String {
        let reply = try await CloudLink(key: "").call("POST", "/v1/pair", body: JSONEncoder().encode(["code": code, "name": name]))
        guard let key = try JSONDecoder().decode([String: String].self, from: reply)["key"] else { throw BoardError(text: "The Board sent no key") }
        return key
    }
}

#if os(macOS)
/// Runs on a Mac that can reach the Board.
actor CloudRelay {
    private let address: URL
    private var token: CKServerChangeToken?
    private var seen: Set<String> = []
    private var lastRequest = Date.distantPast
    private var nudge: CheckedContinuation<Void, Never>?

    init(address: URL) { self.address = address }

    /// Called when iCloud says something arrived.
    func wake() {
        nudge?.resume()
        nudge = nil
    }

    func run(say: @Sendable @escaping (String?) -> Void) async {
        while !Task.isCancelled {
            do {
                let database = try await Cloud.ready()
                try await prepare(database)
                say(nil)
                while !Task.isCancelled {
                    try await pass(database)
                    // Quick while a device is in use, easy on iCloud when none is.
                    await rest(Date.now.timeIntervalSince(lastRequest) < 300 ? 2 : 10)
                }
            } catch is CancellationError {
            } catch let error as CKError {
                if error.code == .changeTokenExpired { token = nil }
                say("iCloud had a problem (\(error.code.rawValue)). Trying again.")
                await rest(max(10, error.retryAfterSeconds ?? 0))
            } catch {
                say(error.localizedDescription)
                await rest(30)
            }
        }
    }

    private func rest(_ seconds: Double) async {
        let alarm = Task { try? await Task.sleep(for: .seconds(seconds)); self.wake() }
        await withCheckedContinuation { nudge = $0 }
        alarm.cancel()
    }

    private func prepare(_ database: CKDatabase) async throws {
        _ = try await database.save(Cloud.zone)
        let subscription = CKDatabaseSubscription(subscriptionID: "board-requests")
        subscription.recordType = Cloud.request
        subscription.notificationInfo = { let info = CKSubscription.NotificationInfo(); info.shouldSendContentAvailable = true; return info }()
        _ = try? await database.save(subscription)
    }

    private func pass(_ database: CKDatabase) async throws {
        var more = true
        while more {
            let changes = try await database.recordZoneChanges(inZoneWith: Cloud.zone.zoneID, since: token)
            token = changes.changeToken
            more = changes.moreComing
            for (id, result) in changes.modificationResultsByID {
                guard let record = try? result.get().record else { continue }
                let age = Date.now.timeIntervalSince(record.creationDate ?? .distantPast)
                if record.recordType == Cloud.request, !seen.contains(id.recordName) {
                    seen.insert(id.recordName)
                    if age < Cloud.patience { lastRequest = .now; Task { await self.answer(record, database) } } else { _ = try? await database.deleteRecord(withID: id) }
                } else if record.recordType == Cloud.reply, age > 600 {
                    _ = try? await database.deleteRecord(withID: id)
                }
            }
        }
        if seen.count > 5000 { seen.removeAll() }
    }

    static func relayStatus(for error: any Error) -> Int {
        guard let board = error as? BoardError, board.refused else { return BoardError.unclearStatus }
        return board.unpaired ? 401 : board.status ?? 400
    }

    private func answer(_ request: CKRecord, _ database: CKDatabase) async {
        let values = request.encryptedValues
        let id = request.recordID.recordName.replacingOccurrences(of: "request-", with: "")
        let reply = CKRecord(recordType: Cloud.reply, recordID: CKRecord.ID(recordName: "reply-\(id)", zoneID: Cloud.zone.zoneID))
        var status = 200, data = Data()
        var outcome: ChiefOutcome?
        do {
            guard let method = values["method"] as String?, let path = values["path"] as String?, path.hasPrefix("/v1/") else { throw BoardError(text: "The request could not be read", status: 400) }
            try ChiefKeyRoute.allowRelay(path)
            guard let body = try? Cloud.unpack(values["body"] as Data? ?? Data()) else {
                throw BoardError(text: "The request could not be read", status: 400)
            }
            data = try await DirectLink(address: address, key: values["key"] as String? ?? "", relayed: true).call(method, path, body: body.isEmpty ? nil : body)
        } catch {
            status = Self.relayStatus(for: error)
            outcome = (error as? BoardError)?.outcome
            data = Data(error.localizedDescription.utf8)
        }
        do {
            var packed = try Cloud.pack(data)
            // CloudKit takes at most 1 MB in one record.
            if packed.count > 900_000 { status = BoardError.unclearStatus; outcome = nil; packed = try Cloud.pack(Data("That answer is too long to send through iCloud".utf8)) }
            reply.encryptedValues["status"] = status
            if let outcome { reply.encryptedValues["outcome"] = outcome.rawValue }
            reply.encryptedValues["body"] = packed
            _ = try await database.save(reply)
        } catch { return }
        _ = try? await database.deleteRecord(withID: request.recordID)
    }
}
#endif
