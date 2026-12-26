import Foundation

/// 文本注入引擎模式
public enum InjectionMode: String, Codable, CaseIterable, Sendable {
    /// 直接通过 CGEvent Unicode 分块注入（不碰剪贴板，避免通用剪贴板污染）
    case direct
    /// 兼容模式：通过本地隔离剪贴板 + Cmd+V 注入并在完成后还原原剪贴板
    case clipboard

    public var displayName: String {
        switch self {
        case .direct:
            return "直输模式（不碰剪贴板）"
        case .clipboard:
            return "兼容模式（临时粘贴）"
        }
    }

    public var shortName: String {
        switch self {
        case .direct:
            return "直输"
        case .clipboard:
            return "兼容粘贴"
        }
    }
}

/// 特殊控制键与快捷键
public enum SpecialKey: String, Codable, Sendable {
    case enter
    case shiftEnter = "shift_enter"
    case cmdEnter = "cmd_enter"
    case backspace
    case forwardDelete = "forward_delete"
    case tab
    case escape
    case space
    case left
    case right
    case up
    case down
    case cmdZ = "cmd_z"
    case cmdShiftZ = "cmd_shift_z"
    case cmdA = "cmd_a"
    case cmdC = "cmd_c"
    case cmdV = "cmd_v"
}

/// iPhone -> Mac 的 WebSocket 消息
public struct ClientMessage: Codable, Sendable {
    public let type: String
    public let seq: Int?
    public let backspaces: Int?
    public let text: String?
    public let submit: Bool?
    public let key: SpecialKey?
    public let repeatCount: Int?
    public let ts: Double?
    public let deviceName: String?

    public init(
        type: String,
        seq: Int? = nil,
        backspaces: Int? = nil,
        text: String? = nil,
        submit: Bool? = nil,
        key: SpecialKey? = nil,
        repeatCount: Int? = nil,
        ts: Double? = nil,
        deviceName: String? = nil
    ) {
        self.type = type
        self.seq = seq
        self.backspaces = backspaces
        self.text = text
        self.submit = submit
        self.key = key
        self.repeatCount = repeatCount
        self.ts = ts
        self.deviceName = deviceName
    }
}

/// Mac -> iPhone 的状态同步消息
public struct ServerStateMessage: Codable, Sendable {
    public let type: String
    public let acceptingInput: Bool
    public let injectionMode: String
    public let accessibilityGranted: Bool
    public let hostName: String
    public let connectedCount: Int

    public init(
        acceptingInput: Bool,
        injectionMode: InjectionMode,
        accessibilityGranted: Bool,
        hostName: String,
        connectedCount: Int
    ) {
        self.type = "state"
        self.acceptingInput = acceptingInput
        self.injectionMode = injectionMode.rawValue
        self.accessibilityGranted = accessibilityGranted
        self.hostName = hostName
        self.connectedCount = connectedCount
    }
}

/// Mac -> iPhone 的操作回执
public struct ServerAckMessage: Codable, Sendable {
    public let type: String
    public let seq: Int?
    public let accepted: Bool
    public let reason: String?

    public init(seq: Int?, accepted: Bool, reason: String? = nil) {
        self.type = "ack"
        self.seq = seq
        self.accepted = accepted
        self.reason = reason
    }
}

/// Mac -> iPhone 的心跳延迟响应
public struct ServerPongMessage: Codable, Sendable {
    public let type: String
    public let ts: Double?

    public init(ts: Double?) {
        self.type = "pong"
        self.ts = ts
    }
}
