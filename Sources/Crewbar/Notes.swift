import AppKit
import CrewbarCore
import UserNotifications

/// One notification when somebody starts waiting for you or stops with an error, gone again once that is over.
/// macOS asks for permission the first time there is something to say.
final class Notes: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private var shown = Set(UserDefaults.standard.stringArray(forKey: "shown") ?? []) { didSet { if shown != oldValue { UserDefaults.standard.set(Array(shown), forKey: "shown") } } }      // kept, so a restart neither repeats one nor misses one
    private var last: [Agent]?
    private(set) var refused = false { didSet { if refused != oldValue { delegate.store.refused = refused } } }

    override init() { super.init(); center.delegate = self; look()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in guard let self else { return }; look(); last.map(update) }   // left the app without answering: say it now
    }

    func look() { center.getNotificationSettings { s in DispatchQueue.main.async { let was = self.refused; self.refused = s.authorizationStatus == .denied; if was, !self.refused { self.shown = []; self.last.map(self.update) } } }          // allowed after all: say what is still waiting
     }
    func again() { last.map(update) }
    func update(_ agents: [Agent]) {
        last = agents
        var waiting: Set<String> = []
        // In front is not enough, you may have walked away. A terminal in front does not say which of its tabs you see.
        let front = NSWorkspace.shared.frontmostApplication?.bundleURL, watching = front != nil && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 60
        for a in agents {
            for j in a.jobs where j.state != .working {
                if delegate.door.asks.contains(where: { $0.session == j.id }) { continue }          // the question itself is on its way to you
                let id = "\(a.id) \(j.mark)"
                waiting.insert(id)
                guard !(watching && !j.away && Icons.app(of: a) == front), shown.insert(id).inserted else { continue }   // not while you are looking at it
                let note = UNMutableNotificationContent()
                note.title = j.project; note.body = a.name + say(": ", "，") + (j.step.isEmpty ? say("waiting for you", "等待回复") : j.step) + Icons.whereabouts(j); note.sound = .default
                note.threadIdentifier = a.id; note.userInfo = ["agent": a.id, "job": j.id]
                center.requestAuthorization(options: [.alert, .sound]) { ok, error in
                    if ok { DispatchQueue.main.async { self.refused = false; if self.shown.contains(id) { self.center.add(UNNotificationRequest(identifier: id, content: note, trigger: nil)) } } }     // unless it was answered meanwhile
                    else { self.look(); NSLog("Crewbar notifications are off: \(error?.localizedDescription ?? "not allowed")") }
                }
            }
        }
        let done = shown.subtracting(waiting)
        if !done.isEmpty { center.removeDeliveredNotifications(withIdentifiers: Array(done)); shown.subtract(done) }
    }

    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let info = r.notification.request.content.userInfo, id = info["agent"] as? String, job = info["job"] as? String
        await MainActor.run { delegate.go(to: id, job: job) }
    }
}
