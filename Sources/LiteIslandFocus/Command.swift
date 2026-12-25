import Foundation

/// An external program with its literal arguments. Never involves a shell.
struct Command: Equatable, Sendable {
    var executable: String
    var arguments: [String]

    /// - Returns: Whether the program succeeded. One still running after `timeout` is killed.
    @concurrent
    func run(timeout: DispatchTimeInterval = .seconds(5)) async -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        return await withCheckedContinuation { continuation in
            process.terminationHandler = { process in
                let succeeded = process.terminationReason == .exit && process.terminationStatus == 0
                continuation.resume(returning: succeeded)
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                return continuation.resume(returning: false)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                // Unlike `terminate()`, which a program can ignore or answer with a normal exit.
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
    }
}

extension Command {
    /// Runs a script's `on run argv` handler.
    ///
    /// `StaticString` rules out interpolation at compile time, so dynamic values can only arrive
    /// through `arguments`. The `--` keeps values with a leading dash from being read as options.
    static func appleScript(_ source: StaticString, arguments: [String]) -> Command {
        Command(executable: "/usr/bin/osascript", arguments: ["-e", "\(source)", "--"] + arguments)
    }
}
