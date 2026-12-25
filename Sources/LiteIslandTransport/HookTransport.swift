import LiteIslandCore

/// The live wire path: socket server → capture tap → providers.
public actor HookTransport {
    public nonisolated let recorder = EventRecorder()

    private let server: SocketServer
    private let router: EventRouter
    private var pump: Task<Void, Never>?

    public init(router: EventRouter, socketPath: String = HookWire.defaultSocketPath) {
        self.router = router
        server = SocketServer(socketPath: socketPath)
    }

    public func start() async throws {
        try await server.start()
        pump = Task { [server, recorder, router] in
            for await envelope in server.events {
                await recorder.record(envelope)
                await router.dispatch(envelope)
            }
        }
    }

    /// Stops listening and returns once already received events have been dispatched.
    public func stop() async {
        await server.stop()
        await pump?.value
    }
}
