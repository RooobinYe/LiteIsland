import Foundation
import LiteIslandCore

/// Sessions of Codex, whether they run in a terminal or in Codex Desktop, which is part of the ChatGPT app.
///
/// Both run the same engine with the same hooks. One process may serve many sessions: Codex Desktop has
/// a single one, and so do all terminals together.
public actor CodexProvider: SessionProvider, SessionTracking {
    public nonisolated let agent = AgentKind.codex
    var store: SessionStore<CodexSession>
    private let terminals: CodexTerminals
    private let indexPath: String

    public init() { self.init(terminals: .live, indexPath: CodexIndex.path) }

    init(silenceLimit: Duration = .seconds(30 * 60), terminals: CodexTerminals, indexPath: String) {
        store = SessionStore(silenceLimit: silenceLimit)
        self.terminals = terminals
        self.indexPath = indexPath
    }

    /// Supports a single consumer.
    public func snapshots() -> AsyncStream<[SessionCard]> { store.cards.stream }

    /// Supports a single consumer.
    public func driftEvents() -> AsyncStream<SchemaDriftEvent> { store.drift.stream }

    public func ingest(_ envelope: RawHookEnvelope) {
        guard var event = CodexEvent(envelope, reportDrift: { report($0, in: envelope) }) else { return }
        let id = event.sessionID
        if event.hook == .sessionEnd {
            // Another process may already have taken over the conversation.
            guard let session = store.sessions[id], event.hostPID == nil || event.hostPID == session.hostPID
            else { return }
            remove(id)
        } else {
            let terminal = locateTerminal(for: &event, of: store.sessions[id])
            guard let session = apply(event, to: id, prepare: { $0.terminal = terminal }) else { return }
            readTranscript(of: session, after: event)
        }
        publish()
    }

    func processExited(_ pid: Int32) {
        removeSessions(hostedBy: pid)
        for session in store.sessions.values where session.terminal?.pid == pid {
            // The background server still completes the turn, but afterwards nobody is there to go on.
            if session.phase.isActive { store.sessions[session.id]?.terminal = nil } else { remove(session.id) }
        }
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

    /// Fills in what the event did not carry: the title of the conversation, replies in the middle of a
    /// turn, and the prompt if LiteIsland was started after it.
    private func readTranscript(of session: CodexSession, after event: CodexEvent) {
        // The end of a request says nothing new, and must not cut off a read that is under way.
        guard event.subagentID == nil, event.hook != .response, let path = session.transcriptPath else { return }
        readTranscript(for: session.id) { [id = session.id, turnID = session.turnID, indexPath] in
            var excerpt = await CodexTranscript.read(path: path, turnID: turnID)
            excerpt.title = await CodexIndex.title(of: id, path: indexPath)
            return excerpt
        } enrich: { $0.enrich(with: $1) }
    }
}
