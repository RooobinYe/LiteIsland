import Foundation
import LiteIslandCore

/// Sessions of Codex, whether they run in a terminal or in Codex Desktop, which is part of the ChatGPT app.
///
/// Both run the same engine with the same hooks. One process may serve many sessions: Codex Desktop has
/// a single one, and so do all terminals together.
public actor CodexProvider: SessionProvider {
    public nonisolated let agent = AgentKind.codex

    /// How long a turn may stay silent. Reasoning and single tool calls can take many minutes, and a
    /// session whose process has died is noticed right away, so this only catches lost events.
    private let silenceLimit: Duration
    private let terminals: CodexTerminals

    private var sessions: [String: CodexSession] = [:]
    private var exitWatchers: [Int32: ProcessExitWatcher] = [:]
    /// Pending work per session, replaced by its next event.
    private var transcriptReads: [String: Task<Void, Never>] = [:]
    private var settleTimers: [String: Task<Void, Never>] = [:]
    private var lastCards: [SessionCard] = []
    private var reportedDrift: Set<[String]> = []

    private let cards: (stream: AsyncStream<[SessionCard]>, continuation: AsyncStream<[SessionCard]>.Continuation)
    private let drift: (stream: AsyncStream<SchemaDriftEvent>, continuation: AsyncStream<SchemaDriftEvent>.Continuation)

    public init() { self.init(silenceLimit: .seconds(30 * 60), terminals: .live) }

    init(silenceLimit: Duration = .seconds(30 * 60), terminals: CodexTerminals) {
        self.silenceLimit = silenceLimit
        self.terminals = terminals
        cards = AsyncStream.makeStream()
        drift = AsyncStream.makeStream()
    }

    /// Supports a single consumer.
    public func snapshots() -> AsyncStream<[SessionCard]> { cards.stream }

    /// Supports a single consumer.
    public func driftEvents() -> AsyncStream<SchemaDriftEvent> { drift.stream }

    public func ingest(_ envelope: RawHookEnvelope) {
        guard var event = CodexEvent(envelope, reportDrift: { report($0, in: envelope) }) else { return }
        let id = event.sessionID
        if event.hook == .sessionEnd {
            // Another process may already have taken over the conversation.
            guard let session = sessions[id], event.hostPID == nil || event.hostPID == session.hostPID else { return }
            remove(id)
        } else {
            let known = sessions[id]
            let terminal = locateTerminal(for: &event, of: known)
            if known == nil {
                sessions[id] = CodexSession(startingWith: event)
            } else {
                sessions[id]?.apply(event)
            }
            sessions[id]?.terminal = terminal
            guard let session = sessions[id] else { return }
            [session.hostPID, terminal?.pid].forEach(watch)
            [known?.hostPID, known?.terminal?.pid].forEach(stopWatching)
            restartSettleTimer(for: session)
            readTranscript(of: session, after: event)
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
        transcriptReads.removeValue(forKey: id)?.cancel()
        settleTimers.removeValue(forKey: id)?.cancel()
        [session.hostPID, session.terminal?.pid].forEach(stopWatching)
    }

    /// Reports each kind of drift once, rather than with every event that has it.
    private func report(_ detail: String, in envelope: RawHookEnvelope) {
        guard reportedDrift.insert([envelope.eventName, detail]).inserted else { return }
        drift.continuation.yield(SchemaDriftEvent(agent: agent, eventName: envelope.eventName, detail: detail))
    }

    /// Finds the terminal of a session that a background server runs for it.
    ///
    /// - Returns: `nil` if the event itself already leads to the terminal or app.
    private func locateTerminal(for event: inout CodexEvent, of session: CodexSession?) -> CodexTerminal? {
        guard event.tty == nil, event.bundleIdentifier != CodexEvent.desktopApp,
              let pid = event.hostPID, terminals.isServer(pid)
        else { return nil }
        // Where the server was once started from says nothing about this session.
        event.focusTarget = nil
        let isPrompt = event.hook == .prompt && event.subagentID == nil
        guard isPrompt || session == nil else { return session?.terminal }
        guard var terminal = CodexTerminal.choose(
            from: terminals.open(), cwd: event.cwd, current: session?.terminal,
            promptDate: isPrompt ? event.date : nil
        ) else { return nil }
        // Within tmux it is the best guess, though.
        if terminal.bundleIdentifier == nil { terminal.bundleIdentifier = event.bundleIdentifier }
        return terminal
    }

    // MARK: - Liveness

    private func watch(_ pid: Int32?) {
        guard let pid, exitWatchers[pid] == nil else { return }
        exitWatchers[pid] = ProcessExitWatcher(pid: pid) { [weak self] in
            Task { await self?.processExited(pid) }
        }
    }

    private func stopWatching(_ pid: Int32?) {
        guard let pid, !sessions.values.contains(where: { $0.hostPID == pid || $0.terminal?.pid == pid }) else { return }
        exitWatchers[pid] = nil
    }

    private func processExited(_ pid: Int32) {
        exitWatchers[pid] = nil
        for session in sessions.values {
            if session.hostPID == pid {
                remove(session.id)
            } else if session.terminal?.pid == pid {
                // The background server still completes the turn, but afterwards nobody is there to go on.
                if session.phase.isActive { sessions[session.id]?.terminal = nil } else { remove(session.id) }
            }
        }
        publish()
    }

    private func restartSettleTimer(for session: CodexSession) {
        settleTimers.removeValue(forKey: session.id)?.cancel()
        guard let patience = session.patience(silenceLimit: silenceLimit) else { return }
        settleTimers[session.id] = Task { [weak self, id = session.id] in
            try? await Task.sleep(for: patience)
            await self?.settle(id)
        }
    }

    private func settle(_ id: String) {
        guard !Task.isCancelled else { return }
        sessions[id]?.settle(at: .now)
        publish()
    }

    // MARK: - Transcript

    /// Fills in what the event did not carry: replies in the middle of a turn, who decides on approvals,
    /// and the prompt if LiteIsland was started after it.
    private func readTranscript(of session: CodexSession, after event: CodexEvent) {
        // The end of a request says nothing new, and must not cut off a read that is under way.
        guard event.subagentID == nil || event.hook == .permission, event.hook != .response,
              let path = session.transcriptPath
        else { return }
        transcriptReads.removeValue(forKey: session.id)?.cancel()
        transcriptReads[session.id] = Task { [weak self, id = session.id, turnID = session.turnID] in
            let excerpt = await CodexTranscript.read(path: path, turnID: turnID)
            await self?.enrich(id, with: excerpt)
        }
    }

    private func enrich(_ id: String, with excerpt: CodexTranscript.Excerpt) {
        // A later event knows better.
        guard !Task.isCancelled else { return }
        sessions[id]?.enrich(with: excerpt, at: .now)
        if let session = sessions[id] { restartSettleTimer(for: session) }
        publish()
    }
}
