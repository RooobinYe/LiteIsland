import Darwin
import Foundation
import LiteIslandCore

/// A `codex` process in a terminal.
///
/// Codex runs the sessions of most terminals in one background server (`codex app-server`), which all
/// hooks come from. Nothing in them tells which terminal a session is shown in. But when a prompt
/// arrives, its terminal is the one that has just received a keystroke.
struct CodexTerminal: Equatable {
    var pid: Int32
    var tty: String
    var cwd: String?
    var bundleIdentifier: String?
    var lastInput: Date

    var focusTarget: FocusTarget? {
        bundleIdentifier.map { .terminal(bundleIdentifier: $0, tty: tty) }
    }

    /// - Parameters:
    ///   - current: The terminal known so far.
    ///   - promptDate: When the user sent a prompt, or nil for any other event.
    static func choose(
        from terminals: [CodexTerminal], cwd: String?, current: CodexTerminal?, promptDate: Date?
    ) -> CodexTerminal? {
        if let promptDate {
            // The user may have typed on since, there or elsewhere.
            let recent = terminals.filter { abs($0.lastInput.timeIntervalSince(promptDate)) < 1 }
            func latest(of terminals: [CodexTerminal]) -> CodexTerminal? {
                terminals.filter { $0.lastInput <= promptDate }.max { $0.lastInput < $1.lastInput }
                    ?? terminals.min { $0.lastInput < $1.lastInput }
            }
            if let terminal = recent.first(where: { $0.pid == current?.pid })
                ?? latest(of: recent.filter { $0.cwd == cwd }) ?? latest(of: recent) { return terminal }
        }
        let byInput = terminals.sorted { $0.lastInput > $1.lastInput }
        // A prompt that had to wait in a queue is sent without a keystroke.
        if let current = byInput.first(where: { $0.pid == current?.pid }) { return current }
        let sameFolder = byInput.filter { $0.cwd == cwd }
        return promptDate != nil || sameFolder.count == 1 ? sameFolder.first : nil
    }
}

/// Looks up processes at the moment of an event. Replaced in tests.
struct CodexTerminals: Sendable {
    /// Whether the process is the background server, and not a session's own process.
    var isServer: @Sendable (_ pid: Int32) -> Bool
    var open: @Sendable () -> [CodexTerminal]

    static let live = CodexTerminals(
        // Its parent says nothing: that is the terminal that happened to start it, or its updater.
        isServer: { pid in
            let arguments = arguments(of: pid)
            return arguments.contains("app-server") && arguments.contains("--listen")
        },
        open: { processes([CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(getuid())]).compactMap(terminal) }
    )

    private static func arguments(of pid: Int32) -> [String] {
        var query = [CTL_KERN, KERN_PROCARGS2, pid], size = 0
        guard sysctl(&query, UInt32(query.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        let countSize = MemoryLayout<Int32>.size
        guard sysctl(&query, UInt32(query.count), &buffer, &size, nil, 0) == 0, size > countSize else { return [] }
        let count = Int(buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        // The path of the executable comes first. The environment comes last, and is of no concern.
        return buffer[countSize..<size].split(separator: 0).dropFirst().prefix(max(count, 0))
            .map { String(decoding: $0, as: UTF8.self) }
    }

    private static func process(_ pid: Int32) -> kinfo_proc? {
        processes([CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]).first
    }

    private static func processes(_ query: [Int32]) -> [kinfo_proc] {
        var query = query, size = 0
        guard sysctl(&query, UInt32(query.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        // Some room for processes that start in between.
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 16)
        size = list.count * stride
        guard sysctl(&query, UInt32(query.count), &list, &size, nil, 0) == 0 else { return [] }
        return Array(list.prefix(size / stride))
    }

    private static func terminal(_ process: kinfo_proc) -> CodexTerminal? {
        let name = withUnsafeBytes(of: process.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        // -1 means "no controlling terminal".
        guard name == "codex", process.kp_eproc.e_tdev != -1,
              let device = devname(process.kp_eproc.e_tdev, S_IFCHR)
        else { return nil }
        let tty = "/dev/" + String(cString: device), pid = process.kp_proc.p_pid
        // The kernel keeps the time of the last keystroke here, as `w` shows it.
        var status = stat()
        guard stat(tty, &status) == 0 else { return nil }
        let input = Double(status.st_atimespec.tv_sec) + Double(status.st_atimespec.tv_nsec) / 1e9
        return CodexTerminal(
            pid: pid, tty: tty, cwd: workingDirectory(of: pid), bundleIdentifier: app(of: process),
            lastInput: Date(timeIntervalSince1970: input)
        )
    }

    private static func workingDirectory(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// The app that launchd started and that the process descends from. Nil within tmux.
    private static func app(of process: kinfo_proc) -> String? {
        var ancestor = process
        for _ in 0..<32 where ancestor.kp_eproc.e_ppid > 1 {
            guard let parent = Self.process(ancestor.kp_eproc.e_ppid) else { return nil }
            ancestor = parent
        }
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(ancestor.kp_proc.p_pid, &buffer, UInt32(buffer.count))
        let path = String(decoding: buffer.prefix(Int(max(length, 0))), as: UTF8.self)
        guard let end = path.range(of: ".app/")?.lowerBound else { return nil }
        return Bundle(path: path[..<end] + ".app")?.bundleIdentifier
    }
}
