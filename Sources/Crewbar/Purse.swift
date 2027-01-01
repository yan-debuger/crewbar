import CrewbarCore
import Security
import SwiftUI

/// What is left on the accounts you gave a key for. Without a key it never goes online.
/// A key lives in the keychain of this Mac, goes to the company it came from and nowhere else.
final class Purse: ObservableObject {
    enum State: Equatable { case none, asking, left(String), refused, silent, locked }          // locked: the keychain wants a yes first, as it does after an update
    static let shared = Purse()
    @Published private(set) var states: [Balance: State] = [:]
    var changed: () -> Void = {}
    private var keys: [Balance: String] = [:], good: [Balance: (left: String, at: Date)] = [:], asked = Date.distantPast
    private let line = Purse.line()
    /// Remembers nothing from one question to the next: no cookies, no cache.
    static func line() -> URLSession {
        let c = URLSessionConfiguration.ephemeral; c.httpShouldSetCookies = false; c.httpCookieStorage = nil; c.urlCache = nil
        return URLSession(configuration: c, delegate: Straight(), delegateQueue: .main)
    }
    /// A key never follows a redirect to somewhere else.
    private final class Straight: NSObject, URLSessionTaskDelegate {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }

    func start() {
        if demo { states = [.deepseek: .left("¥32.50")]; return }
        for b in Balance.allCases where UserDefaults.standard.bool(forKey: "balance." + b.rawValue) { load(b, mayAsk: false) }
        look(age: 0)
    }
    /// On the main thread. Half an hour is often enough for money, ten minutes while somebody looks.
    func look(age: TimeInterval = 1800) {
        guard !demo, !keys.isEmpty, -asked.timeIntervalSinceNow >= age else { return }
        asked = Date(); for (b, k) in keys { ask(b, k) { _ in } }
    }
    private func ask(_ b: Balance, _ key: String, then: @escaping (Balance.Answer) -> Void) {
        line.dataTask(with: b.request(key)) { [weak self] data, reply, _ in
            let a = b.read(data ?? Data(), status: (reply as? HTTPURLResponse)?.statusCode ?? 0); then(a)
            guard let self, keys[b] == key else { return }          // taken out meanwhile
            switch a {
            case .left(let x): good[b] = (x, Date()); states[b] = .left(x)
            case .refused: good[b] = nil; states[b] = .refused
            case .silent: if let g = good[b], g.at.timeIntervalSinceNow > -86400 { states[b] = .left(g.left) } else { good[b] = nil; states[b] = .silent }          // a day old at most
            }
            changed()
        }.resume()
    }
    /// Kept only once it has worked.
    func add(_ b: Balance, _ typed: String, then: @escaping (State) -> Void) {
        guard let key = Balance.clean(typed) else { return then(.refused) }
        ask(b, key) { [weak self] a in
            guard let self else { return }
            guard case .left(let x) = a else { return then(a == .refused ? .refused : .silent) }
            guard Chain.save(key, b.rawValue) else { return then(.locked) }
            UserDefaults.standard.set(true, forKey: "balance." + b.rawValue); keys[b] = key; good[b] = (x, Date()); states[b] = .left(x); changed(); then(.left(x))
        }
    }
    func remove(_ b: Balance) {
        if demo { states[b] = nil; return }
        Chain.delete(b.rawValue); UserDefaults.standard.removeObject(forKey: "balance." + b.rawValue); keys[b] = nil; good[b] = nil; states[b] = nil; changed()
    }
    func load(_ b: Balance, mayAsk: Bool) {
        switch Chain.read(b.rawValue, mayAsk: mayAsk) {
        case .success(let k?): keys[b] = k; states[b] = .asking; if mayAsk { ask(b, k) { _ in } }
        case .success(nil): remove(b)
        case .failure: states[b] = .locked
        }
    }
    /// As small tiles, next to whatever else is left over.
    func fill(_ all: [Agent]) -> [Agent] {
        let mine = Balance.allCases.compactMap { b -> Credit? in if case .left(let x)? = states[b] { Credit(b.name, x) } else { nil } }
        guard !demo, !mine.isEmpty else { return all }
        var a = Agent(id: "crewbar.balances", name: say("API Balances", "API 余额")); a.credits = mine; return all + [a]
    }

