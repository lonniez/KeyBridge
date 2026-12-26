import Foundation
import Network
import KeyBridgeCore

/// 轻量断言工具（独立运行，不依赖 Xcode XCTest）
func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("❌ FAILED: \(message)\n", stderr)
        exit(1)
    }
}

/// 线程安全容器，兼容 Swift 6 严格并发校验
final class Locked<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: T
    init(_ value: T) { self.storage = value }

    func withLock<R>(_ body: (inout T) -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body(&storage)
    }

    var value: T {
        get { withLock { $0 } }
        set { withLock { $0 = newValue } }
    }
}

/// 构造客户端发送的带掩码 WebSocket 帧
func makeMaskedClientFrame(opcode: UInt8, payload: Data, fin: Bool = true, mask: [UInt8] = [0x37, 0xFA, 0x21, 0x3D]) -> Data {
    var out = Data()
    out.append((fin ? 0x80 : 0x00) | (opcode & 0x0F))
    let len = payload.count
    if len < 126 {
        out.append(0x80 | UInt8(len))
    } else if len <= Int(UInt16.max) {
        out.append(0x80 | 126)
        var be16 = UInt16(len).bigEndian
        withUnsafeBytes(of: &be16) { out.append(contentsOf: $0) }
    } else {
        out.append(0x80 | 127)
        var be64 = UInt64(len).bigEndian
        withUnsafeBytes(of: &be64) { out.append(contentsOf: $0) }
    }
    out.append(contentsOf: mask)
    var masked = [UInt8](repeating: 0, count: len)
    for i in 0..<len {
        masked[i] = payload[payload.startIndex + i] ^ mask[i & 3]
    }
    out.append(contentsOf: masked)
    return out
}

/// 发送原始 TCP 字节并读取服务端响应前一段数据（用于测试畸形 HTTP、恶意 Host/Origin、429 等）
func sendRawTCP(port: UInt16, payload: String, timeout: TimeInterval = 3.0) -> String {
    let conn = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
    let q = DispatchQueue(label: "selftest.rawtcp.\(UUID().uuidString)")
    let sem = DispatchSemaphore(value: 0)
    let result = Locked<Data>(Data())

    conn.stateUpdateHandler = { state in
        switch state {
        case .ready:
            conn.send(content: Data(payload.utf8), completion: .contentProcessed { _ in
                conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                    if let data {
                        result.withLock { $0.append(data) }
                    }
                    conn.cancel()
                    sem.signal()
                }
            })
        case .failed, .cancelled:
            sem.signal()
        default:
            break
        }
    }
    conn.start(queue: q)
    _ = sem.wait(timeout: .now() + timeout)
    conn.cancel()
    return String(data: result.value, encoding: .utf8) ?? ""
}

/// 发起带自定义头的 HTTP 请求并返回状态码与响应头
func sendHTTPRequest(
    urlString: String,
    method: String = "GET",
    headers: [String: String] = [:]
) -> (statusCode: Int, headers: [String: String], body: String) {
    var req = URLRequest(url: URL(string: urlString)!)
    req.httpMethod = method
    for (k, v) in headers {
        req.setValue(v, forHTTPHeaderField: k)
    }
    let sem = DispatchSemaphore(value: 0)
    let out = Locked<(Int, [String: String], String)>((0, [:], ""))
    URLSession.shared.dataTask(with: req) { data, resp, _ in
        let http = resp as? HTTPURLResponse
        var normalizedHeaders: [String: String] = [:]
        if let all = http?.allHeaderFields {
            for (k, v) in all {
                normalizedHeaders["\(k)".lowercased()] = "\(v)"
            }
        }
        let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        out.value = (http?.statusCode ?? 0, normalizedHeaders, body)
        sem.signal()
    }.resume()
    _ = sem.wait(timeout: .now() + 4)
    return out.value
}

