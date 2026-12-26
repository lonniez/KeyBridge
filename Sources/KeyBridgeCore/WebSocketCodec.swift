import Foundation
import CryptoKit

/// 解析后的 HTTP 请求头
public struct ParsedHTTPRequest: Sendable {
    public let method: String
    public let rawTarget: String
    public let path: String
    public let queryItems: [String: String]
    public let headers: [String: String]

    public var isWebSocketUpgrade: Bool {
        let upgrade = headers["upgrade"]?.lowercased() ?? ""
        let connection = headers["connection"]?.lowercased() ?? ""
        let version = headers["sec-websocket-version"] ?? ""
        return method.uppercased() == "GET"
            && upgrade == "websocket"
            && connection.contains("upgrade")
            && version == "13"
            && headers["sec-websocket-key"] != nil
    }
}

/// HTTP 头部解析结果：严格区分数据未收齐与格式畸形
public enum HTTPParseResult: Sendable {
    case incomplete
    case parsed(ParsedHTTPRequest, Int)
    case malformed
}

/// 解析后的 WebSocket 消息
public enum WebSocketFrameEvent: Sendable, Equatable {
    case text(String)
    case binary(Data)
    case ping(Data)
    case pong(Data)
    case close(code: UInt16?, reason: String?)
}

public enum WebSocketCodecError: Error, Equatable {
    case protocolViolation(String)
    case payloadTooLarge
    case invalidUTF8
}

/// RFC 6455 HTTP 握手与帧编解码工具
public enum WebSocketCodec {
    private static let websocketGUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
    public static let maxPayloadBytes = 64 * 1024

