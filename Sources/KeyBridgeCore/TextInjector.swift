import Foundation
import Darwin
import CoreGraphics
@preconcurrency import ApplicationServices
@preconcurrency import Carbon
import AppKit

/// 负责将文本与按键事件可靠注入到 macOS 当前聚焦应用的双引擎注入器
/// - 支持毫秒级原子取消（按下 ⌥⌘K 或停止服务瞬间硬刹停队列）
/// - 主动检测 macOS Secure Input（密码框保护）
/// - 动态解析非 QWERTY 键盘布局（AZERTY / Dvorak / QWERTZ）下的快捷键物理键码
public final class TextInjector: @unchecked Sendable {
    /// 用于跨队列带超时回传结果的线程安全盒（防止 semaphore 超时后的潜在数据竞争）
    private final class LockedBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: T
        init(_ value: T) { self.storage = value }
        var value: T {
            get { lock.lock(); defer { lock.unlock() }; return storage }
            set { lock.lock(); storage = newValue; lock.unlock() }
        }
    }

    private let queue = DispatchQueue(label: "com.keybridge.textinjector", qos: .userInteractive)
    private let stateLock = NSLock()
    private var cancelGeneration: UInt64 = 0
    private var _onDryRunAction: (@Sendable (String) -> Void)?

    /// 剪贴板兼容模式下的暂存状态（仅在主线程读写）
    private var pendingPasteboardSnapshot: [[(NSPasteboard.PasteboardType, Data)]]?
    private var lastInjectedPasteboardChangeCount: Int?
    private var pendingRestoreWorkItem: DispatchWorkItem?

    /// 是否关闭物理系统注入（供单元测试干跑，默认 false）
    public let dryRun: Bool

    public var onDryRunAction: (@Sendable (String) -> Void)? {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return _onDryRunAction
        }
        set {
            stateLock.lock()
            _onDryRunAction = newValue
            stateLock.unlock()
        }
    }

    public init(dryRun: Bool = false) {
        self.dryRun = dryRun
    }

    // MARK: - 原子取消（配合 ⌥⌘K 静音或停服即时硬刹停）

    @discardableResult
    public func cancelPendingInjections() -> UInt64 {
        stateLock.lock()
        cancelGeneration &+= 1
        let gen = cancelGeneration
        stateLock.unlock()
        return gen
    }

    private func currentGeneration() -> UInt64 {
        stateLock.lock()
        defer { stateLock.unlock() }
        return cancelGeneration
    }

    /// 退出应用前强制同步还原未完成的剪贴板快照，避免原剪贴板丢失
    public func flushPendingPasteboardRestoreSync() {
        let block = { [self] in
            self.pendingRestoreWorkItem?.cancel()
            self.pendingRestoreWorkItem = nil
            guard let snapshot = self.pendingPasteboardSnapshot,
                  let expected = self.lastInjectedPasteboardChangeCount else {
                self.pendingPasteboardSnapshot = nil
                self.lastInjectedPasteboardChangeCount = nil
                return
            }
            let pasteboard = NSPasteboard.general
            if pasteboard.changeCount == expected {
                Self.restorePasteboard(pasteboard, from: snapshot)
            }
            self.pendingPasteboardSnapshot = nil
            self.lastInjectedPasteboardChangeCount = nil
        }
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.sync(execute: block)
        }
    }

    // MARK: - 权限与 Secure Input 检测

    public static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            let options = [key: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        } else {
            return AXIsProcessTrusted()
        }
    }

    /// 检测系统当前是否处于 macOS Secure Input 安全输入模式（例如系统密码框）
    public static func isSecureEventInputActive() -> Bool {
        IsSecureEventInputEnabled()
    }

    public static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - 分块纯函数（可单元测试）

    /// 将任意 Unicode 字符串按安全块大小切分为 UTF-16 码元数组（<= 16，避免 macOS 隐性 20 码元截断且不拆碎代理对）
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

    // MARK: - 动态键盘布局反查（支持 AZERTY / Dvorak / QWERTZ）

    /// 根据当前系统键盘布局反查拉丁字母对应的物理 CGKeyCode，避免法语 AZERTY 等布局下误触 Cmd+W / Cmd+Q
    private static func keyCodeForCurrentLayout(character: Character, fallback: CGKeyCode) -> CGKeyCode {
        let target = String(character).lowercased()
        let lookup = { () -> CGKeyCode in
            guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
                  let rawLayoutData = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
                return fallback
            }
            let dataRef = Unmanaged<CFData>.fromOpaque(rawLayoutData).takeUnretainedValue()
            guard let bytePtr = CFDataGetBytePtr(dataRef) else { return fallback }
            let layoutPtr = bytePtr.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { $0 }
            let kbdType = UInt32(LMGetKbdType())

            for code in UInt16(0)..<UInt16(128) {
                var deadKeyState: UInt32 = 0
                var chars = [UniChar](repeating: 0, count: 4)
                var actualLen = 0
                let status = UCKeyTranslate(
                    layoutPtr,
                    code,
                    UInt16(kUCKeyActionDown),
                    0,
                    kbdType,
                    OptionBits(kUCKeyTranslateNoDeadKeysBit),
                    &deadKeyState,
                    chars.count,
                    &actualLen,
                    &chars
                )
                if status == noErr, actualLen > 0 {
                    let produced = String(utf16CodeUnits: chars, count: actualLen).lowercased()
                    if produced == target {
                        return CGKeyCode(code)
                    }
                }
            }
            return fallback
        }

        if Thread.isMainThread {
            return lookup()
        }
        // TIS API 必须在主线程调用，使用短暂超时的异步回退以防阻塞
        let resolved = LockedBox<CGKeyCode>(fallback)
        let sem = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            resolved.value = lookup()
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 0.25)
        return resolved.value
    }

    // MARK: - 公开注入 API

    /// 执行一次实时 Diff 增量操作：先退格 N 次，再插入新文本
    public func applyDelta(backspaces: Int, text: String, mode: InjectionMode) {
        let safeBackspaces = max(0, min(backspaces, 200))
        let gen = currentGeneration()
        queue.async { [weak self] in
            guard let self, self.currentGeneration() == gen else { return }
            if safeBackspaces > 0 {
                self.sendKeyCodeSync(51, flags: [], repeatCount: safeBackspaces, generation: gen)
            }
            if !text.isEmpty, self.currentGeneration() == gen {
                self.insertTextSync(text, mode: mode, isDraftParagraph: false, generation: gen)
            }
        }
    }

    /// 直接插入草稿/整段文本，可选在末尾按一次回车；内部换行使用 Shift+Return 防止聊天软件提前误发送
    public func insertText(_ text: String, mode: InjectionMode, submit: Bool = false) {
        let gen = currentGeneration()
        queue.async { [weak self] in
            guard let self, self.currentGeneration() == gen else { return }
            if !text.isEmpty {
                self.insertTextSync(text, mode: mode, isDraftParagraph: true, generation: gen)
            }
            if submit, self.currentGeneration() == gen {
                Thread.sleep(forTimeInterval: 0.015)
                self.sendKeyCodeSync(36, flags: [], repeatCount: 1, generation: gen)
            }
        }
    }

    /// 发送特殊控制键 / 组合快捷键
    public func sendSpecialKey(_ key: SpecialKey, repeatCount: Int = 1) {
        let safeRepeat = max(1, min(repeatCount, 50))
        let gen = currentGeneration()
        queue.async { [weak self] in
            guard let self, self.currentGeneration() == gen else { return }
            let (keyCode, flags) = Self.virtualKeyMapping(for: key, dynamicLayout: !self.dryRun)
            self.sendKeyCodeSync(keyCode, flags: flags, repeatCount: safeRepeat, generation: gen)
        }
    }

    // MARK: - 内部同步实现

    private func insertTextSync(_ text: String, mode: InjectionMode, isDraftParagraph: Bool, generation: UInt64) {
        guard currentGeneration() == generation else { return }
        if dryRun {
            onDryRunAction?("insert(\(mode.rawValue)):\(text)")
            return
        }
        guard !Self.isSecureEventInputActive() else { return }

        switch mode {
        case .direct:
            insertViaCGEventDirect(text, useShiftReturnForNewlines: isDraftParagraph, generation: generation)
        case .clipboard:
            insertViaIsolatedClipboard(text, generation: generation)
        }
    }

    private func insertViaCGEventDirect(_ text: String, useShiftReturnForNewlines: Bool, generation: UInt64) {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var buffer = ""
        let flushBuffer = { [self] in
            guard !buffer.isEmpty, self.currentGeneration() == generation else { return }
            self.postUnicodeTextChunks(buffer, generation: generation)
            buffer = ""
        }

        for ch in normalized {
            guard currentGeneration() == generation else { return }
            if ch == "\n" {
                flushBuffer()
                let flags: CGEventFlags = useShiftReturnForNewlines ? .maskShift : []
                sendKeyCodeSync(36, flags: flags, repeatCount: 1, generation: generation)
            } else if ch == "\t" {
                flushBuffer()
                sendKeyCodeSync(48, flags: [], repeatCount: 1, generation: generation)
            } else {
                buffer.append(ch)
            }
        }
        flushBuffer()
    }

    private func postUnicodeTextChunks(_ text: String, generation: UInt64) {
        let chunks = Self.splitIntoUnicodeChunks(text, maxUTF16Units: 16)
        let source = CGEventSource(stateID: .hidSystemState)

        for (index, chunk) in chunks.enumerated() {
            guard currentGeneration() == generation else { return }
            guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
                continue
            }

            keyDown.flags = []
            keyUp.flags = []

            // 仅在 keyDown 附带 Unicode 载荷，keyUp 留空避免 Electron / Chromium 重复出字
            chunk.withUnsafeBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return }
                keyDown.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: base)
            }

            keyDown.post(tap: .cgSessionEventTap)
            Thread.sleep(forTimeInterval: 0.0015)
            keyUp.post(tap: .cgSessionEventTap)

            if index + 1 < chunks.count {
                Thread.sleep(forTimeInterval: 0.0045)
            }
        }
    }

    /// 引擎 2：兼容粘贴模式（带 ConcealedType 密码保护、带超时防死锁、带 changeCount 二次校验与 65ms 防串台间隔）
    private func insertViaIsolatedClipboard(_ text: String, generation: UInt64) {
        guard currentGeneration() == generation else { return }

        let shouldFallbackToDirect = LockedBox<Bool>(false)
        let expectedChangeCount = LockedBox<Int?>(nil)
        let sem = DispatchSemaphore(value: 0)

        DispatchQueue.main.async { [weak self] in
            defer { sem.signal() }
            guard let self else { return }
            let pasteboard = NSPasteboard.general

            // 若当前剪贴板存有密码管理器 ConcealedType 敏感内容，拒绝覆盖并自动回退为直输模式
            let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
            if self.pendingPasteboardSnapshot == nil,
               pasteboard.types?.contains(concealedType) == true {
                shouldFallbackToDirect.value = true
                return
            }

            self.pendingRestoreWorkItem?.cancel()
            self.pendingRestoreWorkItem = nil

            if self.pendingPasteboardSnapshot == nil {
                self.pendingPasteboardSnapshot = Self.snapshotPasteboard(pasteboard)
            }

            pasteboard.prepareForNewContents(with: .currentHostOnly)
            pasteboard.setString(text, forType: .string)
            pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
            pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"))

            let count = pasteboard.changeCount
            self.lastInjectedPasteboardChangeCount = count
            expectedChangeCount.value = count
        }

        guard sem.wait(timeout: .now() + 1.0) == .success else {
            return
        }
        guard currentGeneration() == generation else { return }

        if shouldFallbackToDirect.value {
            insertViaCGEventDirect(text, useShiftReturnForNewlines: true, generation: generation)
            return
        }

        Thread.sleep(forTimeInterval: 0.014)
        guard currentGeneration() == generation else { return }

        // 二次核对 changeCount，确保 14ms 窗口内用户未自己按 Cmd+C 复制新内容
        let capturedChangeCount = expectedChangeCount.value
        let stillOwned = LockedBox<Bool>(false)
        let verifySem = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            if let expected = capturedChangeCount, NSPasteboard.general.changeCount == expected {
                stillOwned.value = true
            }
            verifySem.signal()
        }
        guard verifySem.wait(timeout: .now() + 0.5) == .success, stillOwned.value else { return }

        let vKeyCode = Self.keyCodeForCurrentLayout(character: "v", fallback: 9)
        sendKeyCodeSync(vKeyCode, flags: .maskCommand, repeatCount: 1, generation: generation)

        // 留出目标应用异步读取剪贴板的时间窗口，避免连续高频输入串台覆写
        Thread.sleep(forTimeInterval: 0.065)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let capturedExpected = self.lastInjectedPasteboardChangeCount
            let workItem = DispatchWorkItem { [weak self] in
                guard let self else { return }
                let pasteboard = NSPasteboard.general
                defer {
                    self.pendingPasteboardSnapshot = nil
                    self.lastInjectedPasteboardChangeCount = nil
                    self.pendingRestoreWorkItem = nil
                }
                guard let snapshot = self.pendingPasteboardSnapshot,
                      let expected = capturedExpected,
                      pasteboard.changeCount == expected else {
                    return
                }
                Self.restorePasteboard(pasteboard, from: snapshot)
            }
            self.pendingRestoreWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.30, execute: workItem)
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
        // 使用 clearContents() 保留用户原剪贴板跨设备同步能力，不强行降级为 currentHostOnly
        pasteboard.clearContents()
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

    private func sendKeyCodeSync(_ keyCode: CGKeyCode, flags: CGEventFlags, repeatCount: Int, generation: UInt64) {
        guard currentGeneration() == generation else { return }
        if dryRun {
            onDryRunAction?("key:\(keyCode):flags=\(flags.rawValue):x\(repeatCount)")
            return
        }
        guard !Self.isSecureEventInputActive() else { return }

        let source = CGEventSource(stateID: .hidSystemState)
        for i in 0..<repeatCount {
            guard currentGeneration() == generation else { return }
            guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
                continue
            }
            keyDown.flags = flags
            keyUp.flags = flags
            keyDown.post(tap: .cgSessionEventTap)
            Thread.sleep(forTimeInterval: 0.002)
            keyUp.post(tap: .cgSessionEventTap)
            if i + 1 < repeatCount {
                Thread.sleep(forTimeInterval: 0.004)
            }
        }
    }

    /// macOS 虚拟键码映射（对字母快捷键按当前键盘布局动态反查）
    public static func virtualKeyMapping(for key: SpecialKey, dynamicLayout: Bool = false) -> (CGKeyCode, CGEventFlags) {
        switch key {
        case .enter:
            return (36, [])                                    // kVK_Return
        case .shiftEnter:
            return (36, .maskShift)                            // Shift + Return
        case .cmdEnter:
            return (36, .maskCommand)                          // Command + Return
        case .backspace:
            return (51, [])                                    // kVK_Delete
        case .tab:
            return (48, [])                                    // kVK_Tab
        case .escape:
            return (53, [])                                    // kVK_Escape
        case .left:
            return (123, [])                                   // kVK_LeftArrow
        case .right:
            return (124, [])                                   // kVK_RightArrow
        case .down:
            return (125, [])                                   // kVK_DownArrow
        case .up:
            return (126, [])                                   // kVK_UpArrow
        case .cmdZ:
            let zCode = dynamicLayout ? keyCodeForCurrentLayout(character: "z", fallback: 6) : 6
            return (zCode, .maskCommand)
        }
    }
}
