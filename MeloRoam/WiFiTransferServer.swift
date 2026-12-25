import Darwin
import Foundation
import Network
import MeloRoamCore

enum WiFiTransferServerFailure: Equatable, Sendable {
    case noWiFi
    case localNetworkDenied
    case portsUnavailable
    case networkInterrupted
    case startFailed(String)
}

struct WiFiTransferBatchItemInput: Decodable, Sendable {
    let id: String
    let name: String
    let size: Int64
    let supported: Bool
}

struct WiFiTransferQuotaSnapshot: Sendable {
    let isPro: Bool
    let remainingSlots: Int?
    let maxFreeTracks: Int
}

struct WiFiTransferUploadOutcome: Sendable {
    let httpStatus: Int
    let statusCode: String
    let message: String
    let remainingSlots: Int?
}

@MainActor
protocol WiFiTransferServerDelegate: AnyObject {
    func currentLanguageForWebPage() -> AppLanguage
    func currentQuotaSnapshot() -> WiFiTransferQuotaSnapshot
    func serverDidStart(ip: String, port: UInt16)
    func serverDidFail(_ failure: WiFiTransferServerFailure)
    func handleSessionRequest(clientIP: String, deviceName: String) -> WiFiTransferSessionGate.Session
    func handleSessionStatus(sessionID: String) -> WiFiTransferSessionGate.Session?
    func isSessionAuthorized(token: String?, clientIP: String) -> Bool
    func handleBatchStart(items: [WiFiTransferBatchItemInput])
    func handleUploadProgress(itemID: String, receivedBytes: Int64, totalBytes: Int64)
    func handleUploadImporting(itemID: String)
    func handleUploadCompleted(
        itemID: String, tempFileURL: URL, placement: FolderPlacement?, fileSize: Int64
    ) async -> WiFiTransferUploadOutcome
    func handleUploadRejected(itemID: String, statusCode: String, message: String)
    func handleBatchComplete() async
}

