import Foundation

/// 可灵网页版接口封装
final class KlingAPI {
    static let shared = KlingAPI()

    private let session: URLSession
    private let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    private let loginURL = "https://id.klingai.com/pass/ksi18n/web/login/emailPassword"

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.timeoutIntervalForRequest = 40
        cfg.timeoutIntervalForResource = 120
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg)
    }

    // MARK: 底层请求

    private struct RawResponse {
        var status: Int
        var body: Data
        var setCookies: [String: String]
    }

    private func raw(_ url: String,
                     method: String = "GET",
                     form: [String: String]? = nil,
                     json: [String: Any]? = nil,
                     cookieHeader: String? = nil) async throws -> RawResponse {
        guard let u = URL(string: url) else { throw KlingError.network("地址无效") }

        var req = URLRequest(url: u)
        req.httpMethod = method
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.setValue("https://klingai.kuaishou.com/", forHTTPHeaderField: "Origin")
        req.setValue("https://klingai.kuaishou.com/", forHTTPHeaderField: "Referer")

        if let ck = cookieHeader, !ck.isEmpty {
            req.setValue(ck, forHTTPHeaderField: "Cookie")
        }

        if let form {
            var comps = URLComponents()
            comps.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
            req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        } else if let json {
            req.httpBody = try? JSONSerialization.data(withJSONObject: json)
            req.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        }

        do {
            let (data, resp) = try await session.data(for: req)
            let http = resp as? HTTPURLResponse
            var cookies: [String: String] = [:]
            if let all = http?.allHeaderFields as? [String: Any] {
                for (k, v) in all where k.lowercased() == "set-cookie" {
                    parseSetCookie(String(describing: v), into: &cookies)
                }
            }
            return RawResponse(status: http?.statusCode ?? 0, body: data, setCookies: cookies)
        } catch {
            throw KlingError.network(error.localizedDescription)
        }
    }

    private func parseSetCookie(_ header: String, into dict: inout [String: String]) {
        // 多个 Set-Cookie 可能被合并成一行；只在 ", name=" 处切分，
        // 避免把 Expires=Wed, 21 Oct... 里的逗号当成分隔符
        let pattern = #",\s*(?=[A-Za-z0-9_\-]+=)"#
        let parts: [String]
        if let re = try? NSRegularExpression(pattern: pattern) {
            let ns = header as NSString
            var result: [String] = []
            var last = 0
            re.enumerateMatches(in: header, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
                guard let m = m else { return }
                result.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
                last = m.range.location + m.range.length
            }
            result.append(ns.substring(from: last))
            parts = result
        } else {
            parts = header.components(separatedBy: ", ")
        }

        for part in parts {
            let first = part.split(separator: ";").first.map(String.init) ?? part
            guard let eq = first.firstIndex(of: "=") else { continue }
            let name = String(first[first.startIndex..<eq]).trimmingCharacters(in: .whitespaces)
            let value = String(first[first.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            // 过滤掉 expires/max-age 之类的属性（它们不会有 "属性名" 之外的含义）
            let lower = name.lowercased()
            if lower == "expires" || lower == "path" || lower == "domain"
                || lower == "max-age" || lower == "samesite" || lower == "secure" { continue }
            dict[name] = value
        }
    }

    private func decode(_ data: Data) -> KlingEnvelope? {
        try? JSONDecoder().decode(KlingEnvelope.self, from: data)
    }

    // MARK: 登录

    struct LoginResult {
        var cookies: [String: String]
        var ok: Bool
        var message: String
    }

    func login(email: String, password: String) async throws -> LoginResult {
        let r = try await raw(loginURL, method: "POST", form: [
            "sid": "ksi18n.ai.portal",
            "email": email,
            "password": password,
            "language": "cn",
            "isWebSig4": "false"
        ])

        var cookies = r.setCookies
        let env = decode(r.body)

        // 有的版本只把 token 放在 body 里
        if let raw = try? JSONSerialization.jsonObject(with: r.body) as? [String: Any] {
            for key in ["ksi18n.ai.portal_st", "st", "token"] {
                if let v = raw[key] as? String, !v.isEmpty {
                    cookies["ksi18n.ai.portal_st"] = v
                }
            }
            if let err = raw["error_msg"] as? String, !err.isEmpty {
                return LoginResult(cookies: [:], ok: false, message: err)
            }
            if let res = raw["result"] as? Int, res != 0, res != 1 {
                return LoginResult(cookies: [:], ok: false, message: "登录失败 code \(res)")
            }
        }

        let hasToken = cookies.keys.contains { $0.contains("portal_st") || $0.contains("kuaishou") }
        if !hasToken && env?.error_msg == nil {
            return LoginResult(cookies: cookies, ok: false, message: "未拿到登录令牌")
        }
        return LoginResult(cookies: cookies, ok: true, message: "ok")
    }

    // MARK: 额度

    func fetchPoints(_ a: KlingAccount) async throws -> Double {
        let r = try await raw(a.baseURL + "api/account/point", cookieHeader: a.cookieHeader)
        guard let env = decode(r.body) else {
            throw KlingError.network("额度接口返回无法解析")
        }
        if let total = env.data?.dig("total") as? Double { return total / 100.0 }
        if let total = env.data?.dig("total") as? Int { return Double(total) / 100.0 }
        if !env.isOK || env.error != nil {
            throw KlingError.loginRequired
        }
        throw KlingError.network(env.readableError)
    }

    // MARK: 每日免费点数

    @discardableResult
    func claimDaily(_ a: KlingAccount) async throws -> Bool {
        let r = try await raw(a.baseURL + "api/pay/reward?activity=login_bonus_daily",
                              cookieHeader: a.cookieHeader)
        guard let env = decode(r.body) else { return false }
        return env.isOK
    }

    // MARK: 提交

    func submit(_ a: KlingAccount, payload: [String: Any]) async throws -> String {
        let r = try await raw(a.baseURL + "api/task/submit", method: "POST",
                              json: payload, cookieHeader: a.cookieHeader)
        guard let env = decode(r.body) else {
            throw KlingError.network("提交接口返回无法解析")
        }
        if let id = env.data?.dig("task", "id") {
            if let s = id as? String, !s.isEmpty { return s }
            if let i = id as? Int { return String(i) }
        }
        throw KlingError.message(env.readableError)
    }

    // MARK: 轮询

    func poll(_ a: KlingAccount, taskId: String,
              timeout: TimeInterval = 900, onTick: ((Int) -> Void)? = nil) async throws -> AnyDecodable {
        let start = Date()
        var lastStatus = -1

        while Date().timeIntervalSince(start) < timeout {
            let r = try await raw(a.baseURL + "api/task/status?taskId=\(taskId)", cookieHeader: a.cookieHeader)
            if let env = decode(r.body), let data = env.data {
                let st = (data.dig("status") as? Int) ?? -1
                if st != lastStatus {
                    lastStatus = st
                    onTick?(st)
                }
                if st >= 90 { return data }
                if st == 9 || st == 50 {
                    throw KlingError.message("生成失败（状态 \(st)）")
                }
            }
            try await Task.sleep(nanoseconds: 5_000_000_000)
        }
        throw KlingError.message("超时未完成")
    }

    // MARK: 取下载地址

    func downloadURL(_ a: KlingAccount, workId: String) async throws -> String? {
        let r = try await raw(a.baseURL + "api/works/batch_download_v2?workIds=\(workId)",
                              cookieHeader: a.cookieHeader)
        guard let env = decode(r.body), let data = env.data else { return nil }
        if let s = data.dig("status") as? String, s == "success" {
            return data.dig("cdnUrl") as? String
        }
        return nil
    }

    // MARK: 下载文件

    func download(_ url: String) async throws -> Data {
        guard let u = URL(string: url) else { throw KlingError.network("链接无效") }
        var req = URLRequest(url: u)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 180
        let (data, _) = try await session.data(for: req)
        return data
    }
}