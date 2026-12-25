import Darwin
import Foundation

/// The few facts about a running process needed to locate where an agent runs.
public struct ProcessEntry: Equatable, Sendable {
    public var pid: Int32
    public var parentPID: Int32
    public var name: String
    public var tty: String?

    public init(pid: Int32, parentPID: Int32, name: String, tty: String? = nil) {
        self.pid = pid
        self.parentPID = parentPID
        self.name = name
        self.tty = tty
    }
}

extension ProcessEntry {
    public init?(pid: Int32) {
        guard let info = Self.query(KERN_PROC_PID, pid).first else { return nil }
        self.init(info)
    }

    private init(_ info: kinfo_proc) {
        // NODEV (-1) means "no controlling terminal".
        let device = info.kp_eproc.e_tdev
        self.init(
            pid: info.kp_proc.p_pid,
            parentPID: info.kp_eproc.e_ppid,
            name: Self.name(of: info),
            tty: device == -1 ? nil : devname(device, S_IFCHR).map { "/dev/" + String(cString: $0) }
        )
    }

    /// The user's own processes of that name.
    public static func all(named name: String) -> [ProcessEntry] {
        query(KERN_PROC_UID, Int32(getuid())).filter { Self.name(of: $0) == name }.map(Self.init)
    }

    /// The ancestors of `pid`, nearest first, ending with the child of launchd.
    public static func ancestors(of pid: Int32) -> [ProcessEntry] {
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
    public static func bundleIdentifier(of pid: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        let path = String(decoding: buffer[..<Int(length)], as: UTF8.self)
        guard let end = path.range(of: ".app/")?.lowerBound else { return nil }
        return Bundle(path: path[..<end] + ".app")?.bundleIdentifier
    }

    private static func name(of info: kinfo_proc) -> String {
        withUnsafeBytes(of: info.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// Uses `sysctl` because `proc_pidinfo` is denied for other users' processes, and terminal
    /// tabs run their shell under a root-owned `/usr/bin/login`.
    private static func query(_ kind: Int32, _ value: Int32) -> [kinfo_proc] {
        var query = [CTL_KERN, KERN_PROC, kind, value], size = 0
        guard sysctl(&query, UInt32(query.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        // Some room for processes that start in between.
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 16)
        size = list.count * stride
        // An unknown PID succeeds with a size of zero.
        guard sysctl(&query, UInt32(query.count), &list, &size, nil, 0) == 0 else { return [] }
        return Array(list.prefix(size / stride))
    }
}
