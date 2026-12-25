import Foundation

extension AsyncStream where Element == [SessionCard] {
    /// Leaves out sessions that have rested for too long. They return with their next activity.
    ///
    /// Sits between the hub, which only merges and sorts, and the UI, so that the same rule holds
    /// for every agent without any provider having to know it.
    public func droppingRested(after limit: TimeInterval = 30 * 60) -> AsyncStream<[SessionCard]> {
        AsyncStream { continuation in
            let task = Task {
                var updates: Task<Void, Never>?
                for await cards in self {
                    // Waiting for its end keeps an outdated list from arriving after a newer one.
                    updates?.cancel()
                    await updates?.value
                    updates = Task {
                        var visible = cards.dropping(restedBefore: Date(timeIntervalSinceNow: -limit))
                        continuation.yield(visible)
                        // Sleeps until the next session expires, if there is any.
                        while let oldest = visible.filter({ !$0.phase.isActive }).map(\.updatedAt).min() {
                            let remaining = oldest.addingTimeInterval(limit).timeIntervalSinceNow
                            try? await Task.sleep(for: .seconds(Swift.max(remaining, 0)))
                            guard !Task.isCancelled else { return }
                            let left = visible.dropping(restedBefore: Date(timeIntervalSinceNow: -limit))
                            if left != visible { continuation.yield(left) }
                            visible = left
                        }
                    }
                }
                updates?.cancel()
                await updates?.value
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

private extension [SessionCard] {
    func dropping(restedBefore date: Date) -> [SessionCard] {
        filter { $0.phase.isActive || $0.updatedAt > date }
    }
}