/// Embedded temporary HTTP/1.1 server built on Apple's Network.framework with streaming disk writes.
final class WiFiTransferServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.hojun.meloroam.wifi-transfer-server")
    private var listener: NWListener?
    private var pathMonitor: NWPathMonitor?
    private var activeConnections: [ObjectIdentifier: NWConnection] = [:]
    private var isStopped = true
    private var portIndex = 0
    private var hasStarted = false

    weak var delegate: WiFiTransferServerDelegate?

    static let tempRootURL: URL = FileManager.default.temporaryDirectory
        .appendingPathComponent("WiFiTransfer", isDirectory: true)

    /// Minimum safety headroom (50 MB) required in addition to the incoming file size.
    private static let minimumStorageHeadroomBytes: Int64 = 50 * 1024 * 1024

    func start() {
        queue.async { [weak self] in
            self?.startOnQueue()
        }
    }

    func stop() {
        queue.async {
            self.stopOnQueue()
        }
    }

    private func startOnQueue() {
        stopOnQueue()
        isStopped = false
        hasStarted = false
        portIndex = 0

        guard let ip = Self.currentWiFiIPv4() else {
            notifyFailure(.noWiFi)
            return
        }

        try? FileManager.default.createDirectory(at: Self.tempRootURL, withIntermediateDirectories: true)
        startPathMonitor(expectedIP: ip)
        bindNextPort(ip: ip)
    }

    private func stopOnQueue() {
        isStopped = true
        hasStarted = false

        pathMonitor?.cancel()
        pathMonitor = nil

        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil

        for connection in activeConnections.values {
            connection.cancel()
        }
        activeConnections.removeAll()

        Self.cleanupTempDirectory()
    }

    static func cleanupTempDirectory() {
        try? FileManager.default.removeItem(at: tempRootURL)
    }

    private func startPathMonitor(expectedIP: String) {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self, weak monitor] path in
            guard let self, !self.isStopped, self.pathMonitor === monitor else { return }
            let currentIP = Self.currentWiFiIPv4()
            let lostNetwork = path.status != .satisfied || currentIP == nil || currentIP != expectedIP
            if lostNetwork && self.hasStarted {
                self.stopOnQueue()
                self.notifyFailure(.networkInterrupted)
            }
        }
        monitor.start(queue: queue)
        pathMonitor = monitor
    }

    private func bindNextPort(ip: String) {
        guard !isStopped else { return }
        guard portIndex < WiFiTransferPorts.candidates.count else {
            stopOnQueue()
            notifyFailure(.portsUnavailable)
            return
        }
        hasStarted = false
        let portNumber = WiFiTransferPorts.candidates[portIndex]
        portIndex += 1

        guard let nwPort = NWEndpoint.Port(rawValue: portNumber) else {
            bindNextPort(ip: ip)
            return
        }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true

        do {
            let newListener = try NWListener(using: params, on: nwPort)
            listener = newListener

            newListener.stateUpdateHandler = { [weak self] state in
                guard let self, !self.isStopped, self.listener === newListener else { return }
                switch state {
                case .ready:
                    guard Self.currentWiFiIPv4() == ip else {
                        self.stopOnQueue()
                        self.notifyFailure(.networkInterrupted)
                        return
                    }
                    guard !self.hasStarted else { return }
                    self.hasStarted = true
                    Task { @MainActor [weak self] in
                        self?.delegate?.serverDidStart(ip: ip, port: portNumber)
                    }
                case .waiting(let error):
                    if Self.isLocalNetworkDenied(error) {
                        self.stopOnQueue()
                        self.notifyFailure(.localNetworkDenied)
                    } else if Self.isAddressInUse(error) {
                        newListener.cancel()
                        self.bindNextPort(ip: ip)
                    } else if self.hasStarted {
                        self.stopOnQueue()
                        self.notifyFailure(.networkInterrupted)
                    }
                case .failed(let error):
                    if Self.isLocalNetworkDenied(error) {
                        self.stopOnQueue()
                        self.notifyFailure(.localNetworkDenied)
                    } else if Self.isAddressInUse(error) {
                        newListener.cancel()
                        self.bindNextPort(ip: ip)
                    } else {
                        self.stopOnQueue()
                        self.notifyFailure(.startFailed(error.localizedDescription))
                    }
                default:
                    break
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            newListener.start(queue: queue)
        } catch {
            bindNextPort(ip: ip)
        }
    }

    private func notifyFailure(_ failure: WiFiTransferServerFailure) {
        Task { @MainActor [weak self] in
            self?.delegate?.serverDidFail(failure)
        }
    }

    private static func isAddressInUse(_ error: NWError) -> Bool {
        if case .posix(let code) = error {
            return code == .EADDRINUSE
        }
        return false
    }

    private static func isLocalNetworkDenied(_ error: NWError) -> Bool {
        switch error {
        case .dns(let code):
            return code == -65570  // kDNSServiceErr_PolicyDenied
        case .posix(let code):
            return code == .EPERM || code == .EACCES
        default:
            return false
        }
    }

    // MARK: - Connection handling

    private func accept(_ connection: NWConnection) {
        guard !isStopped else {
            connection.cancel()
            return
        }
        let id = ObjectIdentifier(connection)
        activeConnections[id] = connection

        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.activeConnections.removeValue(forKey: id)
            default:
                break
            }
        }
        connection.start(queue: queue)
        receiveHeader(on: connection, buffer: Data())
    }

    private func close(_ connection: NWConnection) {
        activeConnections.removeValue(forKey: ObjectIdentifier(connection))
        connection.cancel()
    }

    private func receiveHeader(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, isComplete, error in
            guard let self, !self.isStopped else {
                connection.cancel()
                return
            }
            if error != nil {
                self.close(connection)
                return
            }
            var accumulated = buffer
            if let data, !data.isEmpty {
                accumulated.append(data)
            }
            switch WiFiTransferHTTPRequestHeader.parse(from: accumulated) {
            case .incomplete:
                if isComplete {
                    self.close(connection)
                } else {
                    self.receiveHeader(on: connection, buffer: accumulated)
                }
            case .headerTooLarge:
                self.sendPlainResponse(
                    on: connection, status: 431, reason: "Request Header Fields Too Large", body: "Header too large")
            case .invalid:
                self.sendPlainResponse(on: connection, status: 400, reason: "Bad Request", body: "Invalid request")
            case .parsed(let header):
                let bodyPrefix = accumulated.subdata(in: header.bodyOffset..<accumulated.count)
                self.route(header: header, bodyPrefix: bodyPrefix, on: connection)
            }
        }
    }

    private func route(header: WiFiTransferHTTPRequestHeader, bodyPrefix: Data, on connection: NWConnection) {
        let clientIP = Self.extractClientIP(from: connection.endpoint)

        switch (header.method, header.path) {
        case ("GET", "/"), ("GET", "/index.html"):
            Task { @MainActor [weak self] in
                guard let server = self else {
                    connection.cancel()
                    return
                }
                guard let delegate = server.delegate else {
                    server.queue.async { server.close(connection) }
                    return
                }
                let html = WiFiTransferWebPage.render(language: delegate.currentLanguageForWebPage())
                server.queue.async {
                    server.sendResponse(
                        on: connection,
                        status: 200,
                        reason: "OK",
                        contentType: "text/html; charset=utf-8",
                        body: html
                    )
                }
            }

        case ("POST", "/api/session/request"):
            let deviceName = WiFiTransferDeviceParser.deviceLabel(fromUserAgent: header.headers["user-agent"])
            Task { @MainActor [weak self] in
                guard let server = self else {
                    connection.cancel()
                    return
                }
                guard let delegate = server.delegate else {
                    server.queue.async { server.close(connection) }
                    return
                }
                let session = delegate.handleSessionRequest(clientIP: clientIP, deviceName: deviceName)
                let quota = delegate.currentQuotaSnapshot()
                var payload: [String: Any] = [
                    "sessionId": session.id,
                    "status": session.status.rawValue,
                    "isPro": quota.isPro,
                    "maxFreeTracks": quota.maxFreeTracks,
                ]
                if session.status == .approved {
                    payload["token"] = session.token
                }
                if let remaining = quota.remainingSlots {
                    payload["remainingSlots"] = remaining
                }
                let body = Self.encodeJSON(payload)
                server.queue.async {
                    server.sendJSONDataResponse(on: connection, status: 200, reason: "OK", body: body)
                }
            }

        case ("GET", "/api/session/status"):
            let sessionID = header.queryItems["id"] ?? ""
            Task { @MainActor [weak self] in
                guard let server = self else {
                    connection.cancel()
                    return
                }
                guard let delegate = server.delegate else {
                    server.queue.async { server.close(connection) }
                    return
                }
                guard let session = delegate.handleSessionStatus(sessionID: sessionID) else {
                    let body = Self.encodeJSON(["status": "declined"])
                    server.queue.async {
                        server.sendJSONDataResponse(on: connection, status: 404, reason: "Not Found", body: body)
                    }
                    return
                }
                let quota = delegate.currentQuotaSnapshot()
                var payload: [String: Any] = [
                    "sessionId": session.id,
                    "status": session.status.rawValue,
                    "isPro": quota.isPro,
                    "maxFreeTracks": quota.maxFreeTracks,
                ]
                if session.status == .approved {
                    payload["token"] = session.token
                }
                if let remaining = quota.remainingSlots {
                    payload["remainingSlots"] = remaining
                }
                let body = Self.encodeJSON(payload)
                server.queue.async {
                    server.sendJSONDataResponse(on: connection, status: 200, reason: "OK", body: body)
                }
            }

        case ("POST", "/api/batch/start"):
            let token = header.headers["x-session-token"]
            let maxBody: Int64 = 256 * 1024
            if header.contentLength > maxBody {
                sendJSONResponse(on: connection, status: 413, reason: "Payload Too Large", object: ["ok": false])
                return
            }
            receiveSmallBody(
                on: connection, expectedLength: Int(header.contentLength), initial: bodyPrefix
            ) { [weak self] body in
                guard let server = self else { return }
                Task { @MainActor in
                    guard let delegate = server.delegate else {
                        server.queue.async { server.close(connection) }
                        return
                    }
                    guard delegate.isSessionAuthorized(token: token, clientIP: clientIP) else {
                        let resp = Self.encodeJSON(["status": "unauthorized"])
                        server.queue.async {
                            server.sendJSONDataResponse(on: connection, status: 403, reason: "Forbidden", body: resp)
                        }
                        return
                    }
                    struct BatchPayload: Decodable { let items: [WiFiTransferBatchItemInput] }
                    if let decoded = try? JSONDecoder().decode(BatchPayload.self, from: body) {
                        delegate.handleBatchStart(items: decoded.items)
                    }
                    let quota = delegate.currentQuotaSnapshot()
                    var payload: [String: Any] = ["ok": true, "isPro": quota.isPro]
                    payload["remainingSlots"] = quota.remainingSlots
                    let resp = Self.encodeJSON(payload)
                    server.queue.async {
                        server.sendJSONDataResponse(on: connection, status: 200, reason: "OK", body: resp)
                    }
                }
            }

        case ("POST", "/api/batch/complete"):
            let token = header.headers["x-session-token"]
            Task { @MainActor [weak self] in
                guard let server = self else {
                    connection.cancel()
                    return
                }
                guard let delegate = server.delegate else {
                    server.queue.async { server.close(connection) }
                    return
                }
                guard delegate.isSessionAuthorized(token: token, clientIP: clientIP) else {
                    let resp = Self.encodeJSON(["status": "unauthorized"])
                    server.queue.async {
                        server.sendJSONDataResponse(on: connection, status: 403, reason: "Forbidden", body: resp)
                    }
                    return
                }
                await delegate.handleBatchComplete()
                let resp = Self.encodeJSON(["ok": true])
                server.queue.async {
                    server.sendJSONDataResponse(on: connection, status: 200, reason: "OK", body: resp)
                }
            }

        case ("POST", "/api/upload"):
            handleUploadRequest(header: header, bodyPrefix: bodyPrefix, clientIP: clientIP, on: connection)

        default:
            sendPlainResponse(on: connection, status: 404, reason: "Not Found", body: "Not Found")
        }
    }

    private func receiveSmallBody(
        on connection: NWConnection,
        expectedLength: Int,
        initial: Data,
        completion: @escaping @Sendable (Data) -> Void
    ) {
        if initial.count >= expectedLength {
            completion(initial.prefix(expectedLength))
            return
        }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, !self.isStopped else {
                connection.cancel()
                return
            }
            if error != nil {
                self.close(connection)
                return
            }
            var buffer = initial
            if let data, !data.isEmpty {
                buffer.append(data)
            }
            if buffer.count >= expectedLength || isComplete {
                completion(buffer.prefix(expectedLength))
            } else {
                self.receiveSmallBody(
                    on: connection, expectedLength: expectedLength, initial: buffer, completion: completion)
            }
        }
    }

    // MARK: - Streaming upload

    private func handleUploadRequest(
        header: WiFiTransferHTTPRequestHeader,
        bodyPrefix: Data,
        clientIP: String,
        on connection: NWConnection
    ) {
        let token = header.headers["x-session-token"] ?? header.queryItems["token"]
        let itemID = header.queryItems["id"] ?? UUID().uuidString
        let rawFilename = header.queryItems["filename"] ?? header.headers["x-filename"] ?? "track"
        let sanitizedFilename = WiFiTransferFilename.sanitize(rawFilename)
        let contentLength = header.contentLength

        Task { @MainActor [weak self] in
            guard let server = self else {
                connection.cancel()
                return
            }
            guard let delegate = server.delegate else {
                server.queue.async { server.close(connection) }
                return
            }

            // 1. Authorization gate.
            guard delegate.isSessionAuthorized(token: token, clientIP: clientIP) else {
                let body = Self.encodeJSON(["status": "unauthorized", "message": "Authorization required"])
                server.queue.async {
                    server.sendJSONDataResponse(on: connection, status: 403, reason: "Forbidden", body: body)
                }
                return
            }

            let directory = header.queryItems["folder"]
            let placement = directory.flatMap(FolderPlacement.init(wiFiDirectory:))
            if directory != nil && placement == nil {
                delegate.handleUploadRejected(itemID: itemID, statusCode: "failed", message: "Invalid folder path")
                server.queue.async {
                    server.sendJSONResponse(
                        on: connection, status: 400, reason: "Bad Request",
                        object: ["status": "failed", "message": "Invalid folder path"])
                }
                return
            }

            let quota = delegate.currentQuotaSnapshot()

            // 2. Format validation.
            guard WiFiTransferFormat.isSupported(filename: sanitizedFilename) else {
                delegate.handleUploadRejected(itemID: itemID, statusCode: "unsupported", message: "Unsupported format")
                let body = Self.encodeJSON(["status": "unsupported", "message": "Unsupported format"])
                server.queue.async {
                    server.sendJSONDataResponse(
                        on: connection, status: 415, reason: "Unsupported Media Type", body: body)
                }
                return
            }

            // 3. Free / Pro track quota check before streaming.
            if let remaining = quota.remainingSlots, remaining <= 0 {
                delegate.handleUploadRejected(
                    itemID: itemID, statusCode: "quota_reached", message: "Free library limit reached")
                let body = Self.encodeJSON([
                    "status": "quota_reached",
                    "message": "Free library limit reached",
                    "remainingSlots": 0,
                ])
                server.queue.async {
                    server.sendJSONDataResponse(on: connection, status: 402, reason: "Payment Required", body: body)
                }
                return
            }

            // 4. Available storage check before streaming.
            if let available = Self.availableStorageBytes(),
                available < contentLength + Self.minimumStorageHeadroomBytes
            {
                delegate.handleUploadRejected(
                    itemID: itemID, statusCode: "storage_full", message: "Not enough storage on iPhone")
                let body = Self.encodeJSON(["status": "storage_full", "message": "Not enough storage on iPhone"])
                server.queue.async {
                    server.sendJSONDataResponse(
                        on: connection, status: 507, reason: "Insufficient Storage", body: body)
                }
                return
            }

            // 5. Begin streaming body directly to a temp file.
            server.queue.async {
                server.beginStreamingUpload(
                    itemID: itemID,
                    sanitizedFilename: sanitizedFilename,
                    placement: placement,
                    expectedLength: contentLength,
                    bodyPrefix: bodyPrefix,
                    on: connection
                )
            }
        }
    }

    private func beginStreamingUpload(
        itemID: String,
        sanitizedFilename: String,
        placement: FolderPlacement?,
        expectedLength: Int64,
        bodyPrefix: Data,
        on connection: NWConnection
    ) {
        let itemDir = Self.tempRootURL.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let tempFileURL = itemDir.appendingPathComponent(sanitizedFilename)

        do {
            try FileManager.default.createDirectory(at: itemDir, withIntermediateDirectories: true)
            guard FileManager.default.createFile(atPath: tempFileURL.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            let handle = try FileHandle(forWritingTo: tempFileURL)

            var received: Int64 = 0
            if !bodyPrefix.isEmpty {
                let sliceLength = Int(min(Int64(bodyPrefix.count), expectedLength))
                if sliceLength > 0 {
                    try handle.write(contentsOf: bodyPrefix.prefix(sliceLength))
                    received += Int64(sliceLength)
                }
            }

            streamNextChunk(
                itemID: itemID,
                placement: placement,
                tempDir: itemDir,
                tempFileURL: tempFileURL,
                handle: handle,
                received: received,
                expectedLength: expectedLength,
                lastProgressReport: Date.distantPast,
                on: connection
            )
        } catch {
            try? FileManager.default.removeItem(at: itemDir)
            let isNoSpace = Self.isOutOfSpaceError(error)
            let statusCode = isNoSpace ? "storage_full" : "failed"
            let httpStatus = isNoSpace ? 507 : 500
            Task { @MainActor [weak self] in
                self?.delegate?.handleUploadRejected(
                    itemID: itemID, statusCode: statusCode, message: error.localizedDescription)
            }
            sendJSONResponse(
                on: connection,
                status: httpStatus,
                reason: isNoSpace ? "Insufficient Storage" : "Internal Server Error",
                object: ["status": statusCode, "message": error.localizedDescription])
        }
    }

    private func streamNextChunk(
        itemID: String,
        placement: FolderPlacement?,
        tempDir: URL,
        tempFileURL: URL,
        handle: FileHandle,
        received: Int64,
        expectedLength: Int64,
        lastProgressReport: Date,
        on connection: NWConnection
    ) {
        if received >= expectedLength {
            do {
                try handle.close()
            } catch {}
            Task { @MainActor [weak self] in
                guard let server = self else {
                    try? FileManager.default.removeItem(at: tempDir)
                    connection.cancel()
                    return
                }
                guard let delegate = server.delegate else {
                    try? FileManager.default.removeItem(at: tempDir)
                    server.queue.async { server.close(connection) }
                    return
                }
                delegate.handleUploadProgress(itemID: itemID, receivedBytes: expectedLength, totalBytes: expectedLength)
                delegate.handleUploadImporting(itemID: itemID)
                let outcome = await delegate.handleUploadCompleted(
                    itemID: itemID,
                    tempFileURL: tempFileURL,
                    placement: placement,
                    fileSize: expectedLength
                )
                try? FileManager.default.removeItem(at: tempDir)
                var payload: [String: Any] = [
                    "status": outcome.statusCode,
                    "message": outcome.message,
                ]
                if let remaining = outcome.remainingSlots {
                    payload["remainingSlots"] = remaining
                }
                let body = Self.encodeJSON(payload)
                server.queue.async {
                    server.sendJSONDataResponse(
                        on: connection, status: outcome.httpStatus, reason: "OK", body: body)
                }
            }
            return
        }

        let remaining = expectedLength - received
        let chunkLimit = Int(min(65536, remaining))
        connection.receive(minimumIncompleteLength: 1, maximumLength: chunkLimit) {
            [weak self] data, _, isComplete, error in
            guard let self, !self.isStopped else {
                try? handle.close()
                try? FileManager.default.removeItem(at: tempDir)
                connection.cancel()
                return
            }
            if let error {
                try? handle.close()
                try? FileManager.default.removeItem(at: tempDir)
                Task { @MainActor [weak self] in
                    self?.delegate?.handleUploadRejected(
                        itemID: itemID, statusCode: "failed", message: error.localizedDescription)
                }
                self.close(connection)
                return
            }

            var updatedReceived = received
            if let data, !data.isEmpty {
                do {
                    try handle.write(contentsOf: data)
                    updatedReceived += Int64(data.count)
                } catch {
                    try? handle.close()
                    try? FileManager.default.removeItem(at: tempDir)
                    let isNoSpace = Self.isOutOfSpaceError(error)
                    let statusCode = isNoSpace ? "storage_full" : "failed"
                    Task { @MainActor [weak self] in
                        self?.delegate?.handleUploadRejected(
                            itemID: itemID, statusCode: statusCode, message: error.localizedDescription)
                    }
                    self.sendJSONResponse(
                        on: connection,
                        status: isNoSpace ? 507 : 500,
                        reason: isNoSpace ? "Insufficient Storage" : "Internal Server Error",
                        object: ["status": statusCode, "message": error.localizedDescription])
                    return
                }
            }

            var nextReport = lastProgressReport
            let now = Date()
            if now.timeIntervalSince(lastProgressReport) >= 0.08 || updatedReceived >= expectedLength {
                nextReport = now
                let snapshotReceived = updatedReceived
                Task { @MainActor [weak self] in
                    self?.delegate?.handleUploadProgress(
                        itemID: itemID, receivedBytes: snapshotReceived, totalBytes: expectedLength)
                }
            }

            if isComplete && updatedReceived < expectedLength {
                try? handle.close()
                try? FileManager.default.removeItem(at: tempDir)
                Task { @MainActor [weak self] in
                    self?.delegate?.handleUploadRejected(
                        itemID: itemID, statusCode: "failed", message: "Connection interrupted")
                }
                self.close(connection)
                return
            }

            self.streamNextChunk(
                itemID: itemID,
                placement: placement,
                tempDir: tempDir,
                tempFileURL: tempFileURL,
                handle: handle,
                received: updatedReceived,
                expectedLength: expectedLength,
                lastProgressReport: nextReport,
                on: connection
            )
        }
    }

    // MARK: - HTTP responses

    private static func encodeJSON(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [])) ?? Data("{}".utf8)
    }

    private func sendJSONResponse(on connection: NWConnection, status: Int, reason: String, object: [String: Any]) {
        sendJSONDataResponse(on: connection, status: status, reason: reason, body: Self.encodeJSON(object))
    }

    private func sendJSONDataResponse(on connection: NWConnection, status: Int, reason: String, body: Data) {
        sendResponse(
            on: connection, status: status, reason: reason, contentType: "application/json; charset=utf-8", body: body)
    }

    private func sendPlainResponse(on connection: NWConnection, status: Int, reason: String, body: String) {
        sendResponse(
            on: connection, status: status, reason: reason, contentType: "text/plain; charset=utf-8",
            body: Data(body.utf8))
    }

    private func sendResponse(
        on connection: NWConnection, status: Int, reason: String, contentType: String, body: Data
    ) {
        let head =
            "HTTP/1.1 \(status) \(reason)\r\n"
            + "Content-Type: \(contentType)\r\n"
            + "Content-Length: \(body.count)\r\n"
            + "Cache-Control: no-store\r\n"
            + "Connection: close\r\n"
            + "\r\n"
        var payload = Data(head.utf8)
        payload.append(body)
        connection.send(
            content: payload,
            completion: .contentProcessed { [weak self] _ in
                self?.close(connection)
            })
    }

    // MARK: - Network & storage helpers

    private static func extractClientIP(from endpoint: NWEndpoint) -> String {
        switch endpoint {
        case .hostPort(let host, _):
            var text = "\(host)"
            if let percent = text.firstIndex(of: "%") {
                text = String(text[..<percent])
            }
            if text.hasPrefix("::ffff:") {
                text = String(text.dropFirst("::ffff:".count))
            }
            return text
        default:
            return "unknown"
        }
    }

    private static func availableStorageBytes() -> Int64? {
        let values = try? LibraryLocations.music.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    private static func isOutOfSpaceError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileWriteOutOfSpaceError {
            return true
        }
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(ENOSPC) {
            return true
        }
        return false
    }

    /// Returns the active Wi-Fi LAN IPv4 address (`en0` preferred).
    static func currentWiFiIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var preferred: String?
        var fallback: String?

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let interface = current.pointee
            let flags = Int32(interface.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp, !isLoopback, let addr = interface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let result = getnameinfo(
                    addr,
                    socklen_t(addr.pointee.sa_len),
                    &hostname,
                    socklen_t(hostname.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                if result == 0 {
                    let bytes = hostname.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                    let ip = String(decoding: bytes, as: UTF8.self)
                    if !ip.hasPrefix("169.254.") {
                        if name == "en0" {
                            preferred = ip
                            break
                        } else if name.hasPrefix("en"), fallback == nil {
                            fallback = ip
                        }
                    }
                }
            }
            ptr = interface.ifa_next
        }
        return preferred ?? fallback
    }
}
