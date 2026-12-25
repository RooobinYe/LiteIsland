import Darwin
import Foundation
import LiteIslandCore

/// Captures where the hook fired from, using only the environment and process ancestry.
enum FocusCapture {
    static func current() -> FocusTarget {
        let environment = ProcessInfo.processInfo.environment.filter { !$0.value.isEmpty }
        let host = hostProcess()
        let bundleIdentifier = environment["__CFBundleIdentifier"]
        let tmuxPane = environment["TMUX_PANE"]

        // Desktop apps run hooks without a terminal, so the app itself is the jump target.
        if let bundleIdentifier, host.tty == nil, tmuxPane == nil, environment["TERM_PROGRAM"] == nil {
            return .desktopApp(bundleIdentifier: bundleIdentifier)
        }
        return .terminal(TerminalRoute(
            program: environment["TERM_PROGRAM"],
            bundleIdentifier: bundleIdentifier,
            tty: host.tty,
            tmuxPane: tmuxPane,
            // TMUX is "<socket path>,<server pid>,<session index>".
            tmuxSocket: environment["TMUX"]?.split(separator: ",").first.map(String.init),
            ghosttySurfaceID: environment["GHOSTTY_SURFACE_ID"],
            hostPID: host.pid
        ))
    }

    private static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "fish", "ksh", "csh", "tcsh"]

    /// Finds the process that fired the hook. Agents usually run hooks through `sh -c`, so the
    /// direct parent may be a shell that exits right after us; the host is the first ancestor
    /// that is not a shell. The hook itself may be detached from the terminal its host runs in,
    /// so the TTY is taken from the first process on that path which has one.
    private static func hostProcess() -> (pid: Int32?, tty: String?) {
        var tty = processInfo(getpid()).flatMap(ttyPath)
        var pid = getppid()
        // The depth limit only guards against a cycle caused by PID reuse mid-walk.
        for _ in 0..<16 {
            guard pid > 1, let info = processInfo(pid) else { break }
            tty = tty ?? ttyPath(info)
            if !shells.contains(name(of: info)) {
                return (pid, tty)
            }
            pid = Int32(info.pbi_ppid)
        }
        return (nil, tty)
    }

    private static func processInfo(_ pid: Int32) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    private static func name(of info: proc_bsdinfo) -> String {
        withUnsafeBytes(of: info.pbi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private static func ttyPath(_ info: proc_bsdinfo) -> String? {
        // NODEV (-1) and 0 both mean "no controlling terminal".
        guard info.e_tdev != 0, info.e_tdev != UInt32.max,
              let name = devname(dev_t(bitPattern: info.e_tdev), S_IFCHR)
        else { return nil }
        return "/dev/" + String(cString: name)
    }
}
