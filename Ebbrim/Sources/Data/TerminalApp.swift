import AppKit
import Darwin

/// The app a terminal chat runs in, found by walking up its process tree.
/// Rex and the like keep their shells in a helper ("Rex Server", started by
/// launchd, not by the app), so a helper stands for the app it belongs to:
/// `com.superlogical.rex.server` → `com.superlogical.rex`.
struct TerminalApp {
    let name: String
    let url: URL

    static func of(_ pid: Int32) -> TerminalApp? {
        var p = pid
        for _ in 0..<16 where p > 1 {
            if let b = bundle(at: path(p)), let app = app(of: b) { return app }
            var info = proc_bsdinfo()
            let n = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(p, PROC_PIDTBSDINFO, 0, &info, n) == n else { return nil }
            p = Int32(info.pbi_ppid)
        }
        return nil
    }

    /// The path of the app a program sits in: up to its first ".app".
    static func appPath(_ program: String) -> String? {
        guard let r = program.range(of: ".app/") else { return nil }
        return String(program[..<r.lowerBound]) + ".app"
    }

    private static func path(_ pid: Int32) -> String {
        var buf = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : ""
    }
    private static func bundle(at program: String) -> Bundle? {
        appPath(program).flatMap { Bundle(path: $0) }
    }
    private static func app(of b: Bundle) -> TerminalApp? {
        // Claude Code itself ships as claude.app: not the terminal.
        guard let id = b.bundleIdentifier, !id.hasPrefix("com.anthropic.") else { return nil }
        func named(_ u: URL) -> TerminalApp { .init(name: u.deletingPathExtension().lastPathComponent, url: u) }
        guard b.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true else { return named(b.bundleURL) }
        let owner = id.split(separator: ".").dropLast().joined(separator: ".")
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: owner).map(named)
    }
}
