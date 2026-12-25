import Darwin
import Foundation

/// The few facts about a running process needed to find the app and terminal it belongs to.
package struct ProcessEntry: Equatable, Sendable {
    package var pid: Int32
    package var parentPID: Int32
    package var name: String
    package var tty: String?

    package init(pid: Int32, parentPID: Int32, name: String, tty: String? = nil) {
        self.pid = pid
        self.parentPID = parentPID
        self.name = name
        self.tty = tty
    }
}

extension ProcessEntry {
    /// Uses `sysctl` because `proc_pidinfo` is denied for other users' processes, and terminal
    /// tabs run their shell under a root-owned `/usr/bin/login`.
    package init?(pid: Int32) {
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        // An unknown PID succeeds with a size of zero.
        guard sysctl(&query, UInt32(query.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }

        self.pid = pid
        parentPID = info.kp_eproc.e_ppid
        name = withUnsafeBytes(of: info.kp_proc.p_comm) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        // NODEV (-1) means "no controlling terminal".
        let device = info.kp_eproc.e_tdev
        tty = device == -1 ? nil : devname(device, S_IFCHR).map { "/dev/" + String(cString: $0) }
    }

    /// The ancestors of `pid`, nearest first, ending with the child of launchd.
    package static func ancestors(of pid: Int32) -> [ProcessEntry] {
        var result: [ProcessEntry] = []
        var next = ProcessEntry(pid: pid)?.parentPID ?? 0
        // The depth limit only guards against a cycle caused by PID reuse mid-walk.
        while next > 1, result.count < 32, let entry = ProcessEntry(pid: next) {
            result.append(entry)
            next = entry.parentPID
        }
        return result
    }

    /// Identifier of the outermost app bundle containing the executable of `pid`.
    package static func bundleIdentifier(of pid: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        let path = String(decoding: buffer[..<Int(length)], as: UTF8.self)
        guard let end = path.range(of: ".app/")?.lowerBound else { return nil }
        return Bundle(path: path[..<end] + ".app")?.bundleIdentifier
    }
}