    /// 常量时间字符串比对，用于校验配对码 Token
    public static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count, !a.isEmpty else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count {
            diff |= a[i] ^ b[i]
        }
        return diff == 0
    }

    /// 解析 HTTP 请求头，区分未收齐 (.incomplete) 与畸形报文 (.malformed)
    public static func parseHTTPRequestResult(from data: Data) -> HTTPParseResult {
        let separator = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n
        guard let range = data.range(of: separator) else {
            return .incomplete
        }
        let headerData = data.subdata(in: data.startIndex..<range.lowerBound)
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            return .malformed
        }
        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first, !requestLine.isEmpty else {
            return .malformed
        }
        let parts = requestLine.split(separator: " ", maxSplits: 2)
        guard parts.count >= 2 else {
            return .malformed
        }
        let method = String(parts[0])
        let rawTarget = String(parts[1])
        guard rawTarget.hasPrefix("/") else {
            return .malformed
        }

        // 拆解 path 与 query
        var path = rawTarget
        var queryItems: [String: String] = [:]
        if let qIdx = rawTarget.firstIndex(of: "?") {
            path = String(rawTarget[..<qIdx])
            let queryStr = String(rawTarget[rawTarget.index(after: qIdx)...])
            for pair in queryStr.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if let rawKey = kv.first {
                    let key = String(rawKey).removingPercentEncoding ?? String(rawKey)
                    let value = kv.count > 1 ? (String(kv[1]).removingPercentEncoding ?? String(kv[1])) : ""
                    queryItems[key] = value
                }
            }
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[name] = value
            }
        }

        let request = ParsedHTTPRequest(
            method: method,
            rawTarget: rawTarget,
            path: path,
            queryItems: queryItems,
            headers: headers
        )
        return .parsed(request, range.upperBound - data.startIndex)
    }

    /// 兼容旧签名的便捷包装
    public static func parseHTTPRequest(from data: Data) -> (ParsedHTTPRequest, Int)? {
        if case .parsed(let req, let offset) = parseHTTPRequestResult(from: data) {
            return (req, offset)
        }
        return nil
    }

    /// 计算 RFC 6455 Sec-WebSocket-Accept
    public static func computeAcceptKey(for clientKey: String) -> String {
        let combined = clientKey.trimmingCharacters(in: .whitespacesAndNewlines) + websocketGUID
        let digest = Insecure.SHA1.hash(data: Data(combined.utf8))
        return Data(digest).base64EncodedString()
    }

    /// 构建 HTTP 101 Switching Protocols 响应
    public static func makeHandshakeResponse(for clientKey: String) -> Data {
        let accept = computeAcceptKey(for: clientKey)
        let response =
            "HTTP/1.1 101 Switching Protocols\r\n" +
            "Upgrade: websocket\r\n" +
            "Connection: Upgrade\r\n" +
            "Sec-WebSocket-Accept: \(accept)\r\n\r\n"
        return Data(response.utf8)
    }

    /// 构建带现代安全响应头的标准 HTTP 响应
    public static func makeHTTPResponse(
        status: String = "200 OK",
        contentType: String = "text/plain; charset=utf-8",
        body: Data,
        extraHeaders: [String: String] = [:]
    ) -> Data {
        var header =
            "HTTP/1.1 \(status)\r\n" +
            "Content-Type: \(contentType)\r\n" +
            "Content-Length: \(body.count)\r\n" +
            "Cache-Control: no-store\r\n" +
            "X-Content-Type-Options: nosniff\r\n" +
            "X-Frame-Options: DENY\r\n" +
            "Referrer-Policy: no-referrer\r\n" +
            "Connection: close\r\n"
        for (k, v) in extraHeaders {
            header += "\(k): \(v)\r\n"
        }
        header += "\r\n"
        var out = Data(header.utf8)
        out.append(body)
        return out
    }

    /// 编码服务端下发的 WebSocket 帧（服务端按规范不加掩码）
    public static func encodeFrame(opcode: UInt8, payload: Data, fin: Bool = true) -> Data {
        var frame = Data()
        let firstByte: UInt8 = (fin ? 0x80 : 0x00) | (opcode & 0x0F)
        frame.append(firstByte)

        let len = payload.count
        if len < 126 {
            frame.append(UInt8(len))
        } else if len <= Int(UInt16.max) {
            frame.append(126)
            var be16 = UInt16(len).bigEndian
            withUnsafeBytes(of: &be16) { frame.append(contentsOf: $0) }
        } else {
            frame.append(127)
            var be64 = UInt64(len).bigEndian
            withUnsafeBytes(of: &be64) { frame.append(contentsOf: $0) }
        }

        frame.append(payload)
        return frame
    }

    public static func encodeText(_ text: String) -> Data {
        encodeFrame(opcode: 0x01, payload: Data(text.utf8))
    }

    public static func encodePing(_ payload: Data = Data()) -> Data {
        encodeFrame(opcode: 0x09, payload: payload)
    }

    public static func encodePong(_ payload: Data = Data()) -> Data {
        encodeFrame(opcode: 0x0A, payload: payload)
    }

    public static func encodeClose(code: UInt16 = 1000, reason: String = "") -> Data {
        var payload = Data()
        var beCode = code.bigEndian
        withUnsafeBytes(of: &beCode) { payload.append(contentsOf: $0) }
        payload.append(Data(reason.utf8))
        return encodeFrame(opcode: 0x08, payload: payload)
    }
}

/// 有状态的流式 WebSocket 帧解码器（处理半包、粘包与分片重组）
public final class WebSocketFrameDecoder {
    private var buffer = Data()
    private var fragmentedOpcode: UInt8?
    private var fragmentedData = Data()
    private let requireMask: Bool

    public init(requireMask: Bool = true) {
        self.requireMask = requireMask
    }

