import XCTest
@testable import MeloRoamCore

final class WiFiTransferProtocolTests: XCTestCase {
    func testSupportedFormatsMatchSpecification() {
        let supported = ["a.opus", "a.OGG", "a.mp3", "b.AAC", "c.m4a", "d.alac", "e.FLAC", "f.wav", "g.aiff"]
        for file in supported {
            XCTAssertTrue(WiFiTransferFormat.isSupported(filename: file), "\(file) should be supported")
        }

        let unsupported = ["a.ape", "b.wma", "c.mp4", "d.txt", "noext", ".mp3", "track.exe"]
        for file in unsupported {
            XCTAssertFalse(WiFiTransferFormat.isSupported(filename: file), "\(file) should not be supported")
        }
    }

    func testFilenameSanitizationBlocksTraversalAndControlChars() {
        XCTAssertEqual(WiFiTransferFilename.sanitize("../../etc/passwd"), "passwd")
        XCTAssertEqual(WiFiTransferFilename.sanitize("C:\\Music\\Album\\01 Song.flac"), "01 Song.flac")
        XCTAssertEqual(WiFiTransferFilename.sanitize("...hidden.mp3"), "hidden.mp3")
        XCTAssertEqual(WiFiTransferFilename.sanitize("bad\0name\n.wav"), "badname.wav")
        XCTAssertEqual(WiFiTransferFilename.sanitize("   "), "track.bin")

        let longName = String(repeating: "a", count: 250) + ".flac"
        let sanitized = WiFiTransferFilename.sanitize(longName)
        XCTAssertLessThanOrEqual(sanitized.count, 180)
        XCTAssertTrue(sanitized.hasSuffix(".flac"))
    }

    func testDeviceParser() {
        let macSafari =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        XCTAssertEqual(WiFiTransferDeviceParser.deviceLabel(fromUserAgent: macSafari), "Mac · Safari")

        let winChrome =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
        XCTAssertEqual(WiFiTransferDeviceParser.deviceLabel(fromUserAgent: winChrome), "Windows PC · Chrome")

        let winEdge =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0.0.0 Safari/537.36 Edg/126.0.0.0"
        XCTAssertEqual(WiFiTransferDeviceParser.deviceLabel(fromUserAgent: winEdge), "Windows PC · Edge")

        XCTAssertEqual(WiFiTransferDeviceParser.deviceLabel(fromUserAgent: nil), "Computer")
    }

    func testHTTPRequestHeaderParsing() {
        let raw =
            "POST /api/upload?id=abc-1&filename=Blue%20Hour.flac HTTP/1.1\r\n"
            + "Host: 192.168.1.8:1234\r\n"
            + "X-Session-Token: tok123\r\n"
            + "Content-Length: 42000\r\n"
            + "\r\n"
            + "BODY"
        let data = Data(raw.utf8)
        guard case .parsed(let header) = WiFiTransferHTTPRequestHeader.parse(from: data) else {
            return XCTFail("Expected parsed header")
        }
        XCTAssertEqual(header.method, "POST")
        XCTAssertEqual(header.path, "/api/upload")
        XCTAssertEqual(header.queryItems["id"], "abc-1")
        XCTAssertEqual(header.queryItems["filename"], "Blue Hour.flac")
        XCTAssertEqual(header.headers["x-session-token"], "tok123")
        XCTAssertEqual(header.contentLength, 42000)
        XCTAssertEqual(String(data: data.subdata(in: header.bodyOffset..<data.count), encoding: .utf8), "BODY")
    }

    func testHTTPRequestHeaderIncompleteAndOversized() {
        let partial = Data("GET / HTTP/1.1\r\nHost: localhost\r\n".utf8)
        XCTAssertEqual(WiFiTransferHTTPRequestHeader.parse(from: partial), .incomplete)

        let huge = Data(repeating: 0x41, count: WiFiTransferHTTPRequestHeader.maxHeaderBytes + 10)
        XCTAssertEqual(WiFiTransferHTTPRequestHeader.parse(from: huge), .headerTooLarge)
    }

    func testSessionGateAuthorizationAndIsolation() {
        var gate = WiFiTransferSessionGate()
        let pending = gate.requestSession(
            clientIP: "192.168.1.100", deviceName: "Mac · Safari", id: "s1", token: "secret")
        XCTAssertEqual(pending.status, .pending)
        XCTAssertFalse(gate.isAuthorized(token: "secret", clientIP: "192.168.1.100"))

        let approved = gate.approve(sessionID: "s1")
        XCTAssertEqual(approved?.status, .approved)
        XCTAssertTrue(gate.isAuthorized(token: "secret", clientIP: "192.168.1.100"))
        XCTAssertFalse(gate.isAuthorized(token: "wrong", clientIP: "192.168.1.100"))
        XCTAssertFalse(gate.isAuthorized(token: "secret", clientIP: "192.168.1.200"))

        // Another client cannot hijack an active approved session.
        let intruder = gate.requestSession(clientIP: "192.168.1.200", deviceName: "Other PC", id: "s2", token: "t2")
        XCTAssertEqual(intruder.status, .declined)
        XCTAssertTrue(gate.isAuthorized(token: "secret", clientIP: "192.168.1.100"))

        gate.reset()
        XCTAssertFalse(gate.isAuthorized(token: "secret", clientIP: "192.168.1.100"))
    }

    func testOverallProgressCalculation() {
        let items = [
            WiFiTransferProgressMath.ItemSnapshot(
                totalBytes: 1000, receivedBytes: 1000, isTerminal: true, isImported: true),
            WiFiTransferProgressMath.ItemSnapshot(
                totalBytes: 1000, receivedBytes: 500, isTerminal: false, isImported: false),
            WiFiTransferProgressMath.ItemSnapshot(
                totalBytes: 2000, receivedBytes: 0, isTerminal: false, isImported: false),
        ]
        XCTAssertEqual(WiFiTransferProgressMath.overallProgress(for: items), 1500.0 / 4000.0, accuracy: 0.0001)
    }
}
