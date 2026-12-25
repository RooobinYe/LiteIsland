import Foundation

/// Commands for the tmux server that owns a pane.
struct Tmux {
    /// A terminal that shows a tmux session.
    struct Client: Equatable {
        var tty: String
        var pid: Int32
    }

    /// Apps are launched without the shell's `PATH`.
    static let installedExecutable = [
        "/opt/homebrew/bin/tmux",
        "/usr/local/bin/tmux",
        "/opt/local/bin/tmux",
        "/run/current-system/sw/bin/tmux",
        NSHomeDirectory() + "/.nix-profile/bin/tmux",
    ].first(where: FileManager.default.isExecutableFile(atPath:))

    var executable: String
    /// `nil` for the default server.
    var socket: String?

    /// Makes `pane` the current one of its session, then lists what `client(from:)` needs.
    func selectPane(_ pane: String) -> Command {
        command([
            "select-window", "-t", pane, ";",
            "select-pane", "-t", pane, ";",
            "display-message", "-p", "-t", pane, "#{session_id}", ";",
            "list-clients", "-F", "#{session_id} #{client_activity} #{client_pid} #{client_tty}",
        ])
    }

    /// The client to jump to: preferably one that already shows the pane's session, otherwise
    /// any, and of several the one used last. `nil` if the server has no clients.
    static func client(from output: String) -> Client? {
        let lines = output.split(separator: "\n")
        guard let session = lines.first else { return nil }
        return lines.dropFirst()
            .compactMap { line -> (rank: (Int, Int), client: Client)? in
                let fields = line.split(separator: " ", maxSplits: 3)
                guard fields.count == 4, let activity = Int(fields[1]), let pid = Int32(fields[2])
                else { return nil }
                return ((fields[0] == session ? 1 : 0, activity), Client(tty: String(fields[3]), pid: pid))
            }
            .max { $0.rank < $1.rank }?
            .client
    }

    /// Makes `client` show the session of `pane`.
    func show(_ pane: String, in client: Client) -> Command {
        command(["switch-client", "-c", client.tty, "-t", pane])
    }

    private func command(_ arguments: [String]) -> Command {
        Command(executable: executable, arguments: (socket.map { ["-S", $0] } ?? []) + arguments)
    }
}
