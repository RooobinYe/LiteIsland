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
        open: { ProcessEntry.all(named: "codex").compactMap(terminal) }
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

    private static func terminal(_ process: ProcessEntry) -> CodexTerminal? {
        // The kernel keeps the time of the last keystroke here, as `w` shows it.
        var status = stat()
        guard let tty = process.tty, stat(tty, &status) == 0 else { return nil }
        let input = Double(status.st_atimespec.tv_sec) + Double(status.st_atimespec.tv_nsec) / 1e9
        // The app that launchd started and that the process descends from. Has none within tmux.
        let app = ProcessEntry.ancestors(of: process.pid).last ?? process
        return CodexTerminal(
            pid: process.pid, tty: tty, cwd: workingDirectory(of: process.pid),
            bundleIdentifier: ProcessEntry.bundleIdentifier(of: app.pid), lastInput: Date(timeIntervalSince1970: input)
        )
    }

    private static func workingDirectory(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
