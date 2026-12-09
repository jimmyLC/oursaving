import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable { case loading, failed, signedOut, noHousehold, ready }

    private(set) var phase: Phase = .loading
    private(set) var user: User?
    private(set) var state: HouseholdState?
    private(set) var snapshots: [Snapshot] = []
    var errorMessage: String?
    var noticeMessage: String?
    var busy = false

    /// 還沒登入時點了邀請連結：先記著，登入後自動加入
    private var pendingInvite: String?
    private var api = APIClient(baseURL: APIClient.defaultBaseURL, token: Keychain.read("session"))

    // MARK: 啟動與登入

    func start() async {
        guard api.token != nil else { phase = .signedOut; return }
        await refresh()
    }

    func refresh() async {
        do {
            let me: MeResponse = try await api.send("GET", "/v1/me")
            user = me.user
            apply(me.state)
            if me.state != nil { await loadSnapshots() }
            await acceptPendingInvite()
        } catch {
            handle(error)
        }
    }

    func signIn(identityToken: String, name: String) async {
        busy = true
        defer { busy = false }
        do {
            let r: SignInResponse = try await api.send("POST", "/v1/auth/apple", body: ["identityToken": identityToken, "name": name])
            Keychain.write("session", r.token)
            api.token = r.token
            user = r.user
            await refresh()
        } catch {
            handle(error)
        }
    }

    /// 寄 Email 驗證碼。Debug 版連本機後端時，伺服器會把驗證碼放在回應裡（devCode），方便測試。
    private(set) var lastDevCode: String?

    func requestEmailCode(_ email: String) async -> Bool {
        struct R: Decodable { let ok: Bool; let devCode: String? }
        busy = true
        defer { busy = false }
        do {
            let r: R = try await api.send("POST", "/v1/auth/email/request", body: ["email": email.trimmingCharacters(in: .whitespaces)])
            lastDevCode = r.devCode
            return true
        } catch {
            handle(error)
            return false
        }
    }

    func verifyEmailCode(email: String, code: String, name: String) async {
        busy = true
        defer { busy = false }
        do {
            let r: SignInResponse = try await api.send("POST", "/v1/auth/email/verify", body: [
                "email": email.trimmingCharacters(in: .whitespaces), "code": code, "name": name.trimmingCharacters(in: .whitespaces),
            ])
            Keychain.write("session", r.token)
            api.token = r.token
            user = r.user
            await refresh()
        } catch {
            handle(error)
        }
    }

    func signOut() async {
        _ = try? await api.send("POST", "/v1/auth/signout", as: [String: Bool].self)
        clearSession()
    }

    private func clearSession() {
        Keychain.write("session", nil)
        api.token = nil
        user = nil
        state = nil
        snapshots = []
        phase = .signedOut
    }

    // MARK: 家庭

    func createHousehold(deadline: Date, goal: Int) async {
        await run {
            let s: HouseholdState = try await self.api.send("POST", "/v1/household", body: ["deadline": Planner.iso(deadline), "goalAmount": goal])
            self.apply(s)
        }
    }

    func updateSettings(_ changes: [String: Any]) async -> Bool {
        await run {
            let s: HouseholdState = try await self.api.send("PATCH", "/v1/household", body: changes)
            self.apply(s)
        }
    }

    func updateName(_ name: String) async {
        await run {
            let r: UserResponse = try await self.api.send("PATCH", "/v1/me", body: ["name": name])
            self.user = r.user
            await self.refresh()
        }
    }

    func createInvite() async -> URL? {
        do {
            let r: InviteResponse = try await api.send("POST", "/v1/household/invites")
            return URL(string: r.url)
        } catch {
            handle(error)
            return nil
        }
    }

    /// https://<你的網域>/invite/<token> 或 oursaving://invite/<token>
    func handle(url: URL) {
        let parts = url.pathComponents.filter { $0 != "/" }
        let token: String?
        if url.scheme == "oursaving", url.host == "invite" { token = parts.first }
        else if parts.count == 2, parts[0] == "invite" { token = parts[1] }
        else { token = nil }
        guard let token, !token.isEmpty else { return }
        pendingInvite = token
        if phase != .signedOut && phase != .loading { Task { await acceptPendingInvite() } }
    }

    /// 貼上的邀請連結或邀請碼
    func joinWithInvite(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = t.range(of: "/invite/") {
            let token = String(t[range.upperBound...].prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
            if let url = URL(string: "oursaving://invite/\(token)") { handle(url: url) }
        } else if !t.isEmpty, t.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
                  let url = URL(string: "oursaving://invite/\(t)") {
            handle(url: url)
        } else {
            errorMessage = "看不懂這個邀請連結，請重新複製對方傳來的整段連結"
        }
    }

    private func acceptPendingInvite() async {
        guard let token = pendingInvite, api.token != nil else { return }
        pendingInvite = nil
        let ok = await run {
            let s: HouseholdState = try await self.api.send("POST", "/v1/invites/accept", body: ["token": token])
            self.apply(s)
            await self.loadSnapshots()
        }
        if ok { noticeMessage = "已加入家庭，現在你們看到的是同一份資料" }
    }

    // MARK: 帳戶

    /// fields 用後端欄位名：name, kind, currency, ownerId（NSNull = 共同）, balance, rate, startDate, maturityDate
    func createAccount(_ fields: [String: Any]) async -> Bool {
        await mutate("POST", "/v1/accounts", fields)
    }

    func updateAccount(_ id: String, _ fields: [String: Any]) async -> Bool {
        await mutate("PATCH", "/v1/accounts/\(id)", fields)
    }

    func deleteAccount(_ id: String) async {
        _ = await mutate("DELETE", "/v1/accounts/\(id)", nil)
    }

    func setHolding(accountId: String, symbol: String, shares: Double, avgCost: Double, manualPrice: Double? = nil) async -> Bool {
        var body: [String: Any] = ["shares": shares, "avgCost": avgCost]
        body["manualPrice"] = manualPrice ?? NSNull()
        return await mutate("PUT", "/v1/accounts/\(accountId)/holdings/\(symbol)", body)
    }

    func deleteHolding(accountId: String, symbol: String) async {
        _ = await mutate("DELETE", "/v1/accounts/\(accountId)/holdings/\(symbol)", nil)
    }

    func search(_ q: String, market: String = "TW") async -> [Security] {
        let query = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let r: SecuritiesResponse? = try? await api.send("GET", "/v1/securities?q=\(query)&market=\(market)")
        return r?.results ?? []
    }

    // MARK: 支出計畫

    func savePlan(id: String?, name: String, amount: Int, frequency: ExpensePlan.Frequency, month: Int?, date: String?) async -> Bool {
        var body: [String: Any] = ["name": name, "amount": amount, "frequency": frequency.rawValue]
        if let month { body["month"] = month }
        if let date { body["date"] = date }
        if let id { return await mutate("PUT", "/v1/plans/\(id)", body) }
        return await mutate("POST", "/v1/plans", body)
    }

    func deletePlan(_ id: String) async {
        _ = await mutate("DELETE", "/v1/plans/\(id)", nil)
    }

    // MARK: 小目標

    func addMilestones(_ items: [(date: String, amount: Int, label: String)]) async -> Bool {
        await mutate("POST", "/v1/milestones", ["items": items.map { ["date": $0.date, "amount": $0.amount, "label": $0.label] }])
    }

    func updateMilestone(id: String, date: String, amount: Int, label: String) async -> Bool {
        await mutate("PUT", "/v1/milestones/\(id)", ["date": date, "amount": amount, "label": label])
    }

    func deleteMilestone(_ id: String) async {
        _ = await mutate("DELETE", "/v1/milestones/\(id)", nil)
    }

    // MARK: 內部

    private func mutate(_ method: String, _ path: String, _ body: [String: Any]?) async -> Bool {
        await run {
            let s: HouseholdState = try await self.api.send(method, path, body: body)
            self.apply(s)
            await self.loadSnapshots()
        }
    }

    private func loadSnapshots() async {
        if let r: SnapshotsResponse = try? await api.send("GET", "/v1/snapshots") { snapshots = r.snapshots }
    }

    private func apply(_ s: HouseholdState?) {
        state = s
        phase = s == nil ? .noHousehold : .ready
    }

    @discardableResult
    private func run(_ work: @escaping () async throws -> Void) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            try await work()
            return true
        } catch {
            handle(error)
            return false
        }
    }

    private func handle(_ error: Error) {
        if let e = error as? APIError, e.isUnauthorized {
            clearSession()
            return
        }
        if phase == .loading { phase = api.token == nil ? .signedOut : .failed }
        errorMessage = error.localizedDescription
    }
}
