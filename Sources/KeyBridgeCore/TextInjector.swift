import Foundation
import CoreGraphics
import ApplicationServices
import AppKit

/// 负责将文本与按键事件可靠注入到 macOS 当前聚焦应用的双引擎注入器
public final class TextInjector: @unchecked Sendable {
    /// 专用串行队列，保证退格、文本、回车严格按到达顺序执行，不乱序
    private let queue = DispatchQueue(label: "com.iphonekeybridge.textinjector", qos: .userInteractive)

    /// 剪贴板兼容模式下的暂存状态（仅在主线程读写）
    private var pendingPasteboardSnapshot: [[(NSPasteboard.PasteboardType, Data)]]?
    private var lastInjectedPasteboardChangeCount: Int?
    private var pendingRestoreWorkItem: DispatchWorkItem?

    /// 是否允许真实发送系统按键（供单元测试关闭物理注入，默认 true）
    public let dryRun: Bool
    /// 干跑记录器（测试用）
    public var onDryRunAction: ((String) -> Void)?

    public init(dryRun: Bool = false) {
        self.dryRun = dryRun
    }

    // MARK: - 辅助功能权限检查

    /// 检查当前进程是否已获得 macOS 辅助功能权限
    /// - Parameter prompt: 为 true 时弹出系统授权引导对话框（仅在用户主动点击按钮时传 true）
    public static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            let options = [key: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        } else {
            return AXIsProcessTrusted()
        }
    }

    /// 打开系统设置 -> 隐私与安全性 -> 辅助功能
    public static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - 分块纯函数（可单元测试）

    /// 将任意 Unicode 字符串按安全块大小切分为 UTF-16 码元数组
    /// - 遵循 macOS CGEventKeyboardSetUnicodeString 不超过 20 UTF-16 code units 的隐性限制（默认 16 留出余量）
    /// - 严格按 Swift Character（扩展字素簇）边界切分，绝不拆碎 Emoji 代理对或 ZWJ 组合字素
    public static func splitIntoUnicodeChunks(_ text: String, maxUTF16Units: Int = 16) -> [[UInt16]] {
        let limit = max(2, min(maxUTF16Units, 20))
        var chunks: [[UInt16]] = []
        var current: [UInt16] = []

        for character in text {
            let units = Array(character.utf16)
            if units.count <= limit {
                if !current.isEmpty && current.count + units.count > limit {
                    chunks.append(current)
                    current = []
                }
                current.append(contentsOf: units)
            } else {
                // 极端超长 ZWJ 组合（罕见 > 16 UTF-16 units）：按 UnicodeScalar 切分，避免拆断代理对
                if !current.isEmpty {
                    chunks.append(current)
                    current = []
                }
                for scalar in character.unicodeScalars {
                    let scalarUnits = Array(scalar.utf16)
                    if !current.isEmpty && current.count + scalarUnits.count > limit {
                        chunks.append(current)
                        current = []
                    }
                    current.append(contentsOf: scalarUnits)
                }
            }
        }

        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks
    }

    // MARK: - 公开注入 API

    /// 执行一次实时 Diff 增量操作：先退格 N 次，再插入新文本
    public func applyDelta(backspaces: Int, text: String, mode: InjectionMode) {
        let safeBackspaces = max(0, min(backspaces, 200))
        queue.async { [weak self] in
            guard let self else { return }
            if safeBackspaces > 0 {
                self.sendKeyCodeSync(51, flags: [], repeatCount: safeBackspaces) // kVK_Delete
            }
            if !text.isEmpty {
                self.insertTextSync(text, mode: mode)
            }
        }
    }

    /// 直接插入文本，可选在末尾按一次回车
    public func insertText(_ text: String, mode: InjectionMode, submit: Bool = false) {
        queue.async { [weak self] in
            guard let self else { return }
            if !text.isEmpty {
                self.insertTextSync(text, mode: mode)
            }
            if submit {
                usleep(12_000)
                self.sendKeyCodeSync(36, flags: [], repeatCount: 1) // kVK_Return
            }
        }
    }

    /// 发送特殊控制键 / 组合快捷键
    public func sendSpecialKey(_ key: SpecialKey, repeatCount: Int = 1) {
        let safeRepeat = max(1, min(repeatCount, 50))
        queue.async { [weak self] in
            guard let self else { return }
            let (keyCode, flags) = Self.virtualKeyMapping(for: key)
            self.sendKeyCodeSync(keyCode, flags: flags, repeatCount: safeRepeat)
        }
    }

    // MARK: - 内部同步实现

    private func insertTextSync(_ text: String, mode: InjectionMode) {
        if dryRun {
            onDryRunAction?("insert(\(mode.rawValue)):\(text)")
            return
        }

        switch mode {
        case .direct:
            insertViaCGEventDirect(text)
        case .clipboard:
            insertViaIsolatedClipboard(text)
        }
    }

    /// 引擎 1：直输模式（不触碰剪贴板，按控制符分段 + <=16 UTF-16 安全分块 + keyUp 不附带 Unicode 防重复）
    private func insertViaCGEventDirect(_ text: String) {
        // 规范化 CRLF -> LF
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var buffer = ""
        let flushBuffer = { [self] in
            guard !buffer.isEmpty else { return }
            self.postUnicodeTextChunks(buffer)
            buffer = ""
        }

        for ch in normalized {
            if ch == "\n" {
                flushBuffer()
                sendKeyCodeSync(36, flags: [], repeatCount: 1) // kVK_Return
            } else if ch == "\t" {
                flushBuffer()
                sendKeyCodeSync(48, flags: [], repeatCount: 1) // kVK_Tab
            } else {
                buffer.append(ch)
            }
        }
        flushBuffer()
    }

    private func postUnicodeTextChunks(_ text: String) {
        let chunks = Self.splitIntoUnicodeChunks(text, maxUTF16Units: 16)
        let source = CGEventSource(stateID: .hidSystemState)

        for (index, chunk) in chunks.enumerated() {
            guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
                continue
            }

            // 清空修饰键，防止物理键盘残留状态干扰
            keyDown.flags = []
            keyUp.flags = []

            // 关键坑点修复：只在 keyDown 附带 Unicode 载荷，keyUp 保持为空，避免 Electron/Chromium 重复打字
            chunk.withUnsafeBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return }
                keyDown.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: base)
            }

            keyDown.post(tap: .cgSessionEventTap)
            usleep(1_500)
            keyUp.post(tap: .cgSessionEventTap)

            if index + 1 < chunks.count {
                usleep(4_500)
            }
        }
    }

    /// 引擎 2：兼容模式（本地隔离剪贴板 + 临时标记 + Cmd+V + 延迟无痕还原）
    private func insertViaIsolatedClipboard(_ text: String) {
        let semaphore = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                semaphore.signal()
                return
            }
            let pasteboard = NSPasteboard.general

            // 取消上一次尚未执行的恢复任务，保持最初快照不丢失
            self.pendingRestoreWorkItem?.cancel()
            self.pendingRestoreWorkItem = nil

            if self.pendingPasteboardSnapshot == nil {
                self.pendingPasteboardSnapshot = Self.snapshotPasteboard(pasteboard)
            }

            // 尽量限制为本机可见（减少触发通用剪贴板同步的概率）并标记为瞬态自动生成内容（防止污染第三方剪贴板历史）
            pasteboard.prepareForNewContents(with: .currentHostOnly)
            pasteboard.setString(text, forType: .string)
            pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
            pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"))

            let injectedChangeCount = pasteboard.changeCount
            self.lastInjectedPasteboardChangeCount = injectedChangeCount
            semaphore.signal()
        }
        semaphore.wait()

        // 短暂等待剪贴板就绪后发送 Cmd+V
        usleep(12_000)
        sendKeyCodeSync(9, flags: .maskCommand, repeatCount: 1) // kVK_ANSI_V

        // 排期延迟还原原始剪贴板
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let expectedChangeCount = self.lastInjectedPasteboardChangeCount
            let workItem = DispatchWorkItem { [weak self] in
                guard let self else { return }
                let pasteboard = NSPasteboard.general
                defer {
                    self.pendingPasteboardSnapshot = nil
                    self.lastInjectedPasteboardChangeCount = nil
                    self.pendingRestoreWorkItem = nil
                }
                guard let snapshot = self.pendingPasteboardSnapshot,
                      let expected = expectedChangeCount,
                      pasteboard.changeCount == expected else {
                    // 用户在间隙自己复制了新内容，绝不覆盖用户的新剪贴板
                    return
                }
                Self.restorePasteboard(pasteboard, from: snapshot)
            }
            self.pendingRestoreWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: workItem)
        }
    }

    private static func snapshotPasteboard(_ pasteboard: NSPasteboard) -> [[(NSPasteboard.PasteboardType, Data)]] {
        guard let items = pasteboard.pasteboardItems else { return [] }
        var snapshot: [[(NSPasteboard.PasteboardType, Data)]] = []
        for item in items {
            var pairs: [(NSPasteboard.PasteboardType, Data)] = []
            for type in item.types {
                if let data = item.data(forType: type) {
                    pairs.append((type, data))
                }
            }
            if !pairs.isEmpty {
                snapshot.append(pairs)
            }
        }
        return snapshot
    }

    private static func restorePasteboard(
        _ pasteboard: NSPasteboard,
        from snapshot: [[(NSPasteboard.PasteboardType, Data)]]
    ) {
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        guard !snapshot.isEmpty else { return }
        var restoredItems: [NSPasteboardItem] = []
        for entry in snapshot {
            let item = NSPasteboardItem()
            for (type, data) in entry {
                item.setData(data, forType: type)
            }
            restoredItems.append(item)
        }
        pasteboard.writeObjects(restoredItems)
    }

    private func sendKeyCodeSync(_ keyCode: CGKeyCode, flags: CGEventFlags, repeatCount: Int) {
        if dryRun {
            onDryRunAction?("key:\(keyCode):flags=\(flags.rawValue):x\(repeatCount)")
            return
        }

        let source = CGEventSource(stateID: .hidSystemState)
        for i in 0..<repeatCount {
            guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
                continue
            }
            keyDown.flags = flags
            keyUp.flags = flags
            keyDown.post(tap: .cgSessionEventTap)
            usleep(2_000)
            keyUp.post(tap: .cgSessionEventTap)
            if i + 1 < repeatCount {
                usleep(4_000)
            }
        }
    }

    /// macOS 虚拟键码映射（Carbon HIToolbox 标准值）
    public static func virtualKeyMapping(for key: SpecialKey) -> (CGKeyCode, CGEventFlags) {
        switch key {
        case .enter:
            return (36, [])                                    // kVK_Return
        case .shiftEnter:
            return (36, .maskShift)                            // Shift + Return
        case .cmdEnter:
            return (36, .maskCommand)                          // Command + Return
        case .backspace:
            return (51, [])                                    // kVK_Delete
        case .forwardDelete:
            return (117, [])                                   // kVK_ForwardDelete
        case .tab:
            return (48, [])                                    // kVK_Tab
        case .escape:
            return (53, [])                                    // kVK_Escape
        case .space:
            return (49, [])                                    // kVK_Space
        case .left:
            return (123, [])                                   // kVK_LeftArrow
        case .right:
            return (124, [])                                   // kVK_RightArrow
        case .down:
            return (125, [])                                   // kVK_DownArrow
        case .up:
            return (126, [])                                   // kVK_UpArrow
        case .cmdZ:
            return (6, .maskCommand)                           // kVK_ANSI_Z
        case .cmdShiftZ:
            return (6, [.maskCommand, .maskShift])
        case .cmdA:
            return (0, .maskCommand)                           // kVK_ANSI_A
        case .cmdC:
            return (8, .maskCommand)                           // kVK_ANSI_C
        case .cmdV:
            return (9, .maskCommand)                           // kVK_ANSI_V
        }
    }
}
