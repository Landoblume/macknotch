import AppKit

/// Brings up the terminal a Claude Code session runs in.
@MainActor
enum SessionJump {
    /// False if no app could be found, such as for a session started over SSH.
    static func open(_ process: pid_t) -> Bool {
        let chain = ancestors(of: process)
        guard let app = chain.lazy.compactMap(NSRunningApplication.init(processIdentifier:))
            .first(where: { $0.activationPolicy == .regular }) else { return false }
        if app.bundleIdentifier == "com.microsoft.VSCode", hasTabExtension,
           let link = URL(string: "vscode://landoblume.spin-off/focus?pids=\(chain.prefix(12).map(String.init).joined(separator: ","))") {
            return NSWorkspace.shared.open(link)
        }
        // From the background, macOS follows a request to open an app more reliably than `activate`.
        guard let bundle = app.bundleURL else { return app.activate() }
        NSWorkspace.shared.openApplication(at: bundle, configuration: NSWorkspace.OpenConfiguration())
        return true
    }

    /// The process itself, its shell, and so on up to the app.
    static func ancestors(of process: pid_t) -> [pid_t] {
        var chain: [pid_t] = []
        var next = process
        while next > 1, !chain.contains(next) {
            chain.append(next)
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, next]
            guard sysctl(&query, UInt32(query.count), &info, &size, nil, 0) == 0, size > 0 else { break }
            next = info.kp_eproc.e_ppid
        }
        return chain
    }

    /// VS Code can only show one of its terminals through an extension.
    private static var hasTabExtension: Bool {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".vscode/extensions")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.contains { $0.hasPrefix("landoblume.spin-off-") }
    }
}
