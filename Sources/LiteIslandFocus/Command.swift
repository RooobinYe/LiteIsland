import Foundation

/// An external program with its literal arguments. Never involves a shell.
struct Command: Equatable, Sendable {
    var executable: String
    var arguments: [String]

    /// - Returns: The standard output, or `nil` if the program failed or was still running after
    ///   `timeout`. The output must fit into a pipe's buffer (64 KB).
    @concurrent
    func run(timeout: DispatchTimeInterval = .seconds(5)) async -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        return await withCheckedContinuation { continuation in
            process.terminationHandler = { process in
                guard process.terminationReason == .exit, process.terminationStatus == 0 else {
                    return continuation.resume(returning: nil)
                }
                let data = try? output.fileHandleForReading.readToEnd()
                continuation.resume(returning: String(decoding: data ?? Data(), as: UTF8.self))
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                return continuation.resume(returning: nil)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if process.isRunning { process.terminate() }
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
