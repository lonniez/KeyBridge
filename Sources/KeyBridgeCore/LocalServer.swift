import Foundation
import Network

/// 服务端事件回调（用于通知 Mac 控制面板 UI）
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
/// - 严格校验 HTTP 方法、Host 白名单与 WebSocket Origin 同源（防御 CSWSH / DNS Rebinding）
/// - 内置并发连接上限、非 WS 5s 空闲回收（防 Slowloris）与单 IP 配对码暴力破解限速（429）
/// - 关闭 AWDL 近场广播，停服/暂停/换码瞬间硬刹停注入队列
public final class LocalServer: @unchecked Sendable {
    private static let maxTotalConnections = 16
    private static let maxConnectionsPerIP = 6
    private static let maxHTTPHeaderBytes = 16 * 1024
    private static let httpIdleTimeout: TimeInterval = 5.0
    private static let wsHeartbeatInterval: TimeInterval = 20.0
    private static let wsIdleTimeout: TimeInterval = 65.0
    private static let maxDeltaCharacters = 512
    private static let maxDraftCharacters = 4096
    private static let authFailureWindow: TimeInterval = 60.0
    private static let authFailureThreshold = 6
    private static let authLockoutDuration: TimeInterval = 60.0

    private final class ClientSession: @unchecked Sendable {
        let id = UUID()
        let connection: NWConnection
        var isWebSocket = false
        var isClosing = false
        var httpBuffer = Data()
        let wsDecoder = WebSocketFrameDecoder(requireMask: true)
        var deviceName: String
        let remoteIP: String
        let endpointDescription: String
        let createdAt = Date()
        var lastActivity = Date()

        init(connection: NWConnection) {
            self.connection = connection
            let (ip, desc) = Self.describe(connection.endpoint)
            self.remoteIP = ip
            self.endpointDescription = desc
            self.deviceName = "iPhone"
        }

        private static func describe(_ endpoint: NWEndpoint) -> (String, String) {
            switch endpoint {
            case .hostPort(let host, let port):
                let rawHost = "\(host)"
                let cleanIP = rawHost.components(separatedBy: "%").first ?? rawHost
                return (cleanIP, "\(cleanIP):\(port)")
            default:
                let desc = "\(endpoint)"
                return (desc, desc)
            }
        }
    }

    private let queue = DispatchQueue(label: "io.keybridge.server", qos: .userInitiated)
    private let injector: TextInjector
    private var callbacks: ServerCallbacks

    private var listener: NWListener?
    private var sessions: [UUID: ClientSession] = [:]
    private var maintenanceTimer: DispatchSourceTimer?
    private var lastHeartbeatSent = Date()

    /// 单 IP 鉴权失败滑动窗口与临时锁定表（防局域网暴力穷举配对码）
    private var authFailures: [String: [Date]] = [:]
    private var authBlockedUntil: [String: Date] = [:]

    /// 本机合法 IPv4 缓存（减少每次 HTTP 请求枚举网卡开销）
    private var cachedLocalIPs: Set<String> = []
    private var cachedLocalIPsAt: Date = .distantPast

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

