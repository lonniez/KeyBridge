import Foundation
import Network

/// 服务端事件回调（用于通知 Mac 菜单栏 UI）
public struct ServerCallbacks: Sendable {
    public var onServerStateChanged: @Sendable (Bool, UInt16?, String?) -> Void
    public var onClientsChanged: @Sendable ([ConnectedDeviceInfo]) -> Void
    public var onInputEvent: @Sendable (InputEventRecord) -> Void

    public init(
        onServerStateChanged: @escaping @Sendable (Bool, UInt16?, String?) -> Void = { _, _, _ in },
        onClientsChanged: @escaping @Sendable ([ConnectedDeviceInfo]) -> Void = { _ in },
        onInputEvent: @escaping @Sendable (InputEventRecord) -> Void = { _ in }
    ) {
        self.onServerStateChanged = onServerStateChanged
        self.onClientsChanged = onClientsChanged
        self.onInputEvent = onInputEvent
    }
}

public struct ConnectedDeviceInfo: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let endpointDescription: String
    public let deviceName: String
    public let connectedAt: Date

    public init(id: UUID = UUID(), endpointDescription: String, deviceName: String, connectedAt: Date = Date()) {
        self.id = id
        self.endpointDescription = endpointDescription
        self.deviceName = deviceName
        self.connectedAt = connectedAt
    }
}

public struct InputEventRecord: Identifiable, Sendable {
    public let id = UUID()
    public let timestamp: Date
    public let summary: String
    public let previewText: String?
    public let characterCount: Int
    public let accepted: Bool

    public init(timestamp: Date = Date(), summary: String, previewText: String?, characterCount: Int, accepted: Bool) {
        self.timestamp = timestamp
        self.summary = summary
        self.previewText = previewText
        self.characterCount = characterCount
        self.accepted = accepted
    }
}

/// 单端口 HTTP + RFC 6455 WebSocket + Bonjour 局域网服务端
public final class LocalServer: @unchecked Sendable {
    private final class ClientSession {
        let id = UUID()
        let connection: NWConnection
        var isWebSocket = false
        var httpBuffer = Data()
        let wsDecoder = WebSocketFrameDecoder(requireMask: true)
        var deviceName: String
        let endpointDescription: String
        let connectedAt = Date()
        var lastActivity = Date()

        init(connection: NWConnection) {
            self.connection = connection
            self.endpointDescription = Self.describe(connection.endpoint)
            self.deviceName = "iPhone"
        }

        private static func describe(_ endpoint: NWEndpoint) -> String {
            switch endpoint {
            case .hostPort(let host, let port):
                return "\(host):\(port)"
            default:
                return "\(endpoint)"
            }
        }
    }

    private let queue = DispatchQueue(label: "com.iphonekeybridge.server", qos: .userInitiated)
    private let injector: TextInjector
    private var callbacks: ServerCallbacks

    private var listener: NWListener?
    private var sessions: [UUID: ClientSession] = [:]
    private var heartbeatTimer: DispatchSourceTimer?

    private var pairingToken: String
    private var acceptingInput: Bool
    private var injectionMode: InjectionMode
    private var accessibilityGranted: Bool
    private var activePort: UInt16?
    private let hostDisplayName: String
    private let webHTMLProvider: @Sendable () -> String
    private let touchIconProvider: @Sendable () -> Data?

    public init(
        injector: TextInjector,
        pairingToken: String,
        acceptingInput: Bool = true,
        injectionMode: InjectionMode = .direct,
        webHTMLProvider: @escaping @Sendable () -> String = { WebClientHTML.render() },
        touchIconProvider: @escaping @Sendable () -> Data? = { nil },
        callbacks: ServerCallbacks = ServerCallbacks()
    ) {
        self.injector = injector
        self.pairingToken = pairingToken
        self.acceptingInput = acceptingInput
        self.injectionMode = injectionMode
        self.accessibilityGranted = TextInjector.isAccessibilityTrusted(prompt: false)
        self.hostDisplayName = NetworkUtils.computerDisplayName()
        self.webHTMLProvider = webHTMLProvider
        self.touchIconProvider = touchIconProvider
        self.callbacks = callbacks
    }

    // MARK: - 生命周期与控制开关

