import Foundation
import LiteIslandCore

/// Sessions of the Pi coding agent, reported by the extension that runs inside of it.
///
/// One process has one session at a time, but can turn to another. The extension leaves subagents out.
public actor PiProvider: SessionProvider, SessionTracking {
    public nonisolated let agent = AgentKind.pi
    var store: SessionStore<PiSession>
    /// The session that each process has turned to, and the time of its latest event.
    private var latestEvents: [Int32: (sessionID: String, date: Date)] = [:]

    public init(silenceLimit: Duration = .seconds(30 * 60)) {
        store = SessionStore(silenceLimit: silenceLimit)
    }

    /// Supports a single consumer.
    public func snapshots() -> AsyncStream<[SessionCard]> { store.cards.stream }

    /// Supports a single consumer.
    public func driftEvents() -> AsyncStream<SchemaDriftEvent> { store.drift.stream }

    public func ingest(_ envelope: RawHookEnvelope) {
        guard let event = PiEvent(envelope, reportDrift: { report($0, in: envelope) }) else { return }
        let id = event.sessionID
        if let pid = event.hostPID {
            // Every session has a connection of its own, so the last events of the previous one may
            // come in late.
            if let latest = latestEvents[pid], latest.sessionID != id, event.date < latest.date { return }
            latestEvents[pid] = (id, event.date)
            // The end of the previous session may have been lost.
            for other in store.sessions.values where other.hostPID == pid && other.id != id { remove(other.id) }
        }
        if event.hook == .shutdown {
            // The same conversation may be open in another process by now.
            if let session = store.sessions[id], event.hostPID == nil || event.hostPID == session.hostPID { remove(id) }
        } else {
            apply(event, to: id)
        }
        publish()
    }

    func processExited(_ pid: Int32) {
        latestEvents[pid] = nil
        removeSessions(hostedBy: pid)
    }
}