    /// 喂入新收到的字节，返回解析出的全部完整事件
    public func feed(_ chunk: Data) throws -> [WebSocketFrameEvent] {
        buffer.append(chunk)
        var events: [WebSocketFrameEvent] = []

        while true {
            guard buffer.count >= 2 else { break }

            let b0 = buffer[buffer.startIndex]
            let b1 = buffer[buffer.startIndex + 1]
            let fin = (b0 & 0x80) != 0
            let rsv = b0 & 0x70
            let opcode = b0 & 0x0F
            let masked = (b1 & 0x80) != 0
            let len7 = Int(b1 & 0x7F)

            if rsv != 0 {
                throw WebSocketCodecError.protocolViolation("Unsupported RSV bits")
            }
            if requireMask && !masked {
                throw WebSocketCodecError.protocolViolation("Client frames must be masked")
            }

            let isControl = (opcode & 0x08) != 0
            if isControl && !fin {
                throw WebSocketCodecError.protocolViolation("Control frames cannot be fragmented")
            }

            var cursor = 2
            let payloadLength: Int
            if len7 < 126 {
                payloadLength = len7
            } else if len7 == 126 {
                guard buffer.count >= cursor + 2 else { break }
                let hi = Int(buffer[buffer.startIndex + cursor])
                let lo = Int(buffer[buffer.startIndex + cursor + 1])
                payloadLength = (hi << 8) | lo
                cursor += 2
            } else {
                guard buffer.count >= cursor + 8 else { break }
                var val: UInt64 = 0
                for i in 0..<8 {
                    val = (val << 8) | UInt64(buffer[buffer.startIndex + cursor + i])
                }
                if val > UInt64(WebSocketCodec.maxPayloadBytes) {
                    throw WebSocketCodecError.payloadTooLarge
                }
                payloadLength = Int(val)
                cursor += 8
            }

            if isControl && payloadLength > 125 {
                throw WebSocketCodecError.protocolViolation("Control frame payload exceeds 125 bytes")
            }
            if payloadLength > WebSocketCodec.maxPayloadBytes {
                throw WebSocketCodecError.payloadTooLarge
            }

            let maskSize = masked ? 4 : 0
            let totalFrameSize = cursor + maskSize + payloadLength
            guard buffer.count >= totalFrameSize else {
                break // 半包，等待后续字节
            }

            let payload: Data
            if masked {
                let maskStart = buffer.startIndex + cursor
                let maskBytes = [
                    buffer[maskStart],
                    buffer[maskStart + 1],
                    buffer[maskStart + 2],
                    buffer[maskStart + 3]
                ]
                let payloadStart = maskStart + 4
                var unmasked = [UInt8](repeating: 0, count: payloadLength)
                for i in 0..<payloadLength {
                    unmasked[i] = buffer[payloadStart + i] ^ maskBytes[i & 3]
                }
                payload = Data(unmasked)
            } else {
                let payloadStart = buffer.startIndex + cursor
                payload = buffer.subdata(in: payloadStart..<(payloadStart + payloadLength))
            }

            buffer.removeFirst(totalFrameSize)

            if isControl {
                switch opcode {
                case 0x08: // Close
                    var code: UInt16?
                    var reason: String?
                    if payload.count >= 2 {
                        code = (UInt16(payload[0]) << 8) | UInt16(payload[1])
                        if payload.count > 2 {
                            reason = String(data: payload.dropFirst(2), encoding: .utf8)
                        }
                    }
                    events.append(.close(code: code, reason: reason))
                case 0x09:
                    events.append(.ping(payload))
                case 0x0A:
                    events.append(.pong(payload))
                default:
                    throw WebSocketCodecError.protocolViolation("Unknown control opcode \(opcode)")
                }
                continue
            }

            switch opcode {
            case 0x01, 0x02:
                if fragmentedOpcode != nil {
                    throw WebSocketCodecError.protocolViolation("Previous fragmented message unfinished")
                }
                if fin {
                    try events.append(Self.buildDataEvent(opcode: opcode, data: payload))
                } else {
                    fragmentedOpcode = opcode
                    fragmentedData = payload
                }
            case 0x00:
                guard let activeOpcode = fragmentedOpcode else {
                    throw WebSocketCodecError.protocolViolation("Unexpected continuation frame")
                }
                if fragmentedData.count + payload.count > WebSocketCodec.maxPayloadBytes {
                    throw WebSocketCodecError.payloadTooLarge
                }
                fragmentedData.append(payload)
                if fin {
                    let complete = fragmentedData
                    fragmentedOpcode = nil
                    fragmentedData = Data()
                    try events.append(Self.buildDataEvent(opcode: activeOpcode, data: complete))
                }
            default:
                throw WebSocketCodecError.protocolViolation("Unknown data opcode \(opcode)")
            }
        }

        return events
    }

    private static func buildDataEvent(opcode: UInt8, data: Data) throws -> WebSocketFrameEvent {
        if opcode == 0x01 {
            guard let text = String(data: data, encoding: .utf8) else {
                throw WebSocketCodecError.invalidUTF8
            }
            return .text(text)
        } else {
            return .binary(data)
        }
    }
}
