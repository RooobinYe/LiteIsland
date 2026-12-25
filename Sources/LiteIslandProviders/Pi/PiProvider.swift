import Foundation
import LiteIslandCore

/// Sessions of the Pi coding agent, reported by the extension that runs inside of it.
///
/// One process has one session at a time, but can turn to another. The extension leaves subagents out.
public actor PiProvider: SessionProvider {
    public nonisolated let agent = AgentKind.pi

    /// How long a turn may stay silent. Reasoning and single tool calls can take many minutes, and a
    /// session whose process has died is noticed right away, so this only catches lost events.
    private let silenceLimit: Duration

    private var sessions: [String: PiSession] = [:]
    /// The session that each process has turned to, and the time of its latest event.
    private var latestEvents: [Int32: (sessionID: String, date: Date)] = [:]
    private var exitWatchers: [Int32: ProcessExitWatcher] = [:]
    private var silenceTimers: [String: Task<Void, Never>] = [:]
    private var lastCards: [SessionCard] = []
    private var reportedDrift: Set<[String]> = []

    private let cards: (stream: AsyncStream<[SessionCard]>, continuation: AsyncStream<[SessionCard]>.Continuation)
    private let drift: (stream: AsyncStream<SchemaDriftEvent>, continuation: AsyncStream<SchemaDriftEvent>.Continuation)

    public init(silenceLimit: Duration = .seconds(30 * 60)) {
        self.silenceLimit = silenceLimit
        cards = AsyncStream.makeStream()
        drift = AsyncStream.makeStream()
    }

    /// Supports a single consumer.
    public func snapshots() -> AsyncStream<[SessionCard]> { cards.stream }

    /// Supports a single consumer.
    public func driftEvents() -> AsyncStream<SchemaDriftEvent> { drift.stream }

    public func ingest(_ envelope: RawHookEnvelope) {
        guard let event = PiEvent(envelope, reportDrift: { report($0, in: envelope) }) else { return }
        let id = event.sessionID
        if let pid = event.hostPID {
            // Every session has a connection of its own, so the last events of the previous one may
            // come in late.
            if let latest = latestEvents[pid], latest.sessionID != id, event.date < latest.date { return }
            latestEvents[pid] = (id, event.date)
            // The end of the previous session may have been lost.
            for other in sessions.values where other.hostPID == pid && other.id != id { remove(other.id) }
        }
        if event.hook == .shutdown {
            // The same conversation may be open in another process by now.
            if let session = sessions[id], event.hostPID == nil || event.hostPID == session.hostPID { remove(id) }
        } else {
            if sessions[id] == nil {
                sessions[id] = PiSession(startingWith: event)
            } else {
                sessions[id]?.apply(event)
            }
            if let session = sessions[id] {
                watchProcess(of: session)
                restartSilenceTimer(for: session)
            }
        }
        publish()
    }

    private func publish() {
        let current = sessions.values.map(\.card).sorted { $0.id < $1.id }
        guard current != lastCards else { return }
        lastCards = current
        cards.continuation.yield(current)
    }

    private func remove(_ id: String) {
        guard let session = sessions.removeValue(forKey: id) else { return }
        silenceTimers.removeValue(forKey: id)?.cancel()
        if let pid = session.hostPID { stopWatching(pid) }
    }

    /// Reports each kind of drift once, rather than with every event that has it.
    private func report(_ detail: String, in envelope: RawHookEnvelope) {
        guard reportedDrift.insert([envelope.eventName, detail]).inserted else { return }
        drift.continuation.yield(SchemaDriftEvent(agent: agent, eventName: envelope.eventName, detail: detail))
    }

    // MARK: - Liveness

    private func watchProcess(of session: PiSession) {
        guard let pid = session.hostPID, exitWatchers[pid] == nil else { return }
        exitWatchers[pid] = ProcessExitWatcher(pid: pid) { [weak self] in
            Task { await self?.processExited(pid) }
        }
    }

    /// A session that moved on to a new process leaves its old watcher behind until that one exits.
    private func stopWatching(_ pid: Int32) {
        guard !sessions.values.contains(where: { $0.hostPID == pid }) else { return }
        exitWatchers[pid] = nil
    }

    private func processExited(_ pid: Int32) {
        exitWatchers[pid] = nil
        latestEvents[pid] = nil
        for session in sessions.values where session.hostPID == pid { remove(session.id) }
        publish()
    }

    private func restartSilenceTimer(for session: PiSession) {
        silenceTimers.removeValue(forKey: session.id)?.cancel()
        guard session.phase == .thinking else { return }
        silenceTimers[session.id] = Task { [weak self, silenceLimit, id = session.id] in
            try? await Task.sleep(for: silenceLimit)
            await self?.settle(id)
        }
    }

    private func settle(_ id: String) {
        guard !Task.isCancelled else { return }
        sessions[id]?.settle(at: .now)
        publish()
    }
}