    /// 启动局域网监听与 Bonjour 广播
    public func start(port: UInt16 = 18429, enableBonjour: Bool = true) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopSync(notify: false)

            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            parameters.includePeerToPeer = true

            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                self.callbacks.onServerStateChanged(false, nil, "无效端口 \(port)")
                return
            }

            do {
                let listener = try NWListener(using: parameters, on: nwPort)
                if enableBonjour {
                    listener.service = NWListener.Service(
                        name: self.hostDisplayName,
                        type: "_iphonekey._tcp",
                        domain: "local",
                        txtRecord: nil
                    )
                }

                listener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        let boundPort = listener.port?.rawValue ?? port
                        self.activePort = boundPort
                        self.startHeartbeatTimer()
                        self.callbacks.onServerStateChanged(true, boundPort, nil)
                    case .failed(let error):
                        self.stopSync(notify: false)
                        self.callbacks.onServerStateChanged(false, nil, "监听失败：\(error.localizedDescription)")
                    case .cancelled:
                        break
                    default:
                        break
                    }
                }

                listener.newConnectionHandler = { [weak self] connection in
                    self?.acceptConnection(connection)
                }

                self.listener = listener
                listener.start(queue: self.queue)
            } catch {
                self.callbacks.onServerStateChanged(false, nil, "无法创建服务：\(error.localizedDescription)")
            }
        }
    }

    /// 彻底关闭局域网服务（断开所有设备并释放端口）
    public func stop() {
        queue.async { [weak self] in
            self?.stopSync(notify: true)
        }
    }

    /// 切换「允许实时打字到 Mac」开关（不中断连接，实时同步状态给所有在线 iPhone）
    public func setAcceptingInput(_ enabled: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            self.acceptingInput = enabled
            self.broadcastStateSync()
        }
    }

    /// 切换文本注入模式
    public func setInjectionMode(_ mode: InjectionMode) {
        queue.async { [weak self] in
            guard let self else { return }
            self.injectionMode = mode
            self.broadcastStateSync()
        }
    }

    /// 更新辅助功能权限状态并推送给手机端
    public func updateAccessibilityStatus(_ granted: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.accessibilityGranted != granted {
                self.accessibilityGranted = granted
                self.broadcastStateSync()
            }
        }
    }

    /// 更换配对码并踢掉所有已连接的旧设备
    public func rotatePairingToken(_ newToken: String) {
        queue.async { [weak self] in
            guard let self else { return }
            self.pairingToken = newToken
            let closeFrame = WebSocketCodec.encodeClose(code: 4001, reason: "Pairing token rotated")
            for session in self.sessions.values {
                if session.isWebSocket {
                    session.connection.send(content: closeFrame, completion: .contentProcessed { _ in
                        session.connection.cancel()
                    })
                } else {
                    session.connection.cancel()
                }
            }
            self.sessions.removeAll()
            self.notifyClientsChangedSync()
        }
    }

    // MARK: - 内部停止与心跳

    private func stopSync(notify: Bool) {
        heartbeatTimer?.cancel()
        heartbeatTimer = nil

        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        activePort = nil

        let closeFrame = WebSocketCodec.encodeClose(code: 1001, reason: "Server stopped")
        for session in sessions.values {
            if session.isWebSocket {
                session.connection.send(content: closeFrame, completion: .contentProcessed { _ in
                    session.connection.cancel()
                })
            } else {
                session.connection.cancel()
            }
        }
        sessions.removeAll()
        notifyClientsChangedSync()

        if notify {
            callbacks.onServerStateChanged(false, nil, nil)
        }
    }

    private func startHeartbeatTimer() {
        heartbeatTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 20, repeating: 20)
        timer.setEventHandler { [weak self] in
            self?.sendHeartbeatsAndPruneSync()
        }
        timer.resume()
        heartbeatTimer = timer
    }

    private func sendHeartbeatsAndPruneSync() {
        let now = Date()
        let pingFrame = WebSocketCodec.encodePing(Data("hb".utf8))
        var staleIDs: [UUID] = []

        for (id, session) in sessions where session.isWebSocket {
            if now.timeIntervalSince(session.lastActivity) > 65 {
                staleIDs.append(id)
                continue
            }
            session.connection.send(content: pingFrame, completion: .contentProcessed { _ in })
        }

        for id in staleIDs {
            if let session = sessions.removeValue(forKey: id) {
                session.connection.cancel()
            }
        }
        if !staleIDs.isEmpty {
            notifyClientsChangedSync()
        }
    }

    // MARK: - 连接处理

    private func acceptConnection(_ connection: NWConnection) {
        let session = ClientSession(connection: connection)
        sessions[session.id] = session

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.receiveNextChunk(for: session)
            case .failed, .cancelled:
                self.removeSessionSync(session.id)
            default:
                break
            }
        }

        connection.start(queue: queue)
    }

    private func removeSessionSync(_ id: UUID) {
        guard let removed = sessions.removeValue(forKey: id) else { return }
        removed.connection.stateUpdateHandler = nil
        removed.connection.cancel()
        if removed.isWebSocket {
            notifyClientsChangedSync()
            broadcastStateSync()
        }
    }

    private func receiveNextChunk(for session: ClientSession) {
        session.connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                session.lastActivity = Date()
                self.handleIncomingData(data, for: session)
            }
            if isComplete || error != nil {
                self.removeSessionSync(session.id)
                return
            }
            // 若该会话未被关闭，继续读取
            if self.sessions[session.id] != nil {
                self.receiveNextChunk(for: session)
            }
        }
    }

    private func handleIncomingData(_ data: Data, for session: ClientSession) {
        if !session.isWebSocket {
            session.httpBuffer.append(data)
            if session.httpBuffer.count > 32 * 1024 {
                sendHTTPAndClose(session, status: "431 Request Header Fields Too Large", body: "Header too large")
                return
            }
            guard let (request, headerEndOffset) = WebSocketCodec.parseHTTPRequest(from: session.httpBuffer) else {
                return // 等待完整 HTTP 头
            }
            let leftover = session.httpBuffer.dropFirst(headerEndOffset)
            session.httpBuffer.removeAll(keepingCapacity: false)
            handleHTTPRequest(request, leftover: Data(leftover), for: session)
        } else {
            handleWebSocketBytes(data, for: session)
        }
    }

    // MARK: - HTTP 路由与 WebSocket 升级

    private func handleHTTPRequest(_ request: ParsedHTTPRequest, leftover: Data, for session: ClientSession) {
        if request.path == "/ws" && request.isWebSocketUpgrade {
            let candidateToken = request.queryItems["token"] ?? request.headers["x-bridge-token"] ?? ""
            guard WebSocketCodec.constantTimeEquals(candidateToken, pairingToken) else {
                sendHTTPAndClose(session, status: "401 Unauthorized", body: "Invalid pairing token")
                return
            }
            guard let wsKey = request.headers["sec-websocket-key"] else {
                sendHTTPAndClose(session, status: "400 Bad Request", body: "Missing Sec-WebSocket-Key")
                return
            }

            session.isWebSocket = true
            let response = WebSocketCodec.makeHandshakeResponse(for: wsKey)
            session.connection.send(content: response, completion: .contentProcessed { [weak self] error in
                guard let self else { return }
                if error != nil {
                    self.removeSessionSync(session.id)
                    return
                }
                self.notifyClientsChangedSync()
                self.broadcastStateSync()
                if !leftover.isEmpty {
                    self.handleWebSocketBytes(leftover, for: session)
                }
            })
            return
        }

        // 普通 HTTP 静态页面与元数据路由
        switch request.path {
        case "/", "/index.html":
            // 若用户本地存在自定义覆盖页，则优先热加载（微调手机端 UI 时无需重编译 Mac 二进制、不掉辅助功能权限）
            let overrideURL = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/KeyBridge/client.html")
            let html = (try? String(contentsOf: overrideURL, encoding: .utf8)) ?? webHTMLProvider()
            let response = WebSocketCodec.makeHTTPResponse(
                status: "200 OK",
                contentType: "text/html; charset=utf-8",
                body: Data(html.utf8)
            )
            sendRawAndClose(session, data: response)

        case "/manifest.json":
            let manifest = """
            {
              "name": "iPhone 键盘桥接",
              "short_name": "Mac 键盘",
              "start_url": "/",
              "display": "standalone",
              "background_color": "#0b0d12",
              "theme_color": "#0b0d12",
              "icons": [
                { "src": "/apple-touch-icon.png", "sizes": "180x180", "type": "image/png" }
              ]
            }
            """
            let response = WebSocketCodec.makeHTTPResponse(
                status: "200 OK",
                contentType: "application/manifest+json; charset=utf-8",
                body: Data(manifest.utf8)
            )
            sendRawAndClose(session, data: response)

        case "/apple-touch-icon.png", "/favicon.ico":
            if let png = touchIconProvider() {
                let response = WebSocketCodec.makeHTTPResponse(
                    status: "200 OK",
                    contentType: "image/png",
                    body: png
                )
                sendRawAndClose(session, data: response)
            } else {
                sendHTTPAndClose(session, status: "404 Not Found", body: "Not Found")
            }

        case "/api/health":
            let json = #"{"ok":true,"service":"iPhoneKeyBridge"}"#
            let response = WebSocketCodec.makeHTTPResponse(
                status: "200 OK",
                contentType: "application/json; charset=utf-8",
                body: Data(json.utf8)
            )
            sendRawAndClose(session, data: response)

        default:
            sendHTTPAndClose(session, status: "404 Not Found", body: "Not Found")
        }
    }

    private func sendHTTPAndClose(_ session: ClientSession, status: String, body: String) {
        let data = WebSocketCodec.makeHTTPResponse(status: status, body: Data(body.utf8))
        sendRawAndClose(session, data: data)
    }

    private func sendRawAndClose(_ session: ClientSession, data: Data) {
        session.connection.send(content: data, completion: .contentProcessed { [weak self] _ in
            self?.removeSessionSync(session.id)
        })
    }

    // MARK: - WebSocket 消息分发

    private func handleWebSocketBytes(_ data: Data, for session: ClientSession) {
        do {
            let events = try session.wsDecoder.feed(data)
            for event in events {
                switch event {
                case .text(let jsonText):
                    handleClientJSON(jsonText, from: session)
                case .binary:
                    break
                case .ping(let payload):
                    let pong = WebSocketCodec.encodePong(payload)
                    session.connection.send(content: pong, completion: .contentProcessed { _ in })
                case .pong:
                    break
                case .close:
                    let closeFrame = WebSocketCodec.encodeClose(code: 1000, reason: "Bye")
                    session.connection.send(content: closeFrame, completion: .contentProcessed { [weak self] _ in
                        self?.removeSessionSync(session.id)
                    })
                    return
                }
            }
        } catch {
            let closeFrame = WebSocketCodec.encodeClose(code: 1002, reason: "Protocol error")
            session.connection.send(content: closeFrame, completion: .contentProcessed { [weak self] _ in
                self?.removeSessionSync(session.id)
            })
        }
    }

    private func handleClientJSON(_ jsonText: String, from session: ClientSession) {
        guard let data = jsonText.data(using: .utf8),
              let msg = try? JSONDecoder().decode(ClientMessage.self, from: data) else {
            return
        }

        switch msg.type {
        case "ping":
            sendJSON(ServerPongMessage(ts: msg.ts), to: session)

        case "hello":
            if let name = msg.deviceName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                session.deviceName = String(name.prefix(32))
                notifyClientsChangedSync()
            }
            sendStateSync(to: session)

        case "delta":
            let backspaces = max(0, min(msg.backspaces ?? 0, 200))
            let text = msg.text ?? ""
            guard backspaces > 0 || !text.isEmpty else { return }

            guard acceptingInput else {
                sendJSON(ServerAckMessage(seq: msg.seq, accepted: false, reason: "paused"), to: session)
                callbacks.onInputEvent(InputEventRecord(
                    timestamp: Date(),
                    summary: "已暂停，拦截实时输入",
                    previewText: nil,
                    characterCount: text.count,
                    accepted: false
                ))
                return
            }

            // 每次输入前快速确认权限（dryRun 模式跳过系统检查）
            if !injector.dryRun {
                let trusted = TextInjector.isAccessibilityTrusted(prompt: false)
                if trusted != accessibilityGranted {
                    accessibilityGranted = trusted
                    broadcastStateSync()
                }
                guard trusted else {
                    sendJSON(ServerAckMessage(seq: msg.seq, accepted: false, reason: "no_accessibility"), to: session)
                    return
                }
            }

            injector.applyDelta(backspaces: backspaces, text: text, mode: injectionMode)
            sendJSON(ServerAckMessage(seq: msg.seq, accepted: true), to: session)

            let summary: String
            if backspaces > 0 && !text.isEmpty {
                summary = "修正 -\(backspaces) / +\(text.count) 字"
            } else if backspaces > 0 {
                summary = "退格 ×\(backspaces)"
            } else {
                summary = "实时输入 +\(text.count) 字"
            }
            callbacks.onInputEvent(InputEventRecord(
                timestamp: Date(),
                summary: summary,
                previewText: text.isEmpty ? nil : text,
                characterCount: text.count,
                accepted: true
            ))

        case "text":
            let text = msg.text ?? ""
            let submit = msg.submit ?? false
            guard !text.isEmpty || submit else { return }

            guard acceptingInput else {
                sendJSON(ServerAckMessage(seq: msg.seq, accepted: false, reason: "paused"), to: session)
                return
            }

            if !injector.dryRun {
                let trusted = TextInjector.isAccessibilityTrusted(prompt: false)
                if trusted != accessibilityGranted {
                    accessibilityGranted = trusted
                    broadcastStateSync()
                }
                guard trusted else {
                    sendJSON(ServerAckMessage(seq: msg.seq, accepted: false, reason: "no_accessibility"), to: session)
                    return
                }
            }

            injector.insertText(text, mode: injectionMode, submit: submit)
            sendJSON(ServerAckMessage(seq: msg.seq, accepted: true), to: session)
            callbacks.onInputEvent(InputEventRecord(
                timestamp: Date(),
                summary: submit ? "发送并回车 +\(text.count) 字" : "发送文本 +\(text.count) 字",
                previewText: text,
                characterCount: text.count,
                accepted: true
            ))

        case "key":
            guard let specialKey = msg.key else { return }
            let count = max(1, min(msg.repeatCount ?? 1, 50))

            guard acceptingInput else {
                sendJSON(ServerAckMessage(seq: msg.seq, accepted: false, reason: "paused"), to: session)
                return
            }

            if !injector.dryRun {
                let trusted = TextInjector.isAccessibilityTrusted(prompt: false)
                if trusted != accessibilityGranted {
                    accessibilityGranted = trusted
                    broadcastStateSync()
                }
                guard trusted else {
                    sendJSON(ServerAckMessage(seq: msg.seq, accepted: false, reason: "no_accessibility"), to: session)
                    return
                }
            }

            injector.sendSpecialKey(specialKey, repeatCount: count)
            sendJSON(ServerAckMessage(seq: msg.seq, accepted: true), to: session)
            callbacks.onInputEvent(InputEventRecord(
                timestamp: Date(),
                summary: "按键 \(specialKey.rawValue)" + (count > 1 ? " ×\(count)" : ""),
                previewText: nil,
                characterCount: 0,
                accepted: true
            ))

        default:
            break
        }
    }

    // MARK: - 状态广播

    private func makeStateMessageSync() -> ServerStateMessage {
        let wsCount = sessions.values.filter(\.isWebSocket).count
        return ServerStateMessage(
            acceptingInput: acceptingInput,
            injectionMode: injectionMode,
            accessibilityGranted: injector.dryRun ? true : accessibilityGranted,
            hostName: hostDisplayName,
            connectedCount: wsCount
        )
    }

    private func sendStateSync(to session: ClientSession) {
        sendJSON(makeStateMessageSync(), to: session)
    }

    private func broadcastStateSync() {
        let stateMsg = makeStateMessageSync()
        guard let jsonData = try? JSONEncoder().encode(stateMsg),
              let jsonStr = String(data: jsonData, encoding: .utf8) else {
            return
        }
        let frame = WebSocketCodec.encodeText(jsonStr)
        for session in sessions.values where session.isWebSocket {
            session.connection.send(content: frame, completion: .contentProcessed { _ in })
        }
    }

    private func sendJSON<T: Encodable>(_ payload: T, to session: ClientSession) {
        guard let jsonData = try? JSONEncoder().encode(payload),
              let jsonStr = String(data: jsonData, encoding: .utf8) else {
            return
        }
        let frame = WebSocketCodec.encodeText(jsonStr)
        session.connection.send(content: frame, completion: .contentProcessed { _ in })
    }

    private func notifyClientsChangedSync() {
        let devices = sessions.values
            .filter(\.isWebSocket)
            .sorted { $0.connectedAt < $1.connectedAt }
            .map {
                ConnectedDeviceInfo(
                    id: $0.id,
                    endpointDescription: $0.endpointDescription,
                    deviceName: $0.deviceName,
                    connectedAt: $0.connectedAt
                )
            }
        callbacks.onClientsChanged(devices)
    }
}
