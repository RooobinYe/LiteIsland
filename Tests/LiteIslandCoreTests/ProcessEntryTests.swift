import Foundation
import LiteIslandCore
import Testing

@Suite("Process lookup")
struct ProcessEntryTests {
    @Test("finds a process by its PID and its name, with the way up to launchd")
    func lookup() throws {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sleep")
        process.arguments = ["60"]
        try process.run()
        defer { process.terminate() }

        let entry = try #require(ProcessEntry(pid: process.processIdentifier))
        #expect(entry.name == "sleep" && entry.parentPID == getpid())
        #expect(ProcessEntry.all(named: "sleep").contains(entry))
        #expect(!ProcessEntry.all(named: "sleepy").contains(entry))
        let ancestors = ProcessEntry.ancestors(of: entry.pid)
        #expect(ancestors.first?.pid == getpid() && ancestors.last?.parentPID == 1)
    }

    @Test("an unknown PID has no entry")
    func unknown() {
        #expect(ProcessEntry(pid: 99_999_999) == nil)
        #expect(ProcessEntry.ancestors(of: 99_999_999).isEmpty)
    }
}