    private enum Chain {
        struct Locked: Error {}
        static func item(_ n: String) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.yandebuger.crewbar.balance", kSecAttrAccount: n] }
        /// A new build is a new program to the keychain, which then asks whether it may read. Not out of the blue: only after a click.
        static func read(_ n: String, mayAsk: Bool) -> Result<String?, Locked> {
            SecKeychainSetUserInteractionAllowed(mayAsk); defer { SecKeychainSetUserInteractionAllowed(true) }
            var out: AnyObject?; let s = SecItemCopyMatching(item(n).merging([kSecReturnData: true]) { a, _ in a } as CFDictionary, &out)
            if s == errSecItemNotFound { return .success(nil) }
            guard s == errSecSuccess, let d = out as? Data, let k = String(data: d, encoding: .utf8).flatMap(Balance.clean) else { return .failure(Locked()) }
            return .success(k)
        }
        static func save(_ key: String, _ n: String) -> Bool {
            delete(n)
            return SecItemAdd(item(n).merging([kSecValueData: Data(key.utf8), kSecAttrLabel: "Crewbar: " + n, kSecAttrSynchronizable: false]) { a, _ in a } as CFDictionary, nil) == errSecSuccess
        }
        /// SecItemDelete refuses what an older build of ours has saved. The older call does not.
        static func delete(_ n: String) {
            SecKeychainSetUserInteractionAllowed(false); defer { SecKeychainSetUserInteractionAllowed(true) }
            var out: AnyObject?; if SecItemCopyMatching(item(n).merging([kSecReturnRef: true]) { a, _ in a } as CFDictionary, &out) == errSecSuccess, let out, CFGetTypeID(out) == SecKeychainItemGetTypeID() { SecKeychainItemDelete(out as! SecKeychainItem) }
        }
    }
}

/// Its part of the page in the settings.
struct BalancesView: View {
    @ObservedObject private var purse = Purse.shared
    @State private var open: Balance?
    @State private var typed = ""
    @State private var busy = false
    @State private var wrong: String?
    var body: some View {
        let none = Balance.allCases.filter { (purse.states[$0] ?? Purse.State.none) == Purse.State.none }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Heading(say("API Balances", "API 余额")); Spacer()
                if open == nil, !none.isEmpty {          // one button for all that could be added, not a row for each
                    Menu(say("Add Key…", "添加密钥…")) { ForEach(none) { b in Button(b.name) { open = b; typed = ""; wrong = nil } } }.menuStyle(.button).buttonStyle(Pill()).menuIndicator(.hidden).fixedSize()
                }
            }
            .padding(.bottom, 4)
            Block { ForEach(Balance.allCases.filter { b in !none.contains(b) }) { row($0) }; if let open { entry(open) } }
            Foot(none.count == Balance.allCases.count && open == nil ? say("For \(none.map(\.name).joined(separator: ", ")). The key stays in this Mac’s keychain and only goes to its own company.", "\(none.map(\.name).joined(separator: "、"))填了密钥就能看到余额。密钥只存在这台 Mac 的钥匙串里，只发给它自己那一家。") : say("The key stays in this Mac’s keychain and only goes to the company it came from.", "密钥只存在这台 Mac 的钥匙串里，只发给它自己那一家。")).padding(.top, 6)
        }
    }
    private func row(_ b: Balance) -> some View {
        let st = purse.states[b] ?? Purse.State.none
        let sub: String? = switch st {
        case .locked: say("After an update, macOS asks once whether Crewbar may read the key.", "更新以后，macOS 要你再同意一次，Crewbar 才能读到密钥。")
        case .refused: say("This key no longer works.", "这把密钥不能用了。")
        case .silent: say("No answer right now. Crewbar will try again.", "暂时没查到，过会儿再试。")
        default: nil
        }
        return Row(b.name, sub, warm: st == .refused) {
            HStack(spacing: 8) {
                switch st {
                case .locked: Button(say("Allow…", "允许读取…")) { purse.load(b, mayAsk: true) }.buttonStyle(Pill())
                case .left(let x): Text(x).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                case .asking: ProgressView().controlSize(.small)
                default: EmptyView()
                }
                Minus(say("Remove the key for \(b.name)", "移除 \(b.name) 的密钥")) { purse.remove(b) }
            }
        }
    }
    private func entry(_ b: Balance) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(b.name).font(.system(size: 14))
            SecureField(say("API key", "API 密钥"), text: $typed, prompt: Text(say("Paste the key here", "把密钥粘贴到这里"))).labelsHidden().textFieldStyle(.roundedBorder).disabled(busy).onSubmit { go(b) }
            if let wrong { Text(wrong).font(.callout).foregroundStyle(.red) }
            HStack {
                Button(say("Get a Key…", "去拿密钥…")) { NSWorkspace.shared.open(b.keys) }.buttonStyle(.link)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button(say("Cancel", "取消")) { open = nil; typed = "" }.keyboardShortcut(.cancelAction).buttonStyle(Pill()).disabled(busy)
                Button(say("Add", "添加")) { go(b) }.keyboardShortcut(.defaultAction).buttonStyle(Pill(strong: true)).disabled(busy || typed.isEmpty || demo)
            }
        }
        .padding(.vertical, 12).modifier(Ruled())
    }
    private func go(_ b: Balance) {
        guard !busy, !demo else { return }; busy = true; wrong = nil
        purse.add(b, typed) { s in
            busy = false
            switch s {
            case .left: open = nil; typed = ""
            case .refused: wrong = say("\(b.name) doesn’t accept this key for its balance.", "\(b.name) 不认这把密钥，或者它没有查余额的权限。")
            case .locked: wrong = say("The keychain didn’t take it.", "没能存进钥匙串。")
            default: wrong = say("No answer. Check your connection and try again.", "没查到，看看网络再试一次。")
            }
        }
    }
}
