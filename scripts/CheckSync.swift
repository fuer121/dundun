// macOS: swiftc -O Core/*.swift Phone/Accounts.swift scripts/CheckSync.swift -o .build/check-sync
// Run .build/check-sync from the repository root after installing Server dependencies.
import Foundation

@MainActor
private final class Phone {
    let endpoint: URL
    let login: LoginSession
    let file = WorkoutArchiveFile(url: URL.temporaryDirectory.appending(path: UUID().uuidString))
    var accounts = AccountArchive()

    init(_ endpoint: URL, _ code: String, create: Bool = false) async throws {
        self.endpoint = endpoint
        login = try await AccountAPI.post("login", Authorization(provider: "apple", code: code), endpoint: endpoint)
        accounts.ownership.select(login.id)
        if create {
            struct ProfileEdit: Encodable { let nickname: String; let revision = 0 }
            accounts.active.member = try await AccountAPI.post("profile", ProfileEdit(nickname: code),
                                                               login, endpoint: endpoint)
        } else {
            struct Session: Decodable { let profile: MemberProfile }
            let session: Session = try await AccountAPI.post("session", [String: String](), login, endpoint: endpoint)
            accounts.active.member = session.profile
        }
    }

    deinit { try? FileManager.default.removeItem(at: file.url) }

    struct Metrics {
        var requests = 0, sent = 0, received = 0, writes = 0
        var ms = 0.0
    }

    @discardableResult
    func sync(incremental: Bool = true) async throws -> Metrics {
        var metrics = Metrics()
        let start = DispatchTime.now().uptimeNanoseconds
        try await WorkoutBackup.synchronize(owner: login.id, incremental: incremental, snapshot: { self.accounts }, send: { request in
            metrics.requests += 1
            metrics.sent += request.workouts.count
            let result: WorkoutBackup.Response = try await AccountAPI.post("sync", request, self.login, endpoint: self.endpoint)
            switch result.history {
            case .full(let records), .page(let records, _, _, _): metrics.received += records.count
            }
            return result
        }, commit: { next in
            do { try self.file.write(WorkoutArchive(accounts: next)) } catch { return false }
            self.accounts = next
            metrics.writes += 1
            return true
        })
        metrics.ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        return metrics
    }
}

@main @MainActor
private struct CheckSync {
    static func main() async throws {
        // Only synthetic accounts on a disposable loopback server; no production configuration.
        let server = Process(), pipe = Pipe()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        server.arguments = ["node", "--input-type=module", "-e", """
            import { service } from './Server/server.js'
            const server = service(':memory:', async ({code}) => code)
            server.listen(0,'127.0.0.1',()=>console.log(server.address().port))
            process.stdin.on('end',()=>server.close()).resume()
            """]
        server.standardInput = Pipe()
        server.standardOutput = pipe
        try server.run()
        defer { server.terminate() }
        let port = String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let port = UInt16(port), let endpoint = URL(string: "http://127.0.0.1:\(port)") else {
            throw URLError(.cannotConnectToHost)
        }
        let legacy = CommandLine.arguments.contains("--legacy")
        for count in legacy ? [501] : [100, 1_000, 10_000] {
            try await run(endpoint, count: count, legacy: legacy)
        }
    }

    static func run(_ endpoint: URL, count: Int, legacy: Bool) async throws {
        let code = String(count)
        let a = try await Phone(endpoint, code, create: true)
        func record(_ offset: Int) -> Workout {
            Workout(id: UUID(), startedAt: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(offset)),
                    duration: 45, count: 20, detected: 19, confidence: 0.92)
        }
        let history = (0..<count).reversed().map(record)
        a.accounts.active.workouts = history
        let seed = try await a.sync()
        precondition(seed.sent == count && a.accounts.active.pendingBackupCount == 0)
        let b = try await Phone(endpoint, code)
        let restore = try await b.sync()
        let disk = try b.file.read().accounts!.active
        precondition(disk.workouts == history && disk.uploaded == Set(history.map(\.id)))
        precondition(restore.requests == (legacy ? 1 : (count+499)/500) && restore.received == count)
        precondition((disk.syncCursor == nil) == legacy)
        print("\(count) restore: \(restore.requests) pages, \(restore.received) rows, \(ms(restore.ms)) ms")
        for incremental in legacy ? [true] : [true, false] {
            let device = incremental ? b : a
            var times = [Double]()
            // Switching to full mode invalidates the old incremental position once.
            if !incremental { try await device.sync(incremental: false) }
            for _ in 0..<7 {
                let idle = try await device.sync(incremental: incremental)
                precondition(idle.sent == 0 && idle.writes == 0 && idle.requests == 1)
                precondition(idle.received == (incremental && !legacy ? 0 : count))
                times.append(idle.ms)
            }
            print("idle \(incremental && !legacy ? "v2" : "full"): \(incremental && !legacy ? 0 : count) rows, 0 writes, median \(ms(times.sorted()[3])) ms")
        }
        if !legacy { try await a.sync() } // Re-enable pages from the beginning after full mode.
        let late = record(-1)
        b.accounts.active.workouts.append(late)
        let pending = b.accounts
        let add = try await b.sync()
        precondition(add.sent == 1 && add.received == (legacy ? count+1 : 1))
        b.accounts = pending // Simulate losing the response before saving the receipt.
        let retry = try await b.sync()
        precondition(retry.sent == 1 && retry.received == add.received)
        let other = try await a.sync()
        precondition(other.sent == 0 && other.received == add.received)
        precondition(a.accounts.active.workouts == history + [late] && a.accounts.active == b.accounts.active)
        print("add \(ms(add.ms)) ms, retry from prior cursor \(ms(retry.ms)) ms, second device \(ms(other.ms)) ms; \(count+1) unique rows")
        if !legacy {
            b.accounts.active.syncCursor = "invalid"
            let recovered = try await b.sync()
            precondition(recovered.sent == 0 && recovered.received == count+1 && b.accounts.active == a.accounts.active)
            let conflict = Workout(id: late.id, startedAt: late.startedAt, duration: 45, count: 21, detected: 19, confidence: 0.92)
            b.accounts.active.workouts[count] = conflict
            b.accounts.active.uploaded.remove(late.id)
            let before = b.accounts.active
            do {
                try await b.sync()
                preconditionFailure("Expected HTTP 409")
            } catch AccountError.conflict {
                precondition(b.accounts.active == before)
            }
        }
    }

    static func ms(_ time: Double) -> String { String(format: "%.2f", time) }
}
