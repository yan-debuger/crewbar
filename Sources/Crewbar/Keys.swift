import Carbon.HIToolbox
import CrewbarCore
import SwiftUI

/// The keys that answer a card. They exist only while one hangs there, so whoever is busy in another app can answer without leaving it.
/// Two are yours to pick, 1 and 0 to begin with, and keep out of the way while you type. Control-Command-Return and Control-Command-Delete always work. macOS asks for no permission for these.
final class Keys: ObservableObject {
    static let shared = Keys(), allow = ["control", "command", "return"], refuse = ["control", "command", "delete.left"]
    @Published private(set) var down: Spot?                                 // the button whose key is down
    @Published private(set) var hints = false                               // Control and Command are held: show what goes with them
    @Published private(set) var awake = false                               // nobody is typing, so your own two count
    @Published var yes = read("key.yes", .yes) { didSet { keep(yes, "key.yes") } }
    @Published var no = read("key.no", .no) { didSet { keep(no, "key.no") } }
    private var watch: Timer?, refs: [EventHotKeyRef] = [], own: [Spot: [EventHotKeyRef]] = [:], heard = false
    private var since = Date(), answered = Date.distantPast, able = true
    var picking = false { didSet { if watch != nil { look() } } }          // a new key is being picked: what is pressed now is meant for that, not for the card

    private static func read(_ name: String, _ usual: Shortcut) -> Shortcut? { demo ? usual : Shortcut.read(UserDefaults.standard.string(forKey: name), or: usual) }
    private func keep(_ s: Shortcut?, _ name: String) { if !demo { UserDefaults.standard.set(s?.line ?? "", forKey: name) }; if watch != nil { own.values.joined().forEach { UnregisterEventHotKey($0) }; own = [:]; look() } }

    /// A card hangs. With nothing on it to allow, only the no is yours.
    func take(yes able: Bool) {
        drop(); since = Date(); self.able = able
        if !heard {
            heard = true; var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, e, _ in
                var id = EventHotKeyID(); GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard id.signature == 0x43524557 else { return OSStatus(eventNotHandledErr) }
                Keys.shared.hold(id.id % 2 == 1 ? .yes : .no); return noErr
            }, 1, &kind, nil, nil)
        }
        refs = [ask(kVK_Return, controlKey | cmdKey, 1), ask(kVK_Delete, controlKey | cmdKey, 2)].compactMap { $0 }
        look(); watch = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.look() }
    }
    func drop() { (refs + own.values.joined()).forEach { UnregisterEventHotKey($0) }; refs = []; own = [:]; watch?.invalidate(); watch = nil }
    private func ask(_ key: Int, _ mods: Int, _ id: UInt32) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?; RegisterEventHotKey(UInt32(key), UInt32(mods), EventHotKeyID(signature: 0x43524557, id: id), GetApplicationEventTarget(), 0, &ref); return ref
    }
    /// Takes your two keys while the keyboard is still, and leaves them to whoever is typing. How long ago a key went down is all it can tell, not which.
    private func look() {
        let on = demo && CommandLine.arguments.contains("--keys") || CGEventSource.flagsState(.combinedSessionState).isSuperset(of: [.maskControl, .maskCommand]); if hints != on { hints = on }
        if down != nil { answered = Date(); return }          // a key that is being held repeats, and that is no typing
        let last = Date() - CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown), age = Date().timeIntervalSince(since)
        for (spot, key, id) in [(Spot.yes, able ? yes : nil, UInt32(3)), (.no, no, 4)] {
            let counts = !picking && key?.counts(age: age, lastKey: last, lastAnswer: answered) == true
            if counts, own[spot] == nil, let key { own[spot] = key.codes.compactMap { ask($0, key.mods.carbon, id) } }
            else if !counts, let r = own.removeValue(forKey: spot) { r.forEach { UnregisterEventHotKey($0) } }
        }
        let ready = !own.isEmpty; if awake != ready { awake = ready }
    }

    /// In the panel, which has the keyboard to itself, they count at once.
    func spot(for e: NSEvent) -> Spot? { yes?.hears(Int(e.keyCode), .init(e.modifierFlags)) == true ? .yes : no?.hears(Int(e.keyCode), .init(e.modifierFlags)) == true ? .no : nil }
    /// Down until the key itself comes up, so one long press never runs on into the next card. macOS keeps the key's way up to itself while Command is down, so ask how the keys are.
    func hold(_ spot: Spot) {
        guard down == nil else { return }; down = spot; answered = Date()
        let codes = [kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space, kVK_Delete] + [yes, no].compactMap { $0?.codes }.joined()
        Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [self] t in
            answered = Date(); if !codes.contains(where: { CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0)) }) { down = nil; t.invalidate() }
        }
    }
}

