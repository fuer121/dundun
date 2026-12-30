import Foundation
import Security

struct LoginSession: Codable, Equatable {
    let id: String
    let provider: String
    let token: String
}

struct Authorization: Encodable {
    let provider: String
    let code: String
    var nonce: String? = nil
    var phone: String? = nil
    var challenge: String? = nil
    var rankingByDefault: Bool? = nil
}

private struct Empty: Codable {}
private struct SessionInfo: Decodable { let profile: MemberProfile }
private struct Backup: Codable {
    var profile: MemberProfile? = nil
    let goal: Int
    let goalSets: Int?
    let repsPerSet: Int?
    let workouts: [Workout]
    var changed: Bool? = nil
}

enum AccountError: Error { case expired, unavailable, rejected, storage, limited, invalidCode, profileRequired, conflict }

enum SessionVault {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.dundun.session",
         kSecAttrAccount as String: AccountAPI.endpoint?.absoluteString ?? "disabled"]
    }
    static func read() throws -> LoginSession? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw AccountError.storage }
        return try JSONDecoder().decode(LoginSession.self, from: data)
    }
    static func save(_ login: LoginSession?) throws {
        guard let login else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw AccountError.storage }
            return
        }
        var fields = query
        fields[kSecValueData as String] = try JSONEncoder().encode(login)
        fields[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(fields as CFDictionary, nil) == errSecSuccess else { throw AccountError.storage }
    }
}

