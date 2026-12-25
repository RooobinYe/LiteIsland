import Foundation
import LiteIslandCore

/// One conversation of an agent, with a state machine of its own.
protocol AgentSession {
    associatedtype Event

    var id: String { get }
    var hostPID: Int32? { get }
    var card: SessionCard { get }
    /// The processes whose exit concerns the session.
    var processIDs: [Int32] { get }

    /// - Returns: `nil` for events that are no activity in a conversation LiteIsland does not know yet.
    init?(startingWith event: Event)
    mutating func apply(_ event: Event)
    /// How long the session may stay silent before `settle` applies, or nil if it may forever.
    func patience(silenceLimit: Duration) -> Duration?
    mutating func settle(at date: Date)
}

extension AgentSession {
    var processIDs: [Int32] { [hostPID].compactMap(\.self) }

    func patience(silenceLimit: Duration) -> Duration? { card.phase == .thinking ? silenceLimit : nil }
}

/// The sessions of one provider, with the work that is pending for them.
struct SessionStore<Session: AgentSession> {
    let cards = AsyncStream.makeStream(of: [SessionCard].self)
    let drift = AsyncStream.makeStream(of: SchemaDriftEvent.self)
    var sessions: [String: Session] = [:]

    /// How long a turn may stay silent. Reasoning and single tool calls can take many minutes, and a
    /// session whose process has died is noticed right away, so this only catches lost events.
    fileprivate let silenceLimit: Duration
    fileprivate var exitWatchers: [Int32: ProcessExitWatcher] = [:]
    /// Pending work per session, replaced by its next event.
    fileprivate var transcriptReads: [String: Task<Void, Never>] = [:]
    fileprivate var silenceTimers: [String: Task<Void, Never>] = [:]
    fileprivate var lastCards: [SessionCard] = []
    fileprivate var reportedDrift: Set<[String]> = []

    init(silenceLimit: Duration = .seconds(30 * 60)) {
        self.silenceLimit = silenceLimit
    }
}

/// What all providers do alike: keep sessions, publish their cards, and notice silence and dead
/// processes. What an event means is up to each provider and its sessions.
protocol SessionTracking: Actor, SessionProvider {
    associatedtype Session: AgentSession

    var store: SessionStore<Session> { get set }
    /// Decides what becomes of the sessions that a process has left behind.
    func processExited(_ pid: Int32)
}

extension SessionTracking {
    func processExited(_ pid: Int32) { removeSessions(hostedBy: pid) }

    /// - Parameter prepare: Completes the session with what the event alone does not tell.
    /// - Returns: The session, or nil if there is none for the event.
    @discardableResult
    func apply(_ event: Session.Event, to id: String, prepare: (inout Session) -> Void = { _ in }) -> Session? {
        let previousProcesses = store.sessions[id]?.processIDs ?? []
        var next = store.sessions[id]
        if next == nil { next = Session(startingWith: event) } else { next?.apply(event) }
        guard var session = next else { return nil }
        prepare(&session)
        store.sessions[id] = session
        session.processIDs.forEach(watch)
        previousProcesses.forEach(stopWatching)
        restartSilenceTimer(for: session)
        return session
    }

    func remove(_ id: String) {
        guard let session = store.sessions.removeValue(forKey: id) else { return }
        store.transcriptReads.removeValue(forKey: id)?.cancel()
        store.silenceTimers.removeValue(forKey: id)?.cancel()
        session.processIDs.forEach(stopWatching)
    }

    /// Leaves out conversations that already go on in a new process, whose PID they have by now.
    func removeSessions(hostedBy pid: Int32) {
        for session in store.sessions.values where session.hostPID == pid { remove(session.id) }
    }

    func publish() {
        let current = store.sessions.values.map(\.card).sorted { $0.id < $1.id }
        guard current != store.lastCards else { return }
        store.lastCards = current
        store.cards.continuation.yield(current)
    }

    /// Reports each kind of drift once, rather than with every event that has it.
    func report(_ detail: String, in envelope: RawHookEnvelope) {
        guard store.reportedDrift.insert([envelope.eventName, detail]).inserted else { return }
        store.drift.continuation.yield(SchemaDriftEvent(agent: agent, eventName: envelope.eventName, detail: detail))
    }

    // MARK: - Liveness

    private func watch(_ pid: Int32) {
        guard store.exitWatchers[pid] == nil else { return }
        store.exitWatchers[pid] = ProcessExitWatcher(pid: pid) { [weak self] in
            Task { await self?.exited(pid) }
        }
    }

    private func stopWatching(_ pid: Int32) {
        guard !store.sessions.values.contains(where: { $0.processIDs.contains(pid) }) else { return }
        store.exitWatchers[pid] = nil
    }

    private func exited(_ pid: Int32) {
        store.exitWatchers[pid] = nil
        processExited(pid)
        publish()
    }

    func restartSilenceTimer(for session: Session) {
        let id = session.id
        store.silenceTimers.removeValue(forKey: id)?.cancel()
        guard let patience = session.patience(silenceLimit: store.silenceLimit) else { return }
        store.silenceTimers[id] = Task { [weak self] in
            try? await Task.sleep(for: patience)
            await self?.settle(id)
        }
    }

    private func settle(_ id: String) {
        guard !Task.isCancelled else { return }
        store.sessions[id]?.settle(at: .now)
        publish()
    }

    // MARK: - Transcript

    /// Fills in what the events did not carry, unless the next event comes first.
    func readTranscript<Excerpt: Sendable>(
        for id: String,
        read: @escaping @Sendable () async -> Excerpt,
        enrich: @escaping @Sendable (inout Session, Excerpt) -> Void
    ) {
        cancelTranscriptRead(for: id)
        store.transcriptReads[id] = Task { [weak self] in
            let excerpt = await read()
            await self?.finishRead(for: id) { enrich(&$0, excerpt) }
        }
    }

    /// For an event that knows better than a read which is still under way.
    func cancelTranscriptRead(for id: String) {
        store.transcriptReads.removeValue(forKey: id)?.cancel()
    }

    private func finishRead(for id: String, enrich: @Sendable (inout Session) -> Void) {
        guard !Task.isCancelled, var session = store.sessions[id] else { return }
        let patience = session.patience(silenceLimit: store.silenceLimit)
        enrich(&session)
        store.sessions[id] = session
        if session.patience(silenceLimit: store.silenceLimit) != patience { restartSilenceTimer(for: session) }
        publish()
    }
}
