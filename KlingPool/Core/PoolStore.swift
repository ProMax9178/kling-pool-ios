import Foundation

// MARK: - 钥匙串

enum Keychain {
    static let service = "com.lxp.klingpool"

    static func save(_ data: Data, key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load(key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    static func delete(key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - 号池

@MainActor
final class PoolStore: ObservableObject {
    @Published var accounts: [KlingAccount] = []
    @Published var tasks: [GenTask] = []
    @Published var refreshing = false
    @Published var busy = false
    @Published var toast: String?
    @Published var progress: String?

    private let api = KlingAPI.shared
    private let accountsKey = "kling.accounts"
    private let tasksKey = "kling.tasks"

    init() {
        load()
    }

    // MARK: 存取

    private func load() {
        if let d = Keychain.load(key: accountsKey),
           let list = try? JSONDecoder().decode([KlingAccount].self, from: d) {
            accounts = list
        }
        if let d = UserDefaults.standard.data(forKey: tasksKey),
           let list = try? JSONDecoder().decode([GenTask].self, from: d) {
            tasks = list
        }
    }

    private func persistAccounts() {
        if let d = try? JSONEncoder().encode(accounts) {
            Keychain.save(d, key: accountsKey)
        }
    }

    private func persistTasks() {
        if let d = try? JSONEncoder().encode(tasks) {
            UserDefaults.standard.set(d, forKey: tasksKey)
        }
    }

    // MARK: 账号增删

    @discardableResult
    func addAccount(email: String,
                    password: String = "",
                    cookieString: String = "",
                    region: String = "auto",
                    note: String = "") async -> Bool {
        var cookies: [String: String] = [:]
        for part in cookieString.split(separator: ";") {
            let s = part.trimmingCharacters(in: .whitespaces)
            if let eq = s.firstIndex(of: "=") {
                let k = String(s[s.startIndex..<eq])
                let v = String(s[s.index(after: eq)...])
                if !k.isEmpty { cookies[k] = v }
            }
        }

        var acc = KlingAccount(email: email, password: password, cookies: cookies,
                               region: region, note: note)
        let ok = await ensureLogin(&acc)
        if let idx = accounts.firstIndex(where: { $0.email == email }) {
            accounts[idx] = acc
        } else {
            accounts.append(acc)
        }
        persistAccounts()
        return ok
    }

    func deleteAccount(_ acc: KlingAccount) {
        accounts.removeAll { $0.id == acc.id }
        persistAccounts()
    }

    // MARK: 登录与额度

    /// cookie 能用就不重登，否则用密码重登
    func ensureLogin(_ acc: inout KlingAccount) async -> Bool {
        // 1. 先试现有 cookie
        if !acc.cookies.isEmpty {
            if let p = try? await api.fetchPoints(acc) {
                acc.points = p
                acc.lastError = ""
                return true
            }
        }
        // 2. 用密码登录
        guard !acc.password.isEmpty else {
            acc.lastError = "cookie 失效且未保存密码"
            return false
        }
        do {
            let r = try await api.login(email: acc.email, password: acc.password)
            guard r.ok else {
                acc.lastError = r.message
                acc.points = nil
                return false
            }
            acc.cookies = r.cookies
            acc.lastLogin = Date().timeIntervalSince1970
            if acc.region == "auto" {
                acc.region = r.cookies.keys.contains { $0.contains("kuaishou") } ? "cn" : "cn"
            }
            acc.points = try? await api.fetchPoints(acc)
            acc.lastError = ""
            return true
        } catch {
            acc.lastError = error.localizedDescription
            acc.points = nil
            return false
        }
    }

    func refreshAll() async {
        refreshing = true
        defer { refreshing = false }
        for i in accounts.indices {
            var acc = accounts[i]
            let ok = await ensureLogin(&acc)
            accounts[i] = acc
        }
        persistAccounts()
    }

    func claimDailyAll() async {
        busy = true
        defer { busy = false }
        var success = 0
        for i in accounts.indices {
            var acc = accounts[i]
            guard await ensureLogin(&acc) else {
                accounts[i] = acc
                continue
            }
            if (try? await api.claimDaily(acc)) == true { success += 1 }
            acc.points = (try? await api.fetchPoints(acc)) ?? acc.points
            accounts[i] = acc
        }
        persistAccounts()
        show("已为 \(success) 个账号领取")
    }

    // MARK: 挑号

    private func pickAccount() -> KlingAccount? {
        let now = Date().timeIntervalSince1970
        let usable = accounts.filter {
            guard let p = $0.points else { return false }
            return p > 0 && $0.cooldownUntil <= now
        }
        return usable.max { ($0.points ?? 0) < ($1.points ?? 0) }
    }

    var totalPoints: Double { accounts.compactMap(\.points).reduce(0, +) }
    var usableCount: Int {
        let now = Date().timeIntervalSince1970
        return accounts.filter { ($0.points ?? 0) > 0 && $0.cooldownUntil <= now }.count
    }

    // MARK: 生成

    func generate(prompt: String,
                  kind: TaskKind,
                  imageURL: String = "",
                  hq: Bool = false,
                  model: String = "1.6",
                  duration: Int = 5,
                  negative: String = "") async {
        guard !prompt.trimmingCharacters(in: .whitespaces).isEmpty else {
            show("提示词不能为空")
            return
        }

        busy = true
        progress = "刷新额度…"
        defer { busy = false; progress = nil }

        await refreshAll()

        let now = Date().timeIntervalSince1970
        var candidates = accounts.filter {
            ($0.points ?? 0) > 0 && $0.cooldownUntil <= now
        }
        candidates.sort { ($0.points ?? 0) > ($1.points ?? 0) }

        guard !candidates.isEmpty else {
            show("没有可用账号")
            return
        }

        for (i, cand) in candidates.enumerated() {
            progress = "尝试 \(i + 1)/\(candidates.count) · \(cand.email)"
            let payload = kind == .video
                ? buildVideoPayload(prompt: prompt, imageURL: imageURL, hq: hq,
                                    model: model, duration: duration, negative: negative)
                : buildImagePayload(prompt: prompt, negative: negative)

            do {
                let taskId = try await api.submit(cand, payload: payload)
                var task = GenTask(accountEmail: cand.email, prompt: prompt, kind: kind)
                task.remoteTaskId = taskId
                task.state = .running
                tasks.insert(task, at: 0)
                persistTasks()

                progress = "\(cand.email) 生成中…"
                let data = try await api.poll(cand, taskId: taskId) { st in
                    Task { @MainActor in self.progress = "状态 \(st)" }
                }

                // 取产物
                var urls: [String] = []
                if let works = data.dig("works") as? [[String: Any]] {
                    for w in works {
                        var res = (w["resource"] as? [String: Any])?["resource"] as? String
                        if let workId = w["workId"] as? String,
                           let better = try? await api.downloadURL(cand, workId: workId) {
                            res = better
                        }
                        if let r = res, !r.isEmpty { urls.append(r) }
                    }
                }

                if let idx = tasks.firstIndex(where: { $0.id == task.id }) {
                    tasks[idx].resultURLs = urls
                    tasks[idx].state = urls.isEmpty ? .failed : .done
                    if urls.isEmpty { tasks[idx].error = "没有产物" }
                }
                persistTasks()

                // 刷新余额
                if let idx = accounts.firstIndex(where: { $0.id == cand.id }) {
                    accounts[idx].points = (try? await api.fetchPoints(cand)) ?? accounts[idx].points
                    persistAccounts()
                }

                if !urls.isEmpty {
                    show("完成，用了 \(cand.email)")
                    return
                }

            } catch {
                if let idx = accounts.firstIndex(where: { $0.id == cand.id }) {
                    accounts[idx].lastError = error.localizedDescription
                    accounts[idx].cooldownUntil = Date().timeIntervalSince1970 + 30 * 60
                    persistAccounts()
                }
                show("\(cand.email) 失败，换下一个")
            }
        }

        show("所有账号都失败了")
    }

    // MARK: 请求体

    private func cameraJSON() -> String {
        "{\"type\":\"empty\",\"horizontal\":0,\"vertical\":0,\"zoom\":0,\"tilt\":0,\"pan\":0,\"roll\":0}"
    }

    private func buildVideoPayload(prompt: String, imageURL: String, hq: Bool,
                                   model: String, duration: Int, negative: String) -> [String: Any] {
        let type: String
        if imageURL.isEmpty {
            type = hq ? "m2v_txt2video_hq" : "m2v_txt2video"
        } else {
            type = hq ? "m2v_img2video_hq" : "m2v_img2video"
        }
        var payload: [String: Any] = [
            "arguments": [
                ["name": "prompt", "value": prompt],
                ["name": "negative_prompt", "value": negative],
                ["name": "cfg", "value": "0.5"],
                ["name": "duration", "value": String(duration)],
                ["name": "kling_version", "value": model],
                ["name": "tail_image_enabled", "value": "false"],
                ["name": "camera_json", "value": cameraJSON()],
                ["name": "biz", "value": "klingai"]
            ],
            "type": type
        ]
        if !imageURL.isEmpty {
            payload["inputs"] = [["inputType": "URL", "url": imageURL, "name": "input"]]
        }
        return payload
    }

    private func buildImagePayload(prompt: String, negative: String) -> [String: Any] {
        [
            "arguments": [
                ["name": "prompt", "value": prompt],
                ["name": "negative_prompt", "value": negative],
                ["name": "model_name", "value": "kling-v2"],
                ["name": "n", "value": "1"],
                ["name": "aspect_ratio", "value": "9:16"]
            ],
            "type": "m2i_text2image"
        ]
    }

    // MARK: 提示

    func show(_ msg: String) {
        toast = msg
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if toast == msg { toast = nil }
        }
    }
}