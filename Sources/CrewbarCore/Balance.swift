import Foundation

/// Companies that tell a key what is left on its account. One official address each, and nothing is sent but the key.
public enum Balance: String, CaseIterable, Identifiable {
    case deepseek, moonshot, siliconflow, openrouter
    public var id: String { rawValue }
    public var name: String { switch self { case .deepseek: "DeepSeek"; case .moonshot: say("Kimi (moonshot.cn)", "Kimi"); case .siliconflow: say("SiliconFlow (siliconflow.cn)", "硅基流动"); case .openrouter: "OpenRouter" } }
    public var address: URL { let u = switch self { case .deepseek: "https://api.deepseek.com/user/balance"; case .moonshot: "https://api.moonshot.cn/v1/users/me/balance"; case .siliconflow: "https://api.siliconflow.cn/v1/user/info"; case .openrouter: "https://openrouter.ai/api/v1/credits" }; return URL(string: u)! }
    /// Where its keys are made.
    public var keys: URL { let u = switch self { case .deepseek: "https://platform.deepseek.com/api_keys"; case .moonshot: "https://platform.kimi.com/console/api-keys"; case .siliconflow: "https://cloud.siliconflow.cn/account/ak"; case .openrouter: "https://openrouter.ai/settings/keys" }; return URL(string: u)! }

    public enum Answer: Equatable { case left(String), refused, silent }          // refused: the key is wrong, or may not ask. silent: nobody there, or nothing we can read
    public func request(_ key: String) -> URLRequest {
        var r = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization"); r.setValue("application/json", forHTTPHeaderField: "Accept"); return r
    }
    /// A key as it goes into a header: one word, nothing a header could break on.
    public static func clean(_ typed: String) -> String? {
        let k = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return (8...512).contains(k.count) && k.utf8.allSatisfy { $0 > 32 && $0 < 127 } ? k : nil
    }
    public func read(_ body: Data, status: Int) -> Answer {
        if status == 401 || status == 403 { return .refused }
        guard status == 200, body.count < 1 << 20, let d = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return .silent }
        let inner = d["data"] as? [String: Any] ?? [:]
        switch self {
        case .deepseek:          // one line for each currency the account has held
            let all = (d["balance_infos"] as? [[String: Any]] ?? []).compactMap { b in Self.number(b["total_balance"]).flatMap { n in (b["currency"] as? String).flatMap(Self.sign).map { (n, $0) } } }
            let full = all.filter { $0.0 != 0 }, show = full.isEmpty ? Array(all.prefix(1)) : full
            return show.isEmpty ? .silent : .left(show.map { Self.money($0.0, $0.1) }.joined(separator: " + "))
        case .moonshot: return Self.number(inner["available_balance"]).map { .left(Self.money($0, "¥")) } ?? .silent
        case .siliconflow: return Self.number(inner["totalBalance"]).map { .left(Self.money($0, "¥")) } ?? .silent
        case .openrouter:
            guard let got = Self.number(inner["total_credits"]), let used = Self.number(inner["total_usage"]) else { return .silent }
            return .left(Self.money(got - used, "$"))
        }
    }
    /// Some write numbers, some write them as text.
    private static func number(_ x: Any?) -> Decimal? {
        let d = (x as? String).flatMap { Double($0) } ?? (x as? NSNumber).flatMap { CFGetTypeID($0) == CFBooleanGetTypeID() ? nil : $0.doubleValue }; guard let d, d.isFinite, abs(d) < 1e12 else { return nil }
        return Decimal(d)
    }
    private static func sign(_ c: String) -> String? { ["CNY": "¥", "USD": "$"][c] }
    /// Rounded down: never more than there is.
    static func money(_ n: Decimal, _ sign: String) -> String {
        let f = NumberFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.numberStyle = .decimal; f.usesGroupingSeparator = true; f.groupingSeparator = ","; f.minimumFractionDigits = 2; f.maximumFractionDigits = 2; f.roundingMode = .floor
        var x = n, r = Decimal(); NSDecimalRound(&r, &x, 6, .plain)          // 110 kept as a fraction may come out a hair below
        return (r < 0 ? "-" : "") + sign + (f.string(from: abs(r) as NSDecimalNumber) ?? "0")
    }
}
