import Foundation
import KeyBridgeCore

/// 轻量断言工具（独立运行，不依赖 Xcode XCTest）
func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("❌ FAILED: \(message)\n", stderr)
        exit(1)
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

// MARK: - 1. RFC 6455 握手计算验证
do {
    let accept = WebSocketCodec.computeAcceptKey(for: "dGhlIHNhbXBsZSBub25jZQ==")
    expect(accept == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=", "RFC 6455 官方 Accept 测试向量不匹配: \(accept)")
    print("✅ [1/6] RFC 6455 Sec-WebSocket-Accept 向量校验通过")
}

// MARK: - 2. 常量时间 Token 校验与 HTTP 请求解析
do {
    expect(WebSocketCodec.constantTimeEquals("ABC123", "ABC123"), "相同 Token 应匹配")
    expect(!WebSocketCodec.constantTimeEquals("ABC123", "ABC124"), "不同 Token 不应匹配")
    expect(!WebSocketCodec.constantTimeEquals("", ""), "空 Token 不应匹配")
    expect(!WebSocketCodec.constantTimeEquals("ABC", "ABCD"), "长度不同不应匹配")

    let rawHTTP = "GET /ws?token=XYZ789 HTTP/1.1\r\nHost: 192.168.1.2:18429\r\nUpgrade: websocket\r\nConnection: keep-alive, Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\nEXTRA"
    let parsed = WebSocketCodec.parseHTTPRequest(from: Data(rawHTTP.utf8))
    expect(parsed != nil, "应正确解析 HTTP 请求")
    let (req, offset) = parsed!
    expect(req.path == "/ws", "路径应为 /ws")
    expect(req.queryItems["token"] == "XYZ789", "应解析 query token")
    expect(req.isWebSocketUpgrade, "应识别为 WebSocket 升级请求")
    let leftover = String(data: Data(rawHTTP.utf8).dropFirst(offset), encoding: .utf8)
    expect(leftover == "EXTRA", "应准确保留头部之后的粘包数据")
    print("✅ [2/6] HTTP 升级解析与安全 Token 比对通过")
}

// MARK: - 3. WebSocket 帧解码（半包、粘包、分片、穿插 Ping、超 125B 中文 + Emoji）
do {
    let decoder = WebSocketFrameDecoder(requireMask: true)
    let longChinese = String(repeating: "你好世界🚀👨‍👩‍👧‍👦测试", count: 20)
    let longBytes = Data(longChinese.utf8)
    expect(longBytes.count > 126, "测试载荷应触发 16-bit 扩展长度帧")

    let part1 = longBytes.prefix(80)
    let part2 = longBytes.dropFirst(80)

    var stream = Data()
    stream.append(makeMaskedClientFrame(opcode: 0x01, payload: Data(part1), fin: false))
    // 分片中间穿插控制帧 Ping（RFC 6455 合法行为）
    stream.append(makeMaskedClientFrame(opcode: 0x09, payload: Data("ping!".utf8), fin: true))
    stream.append(makeMaskedClientFrame(opcode: 0x00, payload: Data(part2), fin: true))
    stream.append(makeMaskedClientFrame(opcode: 0x08, payload: Data([0x03, 0xE8]), fin: true))

    // 逐 7 字节模拟任意 TCP 半包拆包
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
    print("✅ [3/6] WebSocket 帧流式解码（半包/分片/穿插控制帧/长中文 Emoji）通过")
}

// MARK: - 4. CGEvent Unicode 安全分块测试（防 20 UTF-16 截断 & 防拆断 Emoji 代理对）
do {
    let sample = "今天在iPhone上打字同步到Mac电脑🚀🎉👨‍👩‍👧‍👦Hello World 1234567890！中文标点，测试。"
    let chunks = TextInjector.splitIntoUnicodeChunks(sample, maxUTF16Units: 16)
    expect(chunks.count >= 3, "长文本应被切分为多个安全块")

    var rebuilt = ""
    for chunk in chunks {
        expect(chunk.count <= 16, "单块 UTF-16 码元不应超过 16，实际 \(chunk.count)")
        // 若拆断 UTF-16 代理对，String(utf16CodeUnits:) 会产生 U+FFFD 替换字符
        let piece = String(utf16CodeUnits: chunk, count: chunk.count)
        expect(!piece.contains("\u{FFFD}"), "分块不得拆碎 UTF-16 代理对")
        rebuilt += piece
    }
    expect(rebuilt == sample, "分块重组后必须与原文完全一致")
    print("✅ [4/6] CGEvent UTF-16 安全分块与 Emoji 代理对保护通过（共 \(chunks.count) 块）")
}

// MARK: - 5. 局域网地址与配对码工具验证
do {
    let token = NetworkUtils.generatePairingToken(length: 6)
    expect(token.count == 6, "配对码应为 6 位")
    expect(!token.contains("0") && !token.contains("O") && !token.contains("I") && !token.contains("1"), "配对码应避开易混淆字符")
    let host = NetworkUtils.bonjourHostName()
    expect(host.hasSuffix(".local"), "Bonjour 主机名应以 .local 结尾，实际 \(host)")
    print("✅ [5/6] 网络工具与安全配对码校验通过（local=\(host), ip=\(NetworkUtils.primaryLocalIPv4() ?? "none")）")
}

// MARK: - 6. LocalServer 端到端集成测试（dryRun 模式，不触碰真实桌面输入）
do {
    let injector = TextInjector(dryRun: true)
    let lock = NSLock()
    var recordedActions: [String] = []
    injector.onDryRunAction = { action in
        lock.lock()
        recordedActions.append(action)
        lock.unlock()
    }

    final class Box<T>: @unchecked Sendable {
        var value: T
        init(_ value: T) { self.value = value }
    }

    let readySem = DispatchSemaphore(value: 0)
    let boundPortBox = Box<UInt16>(0)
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

    // 绑定随机高位测试端口
    let testPort: UInt16 = 19847
    server.start(port: testPort, enableBonjour: false)
    let waitResult = readySem.wait(timeout: .now() + 5)
    expect(waitResult == .success && boundPortBox.value == testPort, "LocalServer 应在 5 秒内就绪在端口 \(testPort)")

    // 验证 HTTP 首页与健康检查
    let healthURL = URL(string: "http://127.0.0.1:\(testPort)/api/health")!
    let healthData = try Data(contentsOf: healthURL)
    let healthText = String(data: healthData, encoding: .utf8) ?? ""
    expect(healthText.contains("\"ok\":true"), "健康检查响应异常: \(healthText)")

    let pageData = try Data(contentsOf: URL(string: "http://127.0.0.1:\(testPort)/")!)
    let pageHTML = String(data: pageData, encoding: .utf8) ?? ""
    expect(pageHTML.contains("computeLiveDiff") && pageHTML.contains("iPhone"), "首页 HTML 渲染异常")

    // 使用原生 URLSessionWebSocketTask 验证鉴权拒绝 + 合法连接 + 暂停开关硬拦截
    let badSem = DispatchSemaphore(value: 0)
    var badStatusCode = 0
    let badReq = URLRequest(url: URL(string: "http://127.0.0.1:\(testPort)/ws?token=WRONG1")!)
    var upgradeReq = badReq
    upgradeReq.setValue("websocket", forHTTPHeaderField: "Upgrade")
    upgradeReq.setValue("Upgrade", forHTTPHeaderField: "Connection")
    upgradeReq.setValue("dGhlIHNhbXBsZSBub25jZQ==", forHTTPHeaderField: "Sec-WebSocket-Key")
    upgradeReq.setValue("13", forHTTPHeaderField: "Sec-WebSocket-Version")

    URLSession.shared.dataTask(with: upgradeReq) { _, resp, _ in
        badStatusCode = (resp as? HTTPURLResponse)?.statusCode ?? 0
        badSem.signal()
    }.resume()
    _ = badSem.wait(timeout: .now() + 3)
    expect(badStatusCode == 401, "错误 Token 升级 WebSocket 必须返回 401，实际 \(badStatusCode)")

    // 建立合法 WebSocket 连接
    let wsTask = URLSession.shared.webSocketTask(with: URL(string: "ws://127.0.0.1:\(testPort)/ws?token=TEST99")!)
    wsTask.resume()

    func receiveText(timeout: TimeInterval = 3) -> String? {
        let sem = DispatchSemaphore(value: 0)
        var out: String?
        wsTask.receive { result in
            if case .success(.string(let s)) = result {
                out = s
            }
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + timeout)
        return out
    }

    // 1) 首条应收到 state(acceptingInput: true)
    let firstState = receiveText() ?? ""
    expect(firstState.contains("\"type\":\"state\"") && firstState.contains("\"acceptingInput\":true"), "建连后应收到初始 state，实际: \(firstState)")

    // 2) 发送 delta 实时输入
    let sendSem1 = DispatchSemaphore(value: 0)
    wsTask.send(.string(#"{"type":"delta","seq":1,"backspaces":1,"text":"你好Mac"}"#)) { _ in sendSem1.signal() }
    _ = sendSem1.wait(timeout: .now() + 2)
    let ack1 = receiveText() ?? ""
    expect(ack1.contains("\"type\":\"ack\"") && ack1.contains("\"accepted\":true"), "开启状态应返回 accepted:true，实际: \(ack1)")

    // 3) Mac 端关闭接收开关 -> 客户端应立刻收到 paused 状态，且后续输入被硬拦截
    server.setAcceptingInput(false)
    let pausedState = receiveText() ?? ""
    expect(pausedState.contains("\"acceptingInput\":false"), "关闭接收开关后应广播 acceptingInput:false，实际: \(pausedState)")

    let sendSem2 = DispatchSemaphore(value: 0)
    wsTask.send(.string(#"{"type":"delta","seq":2,"backspaces":0,"text":"不应写入"}"#)) { _ in sendSem2.signal() }
    _ = sendSem2.wait(timeout: .now() + 2)
    let ack2 = receiveText() ?? ""
    expect(ack2.contains("\"accepted\":false") && ack2.contains("\"paused\""), "暂停期间必须拒绝注入并返回 reason=paused，实际: \(ack2)")

    // 4) 重新打开接收开关 -> 恢复正常
    server.setAcceptingInput(true)
    let resumedState = receiveText() ?? ""
    expect(resumedState.contains("\"acceptingInput\":true"), "恢复开关后应广播 acceptingInput:true，实际: \(resumedState)")

    // 等待异步 dryRun 队列排空
    usleep(100_000)
    lock.lock()
    let snapshot = recordedActions
    lock.unlock()
    expect(snapshot.contains("key:51:flags=0:x1"), "应执行 1 次退格")
    expect(snapshot.contains("insert(direct):你好Mac"), "应执行直输文本 你好Mac")
    expect(!snapshot.joined(separator: "|").contains("不应写入"), "暂停期间文本绝对不能被注入")

    wsTask.cancel(with: .goingAway, reason: nil)
    server.stop()
    usleep(80_000)
    print("✅ [6/6] LocalServer 端到端集成验收（HTTP/401鉴权/WS/实时开关拦截/恢复）全部通过！")
}

print("\n🎉 全部 6 组核心自测通过！")