extension Shortcut.Mods {
    init(_ f: NSEvent.ModifierFlags) { self = []; if f.contains(.control) { insert(.control) }; if f.contains(.option) { insert(.option) }; if f.contains(.shift) { insert(.shift) }; if f.contains(.command) { insert(.command) } }
    var carbon: Int { (contains(.control) ? controlKey : 0) | (contains(.option) ? optionKey : 0) | (contains(.shift) ? shiftKey : 0) | (contains(.command) ? cmdKey : 0) }
}

/// Where the two are picked, in the settings. Click one, press the key you want.
struct ShortcutsView: View {
    @ObservedObject private var keys = Keys.shared
    @State var picking: Spot?
    @State private var trouble: String?
    @State private var ear: Any?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Block(title: say("Shortcuts", "快捷键")) {
                row(.yes, say("Allow", "允许"), say("Press once", "按一下"), keys.yes)
                row(.no, say("Deny", "拒绝"), say("Hold for a moment", "按住一小会儿"), keys.no)
            }
            HStack(alignment: .top, spacing: 12) {
                Text(trouble ?? (picking != nil ? say("Press a key. ⌫ for none, Esc to leave it as it is.", "按下想用的键。⌫ 不用快捷键，Esc 不改。") : say("They work while a card is showing, in any app. While you type they stay out of your way, until you have stopped for two seconds. ⌃⌘↩ to allow and holding ⌃⌘⌫ to deny work then too.", "卡片出来时，在哪个 App 里都能用。你在打字时它们不抢键，停手两秒后才算。⌃⌘↩ 允许、按住 ⌃⌘⌫ 拒绝，打字时也能用。")))
                    .font(.system(size: 11)).lineSpacing(2).foregroundStyle(trouble == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .topLeading)
                if keys.yes != .yes || keys.no != .no { Button(say("Use 1 and 0", "恢复成 1 和 0")) { stop(); keys.yes = .yes; keys.no = .no }.buttonStyle(Pill()) }
            }
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }
    private func row(_ spot: Spot, _ title: String, _ how: String, _ key: Shortcut?) -> some View {
        Row(title, how) {
            Button { picking == spot ? stop() : start(spot) } label: {          // drawn as the key it stands for
                Text(picking == spot ? say("Press a key", "按下按键") : key?.name ?? say("None", "无")).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(picking == spot || key == nil ? .secondary : .primary).frame(minWidth: 18).padding(.horizontal, 10).frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Wash(0.13, light: 0.07)).shadow(color: .black.opacity(0.3), radius: 0, y: 1))
                    .overlay { if picking == spot { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2) } }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(say("Shortcut for \(title): \(key?.name ?? "none")", "\(title)的快捷键：\(key?.name ?? "无")"))
        }
    }
    private func start(_ spot: Spot) {
        stop(); picking = spot; keys.picking = true
        ear = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in e.isARepeat ? nil : hear(e) ? nil : e }
    }
    private func stop() { if let ear { NSEvent.removeMonitor(ear) }; ear = nil; picking = nil; trouble = nil; keys.picking = false }
    /// Picking the other one's key swaps the two.
    private func hear(_ e: NSEvent) -> Bool {
        guard let spot = picking else { return false }
        let mods = Shortcut.Mods(e.modifierFlags), bare = mods.isEmpty
        if bare, Int(e.keyCode) == kVK_Escape { stop(); return true }
        if mods == .command, e.charactersIgnoringModifiers == "w" { stop(); return false }
        func set(_ s: Shortcut?) { if spot == .yes { if s != nil, s == keys.no { keys.no = keys.yes }; keys.yes = s } else { if s != nil, s == keys.yes { keys.yes = keys.no }; keys.no = s } }
        if bare, Int(e.keyCode) == kVK_Delete { set(nil); stop(); return true }
        let s = Shortcut(code: Int(e.keyCode), mods: mods, label: e.charactersIgnoringModifiers ?? "")
        if let no = s.refused { trouble = no; return true }
        set(s); stop(); return true
    }
}
