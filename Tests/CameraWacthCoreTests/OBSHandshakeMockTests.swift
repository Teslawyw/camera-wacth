import Foundation
import Testing
@testable import CameraWacthCore

@Suite("OBS WebSocket v5 local handshake", .serialized)
struct OBSHandshakeMockTests {
    private func scriptURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // CameraWacthCoreTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // repo
            .appendingPathComponent("scripts/qa/obs_mock_server.py")
    }

    @Test func fullAuthenticatedReadOnlyHandshakeAgainstLoopbackMock() async throws {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/python3") else { return }
        let portFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("cw-obs-mock-\(UUID().uuidString).port")
        defer { try? FileManager.default.removeItem(at: portFile) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [scriptURL().path, portFile.path, "supersecretpassword"]
        process.standardError = Pipe()
        process.standardOutput = Pipe()
        try process.run()
        defer {
            if process.isRunning { process.terminate() }
        }

        let deadline = Date().addingTimeInterval(4)
        while !FileManager.default.fileExists(atPath: portFile.path), Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let portText = try String(contentsOf: portFile, encoding: .utf8)
        let port = try #require(Int(portText.trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(port > 0)

        let client = try OBSWebSocketClient(
            host: "127.0.0.1",
            port: port,
            password: "supersecretpassword",
            timeoutSeconds: 5
        )
        let status = try await client.fetchStatus()
        #expect(status.obsVersion == "31.0.0")
        #expect(status.websocketVersion == "5.5.0")
        #expect(status.rpcVersion == 1)
        #expect(status.isRecording == true)
        #expect(status.isStreaming == false)
        #expect(status.recordTimecode == "00:00:12.000")

        process.terminate()
        process.waitUntilExit()
        if let errPipe = process.standardError as? Pipe {
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            if !data.isEmpty {
                let text = String(data: data, encoding: .utf8) ?? ""
                Issue.record("OBS mock stderr: \(text)")
            }
        }
    }
}
