import AppKit

/// From a terminal app to the very tab somebody is waiting in. macOS asks you once whether Crewbar may do that. Say no and the app still comes to the front, as it always did.
enum Tab {
    private static let ways = [
        "com.apple.Terminal": """
            on run argv
              tell application id "com.apple.Terminal"
                repeat with w in windows
                  repeat with t in tabs of w
                    if tty of t is item 1 of argv then
                      set selected of t to true
                      if miniaturized of w then set miniaturized of w to false
                      set index of w to 1
                      return
                    end if
                  end repeat
                end repeat
              end tell
            end run
            """,
        "com.googlecode.iterm2": """
            on run argv
              tell application id "com.googlecode.iterm2"
                repeat with w in windows
                  repeat with t in tabs of w
                    repeat with s in sessions of t
                      if tty of s is item 1 of argv then
                        select w
                        select t
                        select s
                        return
                      end if
                    end repeat
                  end repeat
                end repeat
              end tell
            end run
            """]
    /// The terminal a program runs in, such as "/dev/ttys003".
    static func tty(of pid: Int32) -> String? {
        var i = proc_bsdinfo(); let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 1, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, size) == size, i.e_tdev != 0, i.e_tdev != UInt32.max, let name = devname(dev_t(bitPattern: i.e_tdev), S_IFCHR) else { return nil }
        let s = String(cString: name); return s.hasPrefix("ttys") ? "/dev/" + s : nil
    }
    /// The app is on its way to the front already. This only picks the tab, and waits for nobody.
    static func show(_ tty: String?, in app: URL) {
        guard !demo, let tty, let id = Bundle(url: app)?.bundleIdentifier, let way = ways[id], !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { return }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-e", way, tty]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}
