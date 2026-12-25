import Darwin
import Dispatch

/// Reports when a process exits, through `kqueue` and therefore without polling.
final class ProcessExitWatcher: Sendable {
    private let source: any DispatchSourceProcess

    init(pid: Int32, onExit: @escaping @Sendable () -> Void) {
        source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit)
        source.setEventHandler(handler: onExit)
        source.activate()
        // It may have exited before it could be watched.
        if kill(pid, 0) != 0, errno == ESRCH { onExit() }
    }

    deinit { source.cancel() }
}
