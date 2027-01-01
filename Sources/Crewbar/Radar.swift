import AppKit
import CrewbarCore

/// Which AI apps are here and which of them are open. The system says when one opens or quits, so nothing polls. Main thread only.
final class Radar {
    private var apps: [Known.App] = [], looked = Date.distantPast
    private var ends: [pid_t: DispatchSourceProcess] = [:]
    private let changed: () -> Void
    init(changed: @escaping () -> Void) {
        self.changed = changed
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in self?.again() }
    }
    private func again() { looked = .distantPast; changed() }
    /// macOS does not always say that an app has quit, but the kernel does.
    private func isOpen(_ a: NSRunningApplication) -> Bool {
        let pid = a.processIdentifier; guard pid > 0, !a.isTerminated, kill(pid, 0) == 0 else { return false }
        if ends[pid] == nil {
            let e = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
            e.setEventHandler { [weak self] in self?.ends.removeValue(forKey: pid)?.cancel(); self?.again() }
            ends[pid] = e; e.resume()
        }
        return true
    }
    static let claude = "com.anthropic.claudefordesktop"
    func fill(_ agents: [Agent]) -> [Agent] {
        if looked.timeIntervalSinceNow < -300 {          // every five minutes, for one that was put in or thrown away
            looked = Date()
            for (pid, e) in ends where kill(pid, 0) != 0 { e.cancel(); ends[pid] = nil }
            apps = (Known.apps + [(id: "claude", bundle: Self.claude)]).compactMap { k in
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: k.bundle) else { return nil }
                let open = NSRunningApplication.runningApplications(withBundleIdentifier: k.bundle).filter(isOpen).isEmpty == false
                return Known.App(id: k.id, bundle: k.bundle, name: Icons.name(url), path: Icons.path(url), open: open)
            }
        }
        // The Claude app on its own is not Claude Code, so it adds no line.
        return Known.fill(agents, with: agents.contains { $0.id == "claude" } ? apps : apps.filter { $0.id != "claude" }) { Icons.app(of: $0).map(Icons.path) }
    }
}