enum AccountAPI {
    static let endpoint: URL? = {
        #if DEBUG && targetEnvironment(simulator)
        if CommandLine.arguments.contains("-localAccounts") { return URL(string: "http://127.0.0.1:8787") }
        #endif
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "AccountURL") as? String,
              let url = URL(string: raw), url.scheme == "https", url.host != nil else { return nil }
        return url
    }()
    static func supportsSMS() async -> Bool {
        struct Status: Decodable { let smsEnabled: Bool }
        guard let endpoint else { return false }
        let request = URLRequest(url: endpoint.appending(path: "healthz"), timeoutInterval: 6)
        guard let (data,response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
        return (try? JSONDecoder().decode(Status.self, from: data))?.smsEnabled == true
    }
    static func post<T: Decodable>(_ path: String, _ body: some Encodable, _ login: LoginSession? = nil) async throws -> T {
        guard let endpoint else { throw AccountError.unavailable }
        var request = URLRequest(url: endpoint.appending(path: path), timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let login { request.setValue("Bearer " + login.token, forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONEncoder().encode(body)
        var (data, response) = try await URLSession.shared.data(for: request)
        // Older backup services still require the legacy companion key.
        if (response as? HTTPURLResponse)?.statusCode == 400, path == "sync",
           let encoded = request.httpBody, var fields = try JSONSerialization.jsonObject(with: encoded) as? [String: Any] {
            fields["companion"] = "momo"
            request.httpBody = try JSONSerialization.data(withJSONObject: fields)
            (data, response) = try await URLSession.shared.data(for: request)
        }
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 401 { throw AccountError.expired }
        if status == 409 { throw AccountError.conflict }
        if status == 429 { throw AccountError.limited }
        if status == 403 {
            if path == "friends" || path == "sync" { throw AccountError.profileRequired }
            throw AccountError.invalidCode
        }
        guard status == 200 else { throw AccountError.rejected }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

extension WorkoutStore {
    func saveMember(_ draft: MemberProfile, for session: LoginSession) async throws {
        guard login == session, sessionVerified, accounts.active.member?.number == draft.number else { throw AccountError.expired }
        guard draft.hasValidNickname else { throw AccountError.rejected }
        do {
            let saved: MemberProfile = try await AccountAPI.post("profile", draft, session)
            guard login == session else { throw AccountError.expired }
            guard saved.number == draft.number, saved.nickname == draft.normalizedNickname, saved.isComplete,
                  saved.revision > draft.revision, saved.avatar == draft.avatar else { throw AccountError.rejected }
            guard saved.revision >= (accounts.active.member?.revision ?? 0) else { throw AccountError.conflict }
            let firstSave = !accounts.hasCompletedProfile
            var next = accounts
            next.active.member = saved
            guard commit(next) else { throw AccountError.storage }
            if firstSave { syncAccount() }
        } catch AccountError.expired {
            if login == session { expire() }
            throw AccountError.expired
        } catch AccountError.conflict {
            syncAccount(checkSession: true)
            throw AccountError.conflict
        }
    }

    @discardableResult
    func updateProfile(_ edit: (inout TrainingProfile) -> Void) -> Bool {
        var next = accounts
        edit(&next.active)
        guard commit(next) else { return false }
        syncAccount()
        return true
    }

    func importGuestWorkouts() {
        guard login != nil, accounts.hasCompletedProfile else { return }
        var next = accounts
        next.importGuest()
        if commit(next) { syncAccount() }
    }

    func confirmWorkout(_ id: UUID) {
        guard sessionVerified, login?.id == accounts.ownership.active else { return }
        var next = accounts
        if next.confirmWorkout(id), commit(next) { syncAccount() }
    }

    func authorize(_ proof: Authorization, deleting: Bool) async {
        guard loaded, !busy, deleting == (login != nil) else { return }
        busy = true
        defer { busy = false; syncAccount(checkSession: true) }
        do {
            if deleting, let login {
                let _: Empty = try await AccountAPI.post("delete", proof, login)
                try exitAccount(delete: true)
            } else {
                var request = proof
                request.rankingByDefault = true
                let session: LoginSession = try await AccountAPI.post("login", request)
                guard UUID(uuidString: session.id) != nil, session.provider == proof.provider else { throw AccountError.rejected }
                var next = accounts
                next.ownership.select(session.id)
                try SessionVault.save(session)
                guard commit(next) else { try SessionVault.save(nil); return }
                sessionVerified = false
                login = session
                syncStatus = "等待备份"
            }
        } catch AccountError.expired { expire() }
        catch AccountError.invalidCode where proof.provider == "phone" { accountMessage = "验证码错误或已失效，请核对后重试。" }
        catch AccountError.limited { accountMessage = "操作过于频繁，请稍后再试。" }
        catch { accountMessage = "账户操作未完成，请检查网络并重新授权。" }
    }

    private func exitAccount(delete: Bool) throws {
        var next = accounts
        if delete { next.removeActive() } else { next.ownership.select("") }
        try SessionVault.save(nil)
        guard commit(next) else { try SessionVault.save(login); throw AccountError.storage }
        sessionVerified = false
        login = nil
        accountMessage = nil
    }

    func signOut() {
        guard let login, !busy else { return }
        do {
            try exitAccount(delete: false)
            Task { let _: Empty? = try? await AccountAPI.post("logout", Empty(), login) }
        } catch { accountMessage = "无法退出，请稍后重试。" }
    }

    private func expire() {
        sessionVerified = false
        do {
            try exitAccount(delete: false)
            accountMessage = "登录已过期，请重新登录。"
        } catch { accountMessage = "登录已过期，请重试退出登录。" }
    }

    func refreshMember(for session: LoginSession) async throws {
        let info: SessionInfo = try await AccountAPI.post("session", Empty(), session)
        guard login == session, !busy else { return }
        let current = accounts.active.member
        if info.profile != current, !sessionVerified || info.profile.revision >= (current?.revision ?? -1) {
            var next = accounts
            next.active.member = info.profile
            guard commit(next) else { throw AccountError.storage }
        }
        sessionVerified = true
    }

    func syncAccount(checkSession: Bool = false) {
        guard let session = login, loaded, !busy else { return }
        guard !syncing else { needsSync = true; return }
        if !sessionVerified { accountMessage = nil }
        syncing = true
        Task {
            defer {
                syncing = false
                if needsSync { needsSync = false; syncAccount() }
            }
            guard login == session, !busy else { return }
            do {
                if checkSession || !sessionVerified || !accounts.hasCompletedProfile {
                    try await refreshMember(for: session)
                    guard login == session, !busy else { return }
                }
                let local = accounts.active
                guard accounts.hasCompletedProfile else { return }
                let batch = local.workouts.lazy.filter { !local.uploaded.contains($0.id) }.prefix(500)
                let target = local.dailyGoal
                let body = Backup(goal: target.total, goalSets: target.sets, repsPerSet: target.repsPerSet,
                                  workouts: Array(batch), changed: local.changed)
                let result: Backup = try await AccountAPI.post("sync", body, session)
                guard login == session, !busy else { return }
                guard result.workouts.allSatisfy(\.isValid),
                      let restored = DailyGoal.restore(total: result.goal, sets: result.goalSets,
                                                       repsPerSet: result.repsPerSet) else { throw AccountError.rejected }
                var next = accounts
                var profile = next.active
                if let member = result.profile, member.revision > (profile.member?.revision ?? -1) {
                    profile.member = member
                }
                profile.merge(result.workouts)
                profile.uploaded = Set(result.workouts.map(\.id))
                if profile.dailyGoal == target && profile.changed == local.changed {
                    // Older servers only echo a total. Don't erase a custom split with that same total.
                    if result.goalSets != nil || result.goal != target.total { profile.dailyGoal = restored }
                    profile.changed = false
                }
                next.active = profile
                guard commit(next) else { throw AccountError.storage }
                needsSync = needsSync || profile.workouts.contains { !profile.uploaded.contains($0.id) }
                syncStatus = "已备份 · \(profile.uploaded.count) 组"
            } catch {
                guard login == session, !busy else { return }
                if case AccountError.expired = error { expire() }
                else if case AccountError.profileRequired = error {
                    syncStatus = "请先保存昵称，再重新同步。"
                    try? await refreshMember(for: session)
                }
                else if !sessionVerified { accountMessage = "请检查网络连接后重试。" }
                else { syncStatus = "备份未完成，稍后重试" }
            }
        }
    }
}