    /// 启动局域网监听与 Bonjour 广播（不开启 AWDL 点对点近场暴露）
    public func start(port: UInt16 = 18429, enableBonjour: Bool = true) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopSync(notify: false)

            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            parameters.includePeerToPeer = false

            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                self.callbacks.onServerStateChanged(false, nil, "Invalid port \(port)")
                return
            }

            do {
                let listener = try NWListener(using: parameters, on: nwPort)
                if enableBonjour {
                    // 使用脱敏服务名，不向局域网 mDNS 广播个人主机名称
                    listener.service = NWListener.Service(
                        name: "KeyBridge",
                        type: "_iphonekey._tcp",
                        domain: "local",
                        txtRecord: nil
                    )
                }

                listener.stateUpdateHandler = { [weak self, weak listener] state in
                    guard let self, let listener, self.listener === listener else { return }
                    switch state {
                    case .ready:
                        let boundPort = listener.port?.rawValue ?? port
                        self.activePort = boundPort
                        self.refreshCachedLocalIPsSync(force: true)
                        self.startMaintenanceTimer()
                        self.callbacks.onServerStateChanged(true, boundPort, nil)
                    case .waiting(let error):
                        self.stopSync(notify: false)
                        self.callbacks.onServerStateChanged(
                            false,
                            nil,
                            "Port \(port) unavailable: \(error.localizedDescription)"
                        )
                    case .failed(let error):
                        self.stopSync(notify: false)
                        self.callbacks.onServerStateChanged(
                            false,
                            nil,
                            "Server failed: \(error.localizedDescription)"
                        )
                    case .cancelled:
                        break
                    default:
                        break
                    }
                }

                listener.newConnectionHandler = { [weak self, weak listener] connection in
                    guard let self, let listener, self.listener === listener else {
                        connection.cancel()
                        return
                    }
                    self.acceptConnection(connection)
                }

                self.listener = listener
                listener.start(queue: self.queue)
            } catch {
                self.callbacks.onServerStateChanged(false, nil, "Cannot start server: \(error.localizedDescription)")
            }
        }
    }

    /// 彻底关闭局域网服务（立即刹停注入队列、断开所有设备并释放端口）
    public func stop() {
        injector.cancelPendingInjections()
        queue.async { [weak self] in
            self?.stopSync(notify: true)
        }
    }

    /// 切换「允许实时打字到 Mac」开关（静音瞬间刹停在途分块注入，并同步广播到手机端）
    public func setAcceptingInput(_ enabled: Bool) {
        if !enabled {
            injector.cancelPendingInjections()
        }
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

    /// 更换配对码并踢掉所有已连接的旧设备，同时清空在途注入队列
    public func rotatePairingToken(_ newToken: String) {
        injector.cancelPendingInjections()
        queue.async { [weak self] in
            guard let self else { return }
            self.pairingToken = newToken
            self.authFailures.removeAll()
            self.authBlockedUntil.removeAll()
            let closeFrame = WebSocketCodec.encodeClose(code: 4001, reason: "Pairing token rotated")
            for session in self.sessions.values {
                session.isClosing = true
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

    // MARK: - 内部停止、心跳与慢连接回收

    private func stopSync(notify: Bool) {
        injector.cancelPendingInjections()

        maintenanceTimer?.cancel()
        maintenanceTimer = nil

        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        activePort = nil

        let closeFrame = WebSocketCodec.encodeClose(code: 1001, reason: "Server stopped")
        for session in sessions.values {
            session.isClosing = true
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

    private func startMaintenanceTimer() {
        maintenanceTimer?.cancel()
        lastHeartbeatSent = Date()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 2, repeating: 2)
        timer.setEventHandler { [weak self] in
            self?.runMaintenanceSync()
        }
        timer.resume()
        maintenanceTimer = timer
    }

    private func runMaintenanceSync() {
        let now = Date()
        let shouldPingWS = now.timeIntervalSince(lastHeartbeatSent) >= Self.wsHeartbeatInterval
        if shouldPingWS {
            lastHeartbeatSent = now
        }

        let pingFrame = shouldPingWS ? WebSocketCodec.encodePing(Data("hb".utf8)) : nil
        var staleIDs: [UUID] = []
        var removedWS = false

        for (id, session) in sessions {
            if !session.isWebSocket {
                // 非 WS 连接 5 秒内未完成请求直接回收（防御 Slowloris）
                if now.timeIntervalSince(session.createdAt) > Self.httpIdleTimeout ||
                    now.timeIntervalSince(session.lastActivity) > Self.httpIdleTimeout {
                    staleIDs.append(id)
                }
            } else {
                if now.timeIntervalSince(session.lastActivity) > Self.wsIdleTimeout {
                    staleIDs.append(id)
                    removedWS = true
                } else if let pingFrame {
                    session.connection.send(content: pingFrame, completion: .contentProcessed { _ in })
                }
            }
        }

        for id in staleIDs {
            if let session = sessions.removeValue(forKey: id) {
                session.isClosing = true
                session.connection.stateUpdateHandler = nil
                session.connection.cancel()
            }
        }
        if removedWS {
            notifyClientsChangedSync()
            broadcastStateSync()
        }

        // 定期清理过期鉴权限速记录
        authBlockedUntil = authBlockedUntil.filter { $0.value > now }
        for (ip, times) in authFailures {
            let recent = times.filter { now.timeIntervalSince($0) <= Self.authFailureWindow }
            if recent.isEmpty {
                authFailures.removeValue(forKey: ip)
            } else {
                authFailures[ip] = recent
            }
        }
    }

    // MARK: - 连接接入与流量读取

    private func acceptConnection(_ connection: NWConnection) {
        let session = ClientSession(connection: connection)

        // 限制总并发连接数与单 IP 并发连接数
        let perIPCount = sessions.values.filter { $0.remoteIP == session.remoteIP }.count
        if sessions.count >= Self.maxTotalConnections || perIPCount >= Self.maxConnectionsPerIP {
            connection.cancel()
            return
        }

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
        removed.isClosing = true
        removed.connection.stateUpdateHandler = nil
        removed.connection.cancel()
        if removed.isWebSocket {
            notifyClientsChangedSync()
            broadcastStateSync()
        }
    }

    private func receiveNextChunk(for session: ClientSession) {
        guard !session.isClosing, sessions[session.id] != nil else { return }
        session.connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var shouldContinueReading = true
            if let data, !data.isEmpty {
                session.lastActivity = Date()
                shouldContinueReading = self.handleIncomingData(data, for: session)
            }
            if isComplete || error != nil {
                self.removeSessionSync(session.id)
                return
            }
            if shouldContinueReading, !session.isClosing, self.sessions[session.id] != nil {
                self.receiveNextChunk(for: session)
            }
        }
    }

    /// 返回值表示当前是否应由调用方立刻继续 `receiveNextChunk`；
    /// 当进入 WS 升级或关闭路径时返回 false，由升级回调处理完 leftover 后再恢复读取以消除乱序竞态。
    private func handleIncomingData(_ data: Data, for session: ClientSession) -> Bool {
        if !session.isWebSocket {
            session.httpBuffer.append(data)
            if session.httpBuffer.count > Self.maxHTTPHeaderBytes {
                sendHTTPAndClose(session, status: "431 Request Header Fields Too Large", body: "Header too large")
                return false
            }

            switch WebSocketCodec.parseHTTPRequestResult(from: session.httpBuffer) {
            case .incomplete:
                return true
            case .malformed:
                sendHTTPAndClose(session, status: "400 Bad Request", body: "Malformed HTTP request")
                return false
            case .parsed(let request, let headerEndOffset):
                let leftover = Data(session.httpBuffer.dropFirst(headerEndOffset))
                session.httpBuffer.removeAll(keepingCapacity: false)
                handleHTTPRequest(request, leftover: leftover, for: session)
                return false
            }
        } else {
            handleWebSocketBytes(data, for: session)
            return !session.isClosing
        }
    }

    // MARK: - Host 白名单、Origin 同源校验与单 IP 限速

    private func refreshCachedLocalIPsSync(force: Bool = false) {
        let now = Date()
        if force || now.timeIntervalSince(cachedLocalIPsAt) > 3.0 {
            cachedLocalIPs = Set(NetworkUtils.localIPv4Addresses().map(\.ipAddress))
            cachedLocalIPsAt = now
        }
    }

    private func parseHostPort(_ raw: String) -> (host: String, port: Int?)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains("@") else { return nil }

        if trimmed.hasPrefix("[") {
            guard let closeIdx = trimmed.firstIndex(of: "]") else { return nil }
            let host = String(trimmed[trimmed.index(after: trimmed.startIndex)..<closeIdx]).lowercased()
            let rest = trimmed[trimmed.index(after: closeIdx)...]
            if rest.isEmpty {
                return (host, nil)
            }
            guard rest.hasPrefix(":"), let p = Int(rest.dropFirst()), p > 0, p <= 65535 else { return nil }
            return (host, p)
        }

        if let colonIdx = trimmed.lastIndex(of: ":"), trimmed.firstIndex(of: ":") == colonIdx {
            let host = String(trimmed[..<colonIdx]).lowercased()
            let portPart = String(trimmed[trimmed.index(after: colonIdx)...])
            guard !host.isEmpty, let p = Int(portPart), p > 0, p <= 65535 else { return nil }
            return (host, p)
        }

        return (trimmed.lowercased(), nil)
    }

    private func isAllowedLocalHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower == "127.0.0.1" || lower == "localhost" || lower == "::1" {
            return true
        }
        let bonjour = NetworkUtils.bonjourHostName().lowercased()
        if lower == bonjour || lower == bonjour.trimmingCharacters(in: CharacterSet(charactersIn: ".")) {
            return true
        }
        refreshCachedLocalIPsSync(force: false)
        if cachedLocalIPs.contains(lower) {
            return true
        }
        // Wi-Fi 刚切换导致 IP 变化时即时重查一次
        refreshCachedLocalIPsSync(force: true)
        return cachedLocalIPs.contains(lower)
    }

    private func validateHostHeader(_ rawHost: String?) -> (host: String, port: Int?)? {
        guard let rawHost, let parsed = parseHostPort(rawHost) else { return nil }
        guard isAllowedLocalHost(parsed.host) else { return nil }
        if let activePort, let reqPort = parsed.port, reqPort != Int(activePort) {
            return nil
        }
        return parsed
    }

    private func isAllowedWebSocketOrigin(_ rawOrigin: String?, hostInfo: (host: String, port: Int?)) -> Bool {
        // 原生客户端（非浏览器）可不带 Origin，由配对码 + Host 校验保护
        guard let rawOrigin else { return true }
        let trimmed = rawOrigin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "null" else { return false }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let originHost = url.host?.lowercased() else {
            return false
        }
        guard isAllowedLocalHost(originHost) else { return false }
        guard originHost == hostInfo.host else { return false }

        let originPort = url.port ?? (scheme == "https" ? 443 : 80)
        let expectedPort = hostInfo.port ?? Int(activePort ?? 80)
        return originPort == expectedPort
    }

    private func isAuthRateLimited(ip: String, now: Date = Date()) -> Bool {
        if let until = authBlockedUntil[ip] {
            if until > now {
                return true
            }
            authBlockedUntil.removeValue(forKey: ip)
        }
        return false
    }

    private func recordAuthFailure(ip: String, now: Date = Date()) -> Bool {
        var recent = (authFailures[ip] ?? []).filter { now.timeIntervalSince($0) <= Self.authFailureWindow }
        recent.append(now)
        authFailures[ip] = recent
        if recent.count >= Self.authFailureThreshold {
            authBlockedUntil[ip] = now.addingTimeInterval(Self.authLockoutDuration)
            authFailures.removeValue(forKey: ip)
            callbacks.onInputEvent(InputEventRecord(
                timestamp: now,
                summary: "Auth rate-limited (\(ip))",
                previewText: nil,
                characterCount: 0,
                accepted: false
            ))
            return true
        }
        return false
    }

    private func clearAuthFailures(ip: String) {
        authFailures.removeValue(forKey: ip)
        authBlockedUntil.removeValue(forKey: ip)
    }

    // MARK: - HTTP 路由与 WebSocket 升级

    private func handleHTTPRequest(_ request: ParsedHTTPRequest, leftover: Data, for session: ClientSession) {
        guard request.method.uppercased() == "GET" else {
            sendHTTPAndClose(session, status: "405 Method Not Allowed", body: "Method Not Allowed")
            return
        }

        guard let hostInfo = validateHostHeader(request.headers["host"]) else {
            sendHTTPAndClose(session, status: "403 Forbidden", body: "Invalid Host")
            return
        }

        if request.path == "/ws" {
            guard request.isWebSocketUpgrade else {
                sendHTTPAndClose(session, status: "400 Bad Request", body: "Invalid WebSocket upgrade")
                return
            }

            guard isAllowedWebSocketOrigin(request.headers["origin"], hostInfo: hostInfo) else {
                sendHTTPAndClose(session, status: "403 Forbidden", body: "Forbidden Origin")
                return
            }

            if isAuthRateLimited(ip: session.remoteIP) {
                sendHTTPAndClose(
                    session,
                    status: "429 Too Many Requests",
                    body: "Too many failed pairing attempts",
                    extraHeaders: ["Retry-After": "\(Int(Self.authLockoutDuration))"]
                )
                return
            }

            let candidateToken = request.queryItems["token"] ?? request.headers["x-bridge-token"] ?? ""
            guard WebSocketCodec.constantTimeEquals(candidateToken, pairingToken) else {
                let lockedOut = recordAuthFailure(ip: session.remoteIP)
                if lockedOut {
                    sendHTTPAndClose(
                        session,
                        status: "429 Too Many Requests",
                        body: "Too many failed pairing attempts",
                        extraHeaders: ["Retry-After": "\(Int(Self.authLockoutDuration))"]
                    )
                } else {
                    sendHTTPAndClose(session, status: "401 Unauthorized", body: "Invalid pairing token")
                }
                return
            }

            guard let wsKey = request.headers["sec-websocket-key"] else {
                sendHTTPAndClose(session, status: "400 Bad Request", body: "Missing Sec-WebSocket-Key")
                return
            }

            clearAuthFailures(ip: session.remoteIP)
            session.isWebSocket = true
            let response = WebSocketCodec.makeHandshakeResponse(for: wsKey)
            session.connection.send(content: response, completion: .contentProcessed { [weak self] error in
                guard let self else { return }
                if error != nil || session.isClosing {
                    self.removeSessionSync(session.id)
                    return
                }
                self.notifyClientsChangedSync()
                self.broadcastStateSync()
                if !leftover.isEmpty {
                    self.handleWebSocketBytes(leftover, for: session)
                }
                if !session.isClosing, self.sessions[session.id] != nil {
                    self.receiveNextChunk(for: session)
                }
            })
            return
        }

        // 普通 HTTP 静态页面与元数据路由
        switch request.path {
        case "/", "/index.html":
            let html = loadWebClientHTML()
            let csp = "default-src 'self'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src 'self' data:; connect-src 'self' ws: wss:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
            let response = WebSocketCodec.makeHTTPResponse(
                status: "200 OK",
                contentType: "text/html; charset=utf-8",
                body: Data(html.utf8),
                extraHeaders: ["Content-Security-Policy": csp]
            )
            sendRawAndClose(session, data: response)

        case "/manifest.json":
            let manifest = """
            {
              "name": "KeyBridge",
              "short_name": "KeyBridge",
              "start_url": "/",
              "display": "standalone",
              "background_color": "#000000",
              "theme_color": "#000000",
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
            let json = #"{"ok":true}"#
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

    private func loadWebClientHTML() -> String {
        #if DEBUG
        // 仅在开发调试构建允许读取本地 client.html 覆盖页，且明确拒绝符号链接以防目录穿越外泄
        let overrideURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/KeyBridge/client.html")
        if let values = try? overrideURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey]),
           values.isSymbolicLink != true,
           values.isRegularFile == true,
           let html = try? String(contentsOf: overrideURL, encoding: .utf8) {
            return html
        }
        #endif
        return webHTMLProvider()
    }

    private func sendHTTPAndClose(
        _ session: ClientSession,
        status: String,
        body: String,
        extraHeaders: [String: String] = [:]
    ) {
        let data = WebSocketCodec.makeHTTPResponse(status: status, body: Data(body.utf8), extraHeaders: extraHeaders)
        sendRawAndClose(session, data: data)
    }

    private func sendRawAndClose(_ session: ClientSession, data: Data) {
        session.isClosing = true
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
                    session.isClosing = true
                    let closeFrame = WebSocketCodec.encodeClose(code: 1000, reason: "Bye")
                    session.connection.send(content: closeFrame, completion: .contentProcessed { [weak self] _ in
                        self?.removeSessionSync(session.id)
                    })
                    return
                }
            }
        } catch {
            session.isClosing = true
            let closeFrame = WebSocketCodec.encodeClose(code: 1002, reason: "Protocol error")
            session.connection.send(content: closeFrame, completion: .contentProcessed { [weak self] _ in
                self?.removeSessionSync(session.id)
            })
        }
    }

    /// 注入前置门禁校验：开关状态、辅助功能权限与系统 Secure Input（密码框保护）
    private func checkInjectionGate(seq: Int?, from session: ClientSession) -> Bool {
        guard acceptingInput else {
            sendJSON(ServerAckMessage(seq: seq, accepted: false, reason: "paused"), to: session)
            return false
        }

        if !injector.dryRun {
            let trusted = TextInjector.isAccessibilityTrusted(prompt: false)
            if trusted != accessibilityGranted {
                accessibilityGranted = trusted
                broadcastStateSync()
            }
            guard trusted else {
                sendJSON(ServerAckMessage(seq: seq, accepted: false, reason: "no_accessibility"), to: session)
                return false
            }

            if TextInjector.isSecureEventInputActive() {
                sendJSON(ServerAckMessage(seq: seq, accepted: false, reason: "secure_input"), to: session)
                callbacks.onInputEvent(InputEventRecord(
                    timestamp: Date(),
                    summary: "Secure Input · blocked",
                    previewText: nil,
                    characterCount: 0,
                    accepted: false
                ))
                return false
            }
        }

        return true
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

            guard text.count <= Self.maxDeltaCharacters else {
                sendJSON(ServerAckMessage(seq: msg.seq, accepted: false, reason: "payload_too_large"), to: session)
                return
            }

            guard checkInjectionGate(seq: msg.seq, from: session) else {
                if !acceptingInput {
                    callbacks.onInputEvent(InputEventRecord(
                        timestamp: Date(),
                        summary: "Paused · blocked",
                        previewText: nil,
                        characterCount: text.count,
                        accepted: false
                    ))
                }
                return
            }

            injector.applyDelta(backspaces: backspaces, text: text, mode: injectionMode)
            sendJSON(ServerAckMessage(seq: msg.seq, accepted: true), to: session)

            let summary: String
            if backspaces > 0 && !text.isEmpty {
                summary = "Edit -\(backspaces)/+\(text.count)"
            } else if backspaces > 0 {
                summary = "Backspace ×\(backspaces)"
            } else {
                summary = "Live +\(text.count)"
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

            guard text.count <= Self.maxDraftCharacters else {
                sendJSON(ServerAckMessage(seq: msg.seq, accepted: false, reason: "payload_too_large"), to: session)
                return
            }

            guard checkInjectionGate(seq: msg.seq, from: session) else { return }

            injector.insertText(text, mode: injectionMode, submit: submit)
            sendJSON(ServerAckMessage(seq: msg.seq, accepted: true), to: session)
            callbacks.onInputEvent(InputEventRecord(
                timestamp: Date(),
                summary: submit ? "Send ⏎ +\(text.count)" : "Send +\(text.count)",
                previewText: text,
                characterCount: text.count,
                accepted: true
            ))

        case "key":
            guard let specialKey = msg.key else { return }
            let count = max(1, min(msg.repeatCount ?? 1, 50))

            guard checkInjectionGate(seq: msg.seq, from: session) else { return }

            injector.sendSpecialKey(specialKey, repeatCount: count)
            sendJSON(ServerAckMessage(seq: msg.seq, accepted: true), to: session)
            callbacks.onInputEvent(InputEventRecord(
                timestamp: Date(),
                summary: "Key \(specialKey.rawValue)" + (count > 1 ? " ×\(count)" : ""),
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
        for session in sessions.values where session.isWebSocket && !session.isClosing {
            session.connection.send(content: frame, completion: .contentProcessed { _ in })
        }
    }

    private func sendJSON<T: Encodable>(_ payload: T, to session: ClientSession) {
        guard !session.isClosing else { return }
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
            .sorted { $0.createdAt < $1.createdAt }
            .map {
                ConnectedDeviceInfo(
                    id: $0.id,
                    endpointDescription: $0.endpointDescription,
                    deviceName: $0.deviceName,
                    connectedAt: $0.createdAt
                )
            }
        callbacks.onClientsChanged(devices)
    }
}
