import Testing
@testable import CameraWacthCore

@Suite("OBS WebSocket v5 client")
struct OBSClientTests {
    @Test func authenticationMatchesOfficialProtocolSample() {
        // Values from obs-websocket's "Creating an authentication string" example.
        let auth = OBSWebSocketClient.authenticationString(
            password: "supersecretpassword",
            salt: "lM1GncleQOaCu9lT1yeUZhFYnqhsLLP1G5lAGo3ixaI=",
            challenge: "+IxH4CnCiqpX1rM9scsNynZzbOe4KhDeYcTNS3PDaeY="
        )
        #expect(auth == "1Ct943GAT+6YQUUX47Ia/ncufilbe6+oD6lY+5kaCu4=")
    }

    @Test func authenticationIsDeterministicAndPasswordSensitive() {
        let first = OBSWebSocketClient.authenticationString(password: "a", salt: "salt", challenge: "challenge")
        let second = OBSWebSocketClient.authenticationString(password: "a", salt: "salt", challenge: "challenge")
        let wrong = OBSWebSocketClient.authenticationString(password: "b", salt: "salt", challenge: "challenge")
        #expect(first == second)
        #expect(first != wrong)
        #expect(first.count == 44)
    }

    @Test func invalidHostOrPortIsRejectedBeforeNetworkIO() {
        do {
            _ = try OBSWebSocketClient(host: "127.0.0.1", port: 0)
            Issue.record("Expected invalidHost")
        } catch let error as OBSError {
            guard case .invalidHost = error else {
                Issue.record("Unexpected error \(error)")
                return
            }
        } catch {
            Issue.record("Unexpected error \(error)")
        }
        do {
            _ = try OBSWebSocketClient(host: "   ", port: 4455)
            Issue.record("Expected invalidHost for empty host")
        } catch let error as OBSError {
            guard case .invalidHost = error else {
                Issue.record("Unexpected error \(error)")
                return
            }
        } catch {
            Issue.record("Unexpected error \(error)")
        }
    }

    @Test func statusSummaryMakesReadOnlyStateExplicit() {
        let status = OBSStatus(
            obsVersion: "31.0.0",
            websocketVersion: "5.5.0",
            rpcVersion: 1,
            isRecording: true,
            isStreaming: false,
            recordTimecode: "00:12:34.567"
        )
        #expect(status.summary.contains("OBS 31.0.0"))
        #expect(status.summary.contains("录制中"))
        #expect(status.summary.contains("未直播"))
    }
}
