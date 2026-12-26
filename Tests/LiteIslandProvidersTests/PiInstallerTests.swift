import Foundation
@testable import LiteIslandProviders
import Testing

@Suite("Pi installer")
final class PiInstallerTests {
    private let home = URL.temporaryDirectory.appending(path: "Lite Island's \"\(UUID())\"", directoryHint: .isDirectory)
    private var folder: URL { home.appending(path: ".pi/agent/extensions/pi-liteisland") }
    private var file: URL { folder.appending(path: "index.ts") }
    private var installer: PiInstaller { PiInstaller(home: home) }

    init() throws {
        try add("Theirs", to: home.appending(path: ".pi/agent/extensions/pi-codeisland/index.ts"))
    }

    deinit { try? FileManager.default.removeItem(at: home) }

    /// Every file and folder, with the content of files and the target of links.
    private func contents() throws -> [String: String] {
        let root = home.path(percentEncoded: false)
        return try Dictionary(uniqueKeysWithValues: FileManager.default.subpathsOfDirectory(atPath: root).map { path in
            let link = try? FileManager.default.destinationOfSymbolicLink(atPath: root + path)
            return (path, link ?? (try? String(contentsOfFile: root + path, encoding: .utf8)) ?? "folder")
        })
    }

    @Test("disconnecting leaves everything else alone")
    func roundTrip() throws {
        let before = try contents()
        #expect(installer.isAgentPresent && !installer.isInstalled)
        try installer.install()
        #expect(installer.isInstalled)
        try installer.uninstall()
        #expect(!installer.isInstalled)
        #expect(try contents() == before)
    }

    @Test("without Pi there is nothing to connect to")
    func absent() {
        #expect(!PiInstaller(home: home.appending(path: "elsewhere")).isAgentPresent)
    }

    @Test("an older version is recognized and replaced")
    func update() throws {
        try add(PiExtension.header + ", older version", to: file)
        #expect(installer.isInstalled)
        try installer.install()
        #expect(try String(contentsOf: file, encoding: .utf8) == PiExtension.source)
    }

    @Test("someone else's extension of the same name is left alone")
    func foreignExtension() throws {
        try add("Mine", to: file)
        #expect(!installer.isInstalled)
        #expect(throws: (any Error).self) { try installer.install() }
        try installer.uninstall()
        #expect(try String(contentsOf: file, encoding: .utf8) == "Mine")
    }
}