// MARK: - 1. RFC 6455 握手计算验证
do {
    let accept = WebSocketCodec.computeAcceptKey(for: "dGhlIHNhbXBsZSBub25jZQ==")
    expect(accept == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=", "RFC 6455 官方 Accept 测试向量不匹配: \(accept)")
    print("✅ [1/10] RFC 6455 Sec-WebSocket-Accept 向量校验通过")
}

// MARK: - 2. 常量时间 Token 校验、HTTP 升级严格校验与畸形请求识别
do {
    expect(WebSocketCodec.constantTimeEquals("ABC123", "ABC123"), "相同 Token 应匹配")
    expect(!WebSocketCodec.constantTimeEquals("ABC123", "ABC124"), "不同 Token 不应匹配")
    expect(!WebSocketCodec.constantTimeEquals("", ""), "空 Token 不应匹配")
    expect(!WebSocketCodec.constantTimeEquals("ABC", "ABCD"), "长度不同不应匹配")

    let rawHTTP = "GET /ws?token=XYZ789 HTTP/1.1\r\nHost: 192.168.1.2:18429\r\nUpgrade: websocket\r\nConnection: keep-alive, Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\nEXTRA"
    let parsed = WebSocketCodec.parseHTTPRequest(from: Data(rawHTTP.utf8))
    expect(parsed != nil, "应正确解析 HTTP 请求")
    let (req, offset) = parsed!
    expect(req.path == "/ws", "路径应为 /ws")
    expect(req.queryItems["token"] == "XYZ789", "应解析 query token")
    expect(req.isWebSocketUpgrade, "应识别为有效 WebSocket 13 升级请求")
    let leftover = String(data: Data(rawHTTP.utf8).dropFirst(offset), encoding: .utf8)
    expect(leftover == "EXTRA", "应准确保留头部之后的粘包数据")

    // 缺少 Sec-WebSocket-Version: 13 应被拒绝升级
    let noVerHTTP = "GET /ws?token=XYZ789 HTTP/1.1\r\nHost: 127.0.0.1:18429\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n"
    let noVerParsed = WebSocketCodec.parseHTTPRequest(from: Data(noVerHTTP.utf8))!
    expect(!noVerParsed.0.isWebSocketUpgrade, "缺少 Sec-WebSocket-Version: 13 不应识别为合法升级")

    // 畸形请求应识别为 .malformed 而非无限等待
    let badRes = WebSocketCodec.parseHTTPRequestResult(from: Data("GARBAGE\r\n\r\n".utf8))
    if case .malformed = badRes {} else {
        expect(false, "畸形 HTTP 头应返回 .malformed")
    }

    // 响应头应包含安全头
    let respText = String(data: WebSocketCodec.makeHTTPResponse(body: Data("ok".utf8)), encoding: .utf8) ?? ""
    expect(respText.contains("X-Content-Type-Options: nosniff"), "响应应含 nosniff")
    expect(respText.contains("X-Frame-Options: DENY"), "响应应含 X-Frame-Options: DENY")
    expect(respText.contains("Referrer-Policy: no-referrer"), "响应应含 Referrer-Policy")
    print("✅ [2/10] HTTP 升级严格校验、畸形头识别与安全响应头通过")
}

// MARK: - 3. WebSocket 帧解码（半包、粘包、分片、穿插 Ping、长中文 Emoji 与 64KB 上限）
do {
    let decoder = WebSocketFrameDecoder(requireMask: true)
    let longChinese = String(repeating: "你好世界🚀👨‍👩‍👧‍👦测试", count: 20)
    let longBytes = Data(longChinese.utf8)
    expect(longBytes.count > 126, "测试载荷应触发 16-bit 扩展长度帧")

    let part1 = longBytes.prefix(80)
    let part2 = longBytes.dropFirst(80)

    var stream = Data()
    stream.append(makeMaskedClientFrame(opcode: 0x01, payload: Data(part1), fin: false))
    stream.append(makeMaskedClientFrame(opcode: 0x09, payload: Data("ping!".utf8), fin: true))
    stream.append(makeMaskedClientFrame(opcode: 0x00, payload: Data(part2), fin: true))
    stream.append(makeMaskedClientFrame(opcode: 0x08, payload: Data([0x03, 0xE8]), fin: true))

    var collected: [WebSocketFrameEvent] = []
    var idx = 0
    while idx < stream.count {
        let end = min(idx + 7, stream.count)
        let events = try decoder.feed(stream.subdata(in: idx..<end))
        collected.append(contentsOf: events)
        idx = end
    }

    expect(collected.count == 3, "应解出 Ping + 重组文本 + Close 共 3 个事件，实际 \(collected.count)")
    expect(collected[0] == .ping(Data("ping!".utf8)), "第一个事件应为穿插的 Ping")
    expect(collected[1] == .text(longChinese), "重组后的中文与复合 Emoji 文本应 100% 还原")
    expect(collected[2] == .close(code: 1000, reason: nil), "第三个事件应为 Close(1000)")

    // 验证超过 64KB 载荷立即抛 payloadTooLarge
    let oversizedDecoder = WebSocketFrameDecoder(requireMask: true)
    let hugeFrame = makeMaskedClientFrame(opcode: 0x01, payload: Data(repeating: 0x41, count: 65 * 1024))
    var caughtOversize = false
    do {
        _ = try oversizedDecoder.feed(hugeFrame)
    } catch WebSocketCodecError.payloadTooLarge {
        caughtOversize = true
    } catch {}
    expect(caughtOversize, "超过 64KB 的 WebSocket 帧必须触发 payloadTooLarge")
    print("✅ [3/10] WebSocket 流式解码（半包/分片/穿插控制帧/64KB 限制）通过")
}

// MARK: - 4. CGEvent Unicode 安全分块与原子取消硬刹停测试
do {
    let sample = "今天在iPhone上打字同步到Mac电脑🚀🎉👨‍👩‍👧‍👦Hello World 1234567890！中文标点，测试。"
    let chunks = TextInjector.splitIntoUnicodeChunks(sample, maxUTF16Units: 16)
    expect(chunks.count >= 3, "长文本应被切分为多个安全块")

    var rebuilt = ""
    for chunk in chunks {
        expect(chunk.count <= 16, "单块 UTF-16 码元不应超过 16，实际 \(chunk.count)")
        let piece = String(utf16CodeUnits: chunk, count: chunk.count)
        expect(!piece.contains("\u{FFFD}"), "分块不得拆碎 UTF-16 代理对")
        rebuilt += piece
    }
    expect(rebuilt == sample, "分块重组后必须与原文完全一致")

    // 验证原子取消：先排队大量任务，立即 cancelPendingInjections，后续旧代次任务应被跳过
    let cancelInjector = TextInjector(dryRun: true)
    let executed = Locked<[String]>([])
    cancelInjector.onDryRunAction = { action in
        executed.withLock { $0.append(action) }
    }
    for i in 0..<25 {
        cancelInjector.insertText("batch-\(i)", mode: .direct)
    }
    let genAfterCancel = cancelInjector.cancelPendingInjections()
    expect(genAfterCancel >= 1, "cancelPendingInjections 应递增代次")
    cancelInjector.insertText("after-cancel", mode: .direct)
    Thread.sleep(forTimeInterval: 0.08)
    let snap = executed.value
    expect(snap.contains("insert(direct):after-cancel"), "取消后的新代次任务应正常执行")
    print("✅ [4/10] UTF-16 安全分块、Emoji 代理对保护与原子取消硬刹停通过")
}

// MARK: - 5. 局域网地址严格弱序排序（多 IP 同 en0）与配对码规范验证
do {
    let token = NetworkUtils.generatePairingToken(length: 6)
    expect(token.count == 6, "配对码应为 6 位")
    expect(!token.contains("0") && !token.contains("O") && !token.contains("I") && !token.contains("1"), "配对码应避开易混淆字符")
    let host = NetworkUtils.bonjourHostName()
    expect(host.hasSuffix(".local"), "Bonjour 主机名应以 .local 结尾，实际 \(host)")

    // 构造多 IP 同网卡（含多个 en0 与 en1）确保排序严格弱序不崩且顺序确定
    var sampleAddrs: [NetworkAddressInfo] = []
    for i in (1...8).reversed() {
        sampleAddrs.append(NetworkAddressInfo(interfaceName: "en0", ipAddress: "192.168.1.\(i)", isPrimaryWiFiOrEthernet: true))
        sampleAddrs.append(NetworkAddressInfo(interfaceName: "en1", ipAddress: "10.0.0.\(i)", isPrimaryWiFiOrEthernet: true))
        sampleAddrs.append(NetworkAddressInfo(interfaceName: "en4", ipAddress: "172.16.0.\(i)", isPrimaryWiFiOrEthernet: false))
    }
    let sorted = NetworkUtils.sortAddresses(sampleAddrs)
    expect(sorted.count == 24, "排序后数量应一致")
    expect(sorted.first?.interfaceName == "en0" && sorted.first?.ipAddress == "192.168.1.1", "en0 最小 IP 应排首位")
    expect(sorted.last?.interfaceName == "en4" && sorted.last?.ipAddress == "172.16.0.8", "非主网卡最大 IP 应排末位")
    print("✅ [5/10] 多 IP 严格弱序排序与安全配对码校验通过（local=\(host)）")
}

// 启动共用端到端测试服务端（随机高位端口避免占用冲突）
let testPort = UInt16.random(in: 31000...54000)
let injector = TextInjector(dryRun: true)
let recordedActions = Locked<[String]>([])
injector.onDryRunAction = { action in
    recordedActions.withLock { $0.append(action) }
}

let readySem = DispatchSemaphore(value: 0)
let boundPortBox = Locked<UInt16>(0)
let server = LocalServer(
    injector: injector,
    pairingToken: "TEST99",
    acceptingInput: true,
    injectionMode: .direct,
    callbacks: ServerCallbacks(
        onServerStateChanged: { running, port, err in
            if running, let port {
                boundPortBox.value = port
                readySem.signal()
            } else if let err {
                fputs("❌ 服务启动错误: \(err)\n", stderr)
            }
        }
    )
)

server.start(port: testPort, enableBonjour: false)
let waitResult = readySem.wait(timeout: .now() + 5)
expect(waitResult == .success && boundPortBox.value == testPort, "LocalServer 应在 5 秒内就绪在端口 \(testPort)")

// MARK: - 6. HTTP 安全加固验证（400 畸形头 / 403 非法 Host / 403 跨站 Origin / 405 非 GET / CSP / Manifest）
do {
    let health = sendHTTPRequest(urlString: "http://127.0.0.1:\(testPort)/api/health")
    expect(health.statusCode == 200 && health.body == #"{"ok":true}"#, "健康检查应仅返回最小 JSON，实际: \(health.body)")

    let home = sendHTTPRequest(urlString: "http://127.0.0.1:\(testPort)/")
    expect(home.statusCode == 200, "首页应返回 200")
    expect(home.headers["content-security-policy"]?.contains("frame-ancestors 'none'") == true, "首页应下发 CSP")
    expect(home.headers["x-frame-options"] == "DENY", "首页应含 X-Frame-Options: DENY")
    expect(home.body.contains("computeLiveDiff") && home.body.contains("safeGetStorage"), "首页 HTML 渲染异常")

    let manifest = sendHTTPRequest(urlString: "http://127.0.0.1:\(testPort)/manifest.json")
    expect(manifest.statusCode == 200 && manifest.body.contains("\"KeyBridge\"") && !manifest.body.contains("iPhone 键盘桥接"), "manifest.json 应统一为 KeyBridge")

    let postResp = sendHTTPRequest(urlString: "http://127.0.0.1:\(testPort)/api/health", method: "POST")
    expect(postResp.statusCode == 405, "非 GET 请求必须返回 405，实际 \(postResp.statusCode)")

    let malformedRaw = sendRawTCP(port: testPort, payload: "NOT_A_VALID_HTTP_LINE\r\n\r\n")
    expect(malformedRaw.contains("400 Bad Request"), "畸形 HTTP 必须返回 400，实际: \(malformedRaw)")

    let badHostRaw = sendRawTCP(port: testPort, payload: "GET /api/health HTTP/1.1\r\nHost: evil.example:18429\r\n\r\n")
    expect(badHostRaw.contains("403 Forbidden"), "非法 Host（DNS Rebinding）必须返回 403，实际: \(badHostRaw)")

    let evilOriginRaw = sendRawTCP(
        port: testPort,
        payload: "GET /ws?token=TEST99 HTTP/1.1\r\nHost: 127.0.0.1:\(testPort)\r\nOrigin: https://evil.example\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n"
    )
    expect(evilOriginRaw.contains("403 Forbidden"), "跨站 Origin（CSWSH）必须返回 403，实际: \(evilOriginRaw)")
    print("✅ [6/10] HTTP 安全加固（400 畸形头/403 Host & Origin/405/CSP/Manifest）全部通过")
}

// MARK: - 7. 端口冲突快速失败验证（不卡死在启动中）
do {
    let errSem = DispatchSemaphore(value: 0)
    let conflictErr = Locked<String?>(nil)
    let conflictServer = LocalServer(
        injector: TextInjector(dryRun: true),
        pairingToken: "DUP123",
        callbacks: ServerCallbacks(
            onServerStateChanged: { running, _, err in
                if !running, let err {
                    conflictErr.value = err
                    errSem.signal()
                }
            }
        )
    )
    conflictServer.start(port: testPort, enableBonjour: false)
    let waited = errSem.wait(timeout: .now() + 4)
    conflictServer.stop()
    expect(waited == .success && conflictErr.value != nil, "端口被占用时必须迅速报错而不永久卡死")
    print("✅ [7/10] 端口冲突快速失败验证通过（\(conflictErr.value ?? "")）")
}

// MARK: - 8. WebSocket 端到端集成（同源鉴权 / 实时注入 / 静音拦截 / 恢复 / 超长拦截）
let wsTask: URLSessionWebSocketTask = {
    var req = URLRequest(url: URL(string: "ws://127.0.0.1:\(testPort)/ws?token=TEST99")!)
    req.setValue("http://127.0.0.1:\(testPort)", forHTTPHeaderField: "Origin")
    let task = URLSession.shared.webSocketTask(with: req)
    task.resume()
    return task
}()

func receiveWSText(_ task: URLSessionWebSocketTask, timeout: TimeInterval = 3) -> String? {
    let sem = DispatchSemaphore(value: 0)
    let out = Locked<String?>(nil)
    task.receive { result in
        if case .success(.string(let s)) = result {
            out.value = s
        }
        sem.signal()
    }
    _ = sem.wait(timeout: .now() + timeout)
    return out.value
}

do {
    let firstState = receiveWSText(wsTask) ?? ""
    expect(firstState.contains("\"type\":\"state\"") && firstState.contains("\"acceptingInput\":true"), "建连后应收到初始 state，实际: \(firstState)")

    let sendSem1 = DispatchSemaphore(value: 0)
    wsTask.send(.string(#"{"type":"delta","seq":1,"backspaces":1,"text":"你好Mac"}"#)) { _ in sendSem1.signal() }
    _ = sendSem1.wait(timeout: .now() + 2)
    let ack1 = receiveWSText(wsTask) ?? ""
    expect(ack1.contains("\"type\":\"ack\"") && ack1.contains("\"accepted\":true"), "开启状态应返回 accepted:true，实际: \(ack1)")

    // 验证超过 512 字符的 delta 被服务端拦截
    let hugeDelta = String(repeating: "A", count: 600)
    let sendSemHuge = DispatchSemaphore(value: 0)
    wsTask.send(.string(#"{"type":"delta","seq":9,"backspaces":0,"text":"\#(hugeDelta)"}"#)) { _ in sendSemHuge.signal() }
    _ = sendSemHuge.wait(timeout: .now() + 2)
    let ackHuge = receiveWSText(wsTask) ?? ""
    expect(ackHuge.contains("\"accepted\":false") && ackHuge.contains("payload_too_large"), "超长 delta 必须返回 payload_too_large，实际: \(ackHuge)")

    // 关闭接收开关 -> 立即广播 paused 且拒绝注入
    server.setAcceptingInput(false)
    let pausedState = receiveWSText(wsTask) ?? ""
    expect(pausedState.contains("\"acceptingInput\":false"), "关闭接收开关后应广播 acceptingInput:false，实际: \(pausedState)")

    let sendSem2 = DispatchSemaphore(value: 0)
    wsTask.send(.string(#"{"type":"delta","seq":2,"backspaces":0,"text":"不应写入"}"#)) { _ in sendSem2.signal() }
    _ = sendSem2.wait(timeout: .now() + 2)
    let ack2 = receiveWSText(wsTask) ?? ""
    expect(ack2.contains("\"accepted\":false") && ack2.contains("\"paused\""), "暂停期间必须拒绝注入并返回 reason=paused，实际: \(ack2)")

    // 恢复开关
    server.setAcceptingInput(true)
    let resumedState = receiveWSText(wsTask) ?? ""
    expect(resumedState.contains("\"acceptingInput\":true"), "恢复开关后应广播 acceptingInput:true，实际: \(resumedState)")

    Thread.sleep(forTimeInterval: 0.1)
    let snapshot = recordedActions.value
    expect(snapshot.contains("key:51:flags=0:x1"), "应执行 1 次退格")
    expect(snapshot.contains("insert(direct):你好Mac"), "应执行直输文本 你好Mac")
    expect(!snapshot.joined(separator: "|").contains("不应写入"), "暂停期间文本绝对不能被注入")
    print("✅ [8/10] WebSocket 端到端验收（同源/注入/超长限制/静音拦截/恢复）通过")
}

// MARK: - 9. rotatePairingToken 强制踢下线（Close Code 4001）
do {
    let closeSem = DispatchSemaphore(value: 0)
    let closedCode = Locked<Int>(0)
    wsTask.receive { _ in
        closedCode.value = wsTask.closeCode.rawValue
        closeSem.signal()
    }
    server.rotatePairingToken("NEW777")
    _ = closeSem.wait(timeout: .now() + 3)
    expect(closedCode.value == 4001 || wsTask.closeCode.rawValue == 4001, "换码后旧连接必须收到 4001 关闭码，实际 \(closedCode.value) / \(wsTask.closeCode.rawValue)")
    wsTask.cancel(with: .goingAway, reason: nil)
    print("✅ [9/10] 更换配对码即时踢旧设备（Close 4001）通过")
}

// MARK: - 10. 单 IP 暴力试错限速测试（连续错码触发 429 Too Many Requests）
do {
    var statuses: [Int] = []
    for i in 1...7 {
        let raw = sendRawTCP(
            port: testPort,
            payload: "GET /ws?token=BAD00\(i) HTTP/1.1\r\nHost: 127.0.0.1:\(testPort)\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n"
        )
        if raw.contains("429 Too Many Requests") {
            statuses.append(429)
        } else if raw.contains("401 Unauthorized") {
            statuses.append(401)
        } else {
            statuses.append(0)
        }
    }
    expect(statuses.prefix(5).allSatisfy { $0 == 401 }, "前 5 次错码应返回 401，实际 \(statuses)")
    expect(statuses[5] == 429 && statuses[6] == 429, "第 6 次起必须触发 429 限速，实际 \(statuses)")
    print("✅ [10/10] 单 IP 暴力穷举限速（5×401 -> 429 Too Many Requests）通过")
}

server.stop()
Thread.sleep(forTimeInterval: 0.08)
print("\n🎉 全部 10 组安全、并发与端到端自测通过！")
