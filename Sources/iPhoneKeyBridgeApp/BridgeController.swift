import Foundation
import Combine
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Carbon
import Security
import KeyBridgeCore

/// 使用 macOS 原生 Keychain 安全存取配对码（仅限本机解锁后访问，不写入明文 plist）
private enum KeychainTokenStore {
    private static let service = "io.keybridge.mac"
    private static let account = "pairing-token"

    static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let str = String(data: data, encoding: .utf8),
              str.count >= 4 else {
            return nil
        }
        return str
    }

    @discardableResult
    static func save(_ token: String) -> Bool {
        let data = Data(token.utf8)
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(baseQuery as CFDictionary)

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        return status == errSecSuccess
    }
}

/// 管理局域网服务、双开关控制、Keychain 配对码、权限轮询与实时日志
@MainActor
final class BridgeController: ObservableObject {
    private enum DefaultsKey {
        static let serviceEnabled = "kb.serviceEnabled"
        static let acceptingInput = "kb.acceptingInput"
        static let injectionMode = "kb.injectionMode"
        static let port = "kb.port"
        static let legacyPlaintextToken = "kb.pairingToken"
        static let useBonjourURL = "kb.useBonjourURL"
        static let privacyMode = "kb.privacyMode"
        static let globalHotkeyEnabled = "kb.globalHotkeyEnabled"
        static let showInMenuBar = "kb.showInMenuBar"
        static let alwaysOnTop = "kb.alwaysOnTop"
    }

    // MARK: - 用户开关与设置
    @Published var serviceEnabled: Bool {
        didSet {
            UserDefaults.standard.set(serviceEnabled, forKey: DefaultsKey.serviceEnabled)
            applyServiceEnabledChange()
        }
    }

    @Published var acceptingInput: Bool {
        didSet {
            UserDefaults.standard.set(acceptingInput, forKey: DefaultsKey.acceptingInput)
            server?.setAcceptingInput(acceptingInput)
            onStatusVisualChanged?()
        }
    }

    @Published var injectionMode: InjectionMode {
        didSet {
            UserDefaults.standard.set(injectionMode.rawValue, forKey: DefaultsKey.injectionMode)
            server?.setInjectionMode(injectionMode)
        }
    }

    @Published var port: UInt16 {
        didSet {
            UserDefaults.standard.set(Int(port), forKey: DefaultsKey.port)
        }
    }

    @Published var pairingToken: String {
        didSet {
            if !isPreviewOnly {
                _ = KeychainTokenStore.save(pairingToken)
            }
            regenerateQRCode()
        }
    }

    @Published var useBonjourURL: Bool {
        didSet {
            UserDefaults.standard.set(useBonjourURL, forKey: DefaultsKey.useBonjourURL)
            regenerateQRCode()
        }
    }

    @Published var privacyMode: Bool {
        didSet {
            UserDefaults.standard.set(privacyMode, forKey: DefaultsKey.privacyMode)
        }
    }

    @Published var globalHotkeyEnabled: Bool {
        didSet {
            UserDefaults.standard.set(globalHotkeyEnabled, forKey: DefaultsKey.globalHotkeyEnabled)
            updateGlobalHotKey()
        }
    }

    @Published var showInMenuBar: Bool {
        didSet {
            UserDefaults.standard.set(showInMenuBar, forKey: DefaultsKey.showInMenuBar)
            onMenuBarVisibilityChanged?(showInMenuBar)
        }
    }

    @Published var alwaysOnTop: Bool {
        didSet {
            UserDefaults.standard.set(alwaysOnTop, forKey: DefaultsKey.alwaysOnTop)
            onWindowLevelChanged?(alwaysOnTop)
        }
    }

    // MARK: - 运行时状态
    @Published private(set) var isListening: Bool = false
    @Published private(set) var boundPort: UInt16?
    @Published private(set) var lastError: String?
    @Published private(set) var connectedDevices: [ConnectedDeviceInfo] = []
    @Published private(set) var recentEvents: [InputEventRecord] = []
    @Published private(set) var accessibilityGranted: Bool = false
    @Published private(set) var localIPv4: String?
    @Published private(set) var allLocalAddresses: [NetworkAddressInfo] = []
    @Published private(set) var bonjourHost: String = NetworkUtils.bonjourHostName()
    @Published private(set) var qrImage: NSImage?
    @Published var copyFeedback: String?
    @Published var showQRCode: Bool = true
    @Published var showingSettings: Bool = false
    @Published var showAdvanced: Bool = false
    @Published var portDraft: String = "18429"

    var onStatusVisualChanged: (() -> Void)?
    var onToggleMainWindowRequested: (() -> Void)?
    var onMenuBarVisibilityChanged: ((Bool) -> Void)?
    var onWindowLevelChanged: ((Bool) -> Void)?

    private let injector = TextInjector(dryRun: false)
    private var server: LocalServer?
    private var permissionTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var hotKeyCenter: GlobalHotKeyCenter?
    private let ciContext = CIContext()
    private let isPreviewOnly: Bool

    init(previewOnly: Bool = false) {
        self.isPreviewOnly = previewOnly
        let defaults = UserDefaults.standard

        let initialService = defaults.object(forKey: DefaultsKey.serviceEnabled) as? Bool ?? true
        let initialAccepting = defaults.object(forKey: DefaultsKey.acceptingInput) as? Bool ?? true
        let initialModeRaw = defaults.string(forKey: DefaultsKey.injectionMode) ?? InjectionMode.direct.rawValue
        let initialPortInt = defaults.integer(forKey: DefaultsKey.port)
        let initialPort: UInt16 = (initialPortInt >= 1024 && initialPortInt <= 65535) ? UInt16(initialPortInt) : 18429

        // 优先从 macOS Keychain 读取配对码；清理旧版明文 UserDefaults 残留
        let initialToken: String
        if previewOnly {
            initialToken = "K7M9P2"
        } else {
            let keychainToken = KeychainTokenStore.load()
            let legacyToken = defaults.string(forKey: DefaultsKey.legacyPlaintextToken)
            if legacyToken != nil {
                defaults.removeObject(forKey: DefaultsKey.legacyPlaintextToken)
            }
            if let existing = keychainToken {
                initialToken = existing
            } else if let migrated = legacyToken, migrated.count >= 4 {
                initialToken = migrated
                _ = KeychainTokenStore.save(migrated)
            } else {
                let generated = NetworkUtils.generatePairingToken()
                initialToken = generated
                _ = KeychainTokenStore.save(generated)
            }
        }

        let initialBonjour = defaults.object(forKey: DefaultsKey.useBonjourURL) as? Bool ?? false
        let initialPrivacy = defaults.object(forKey: DefaultsKey.privacyMode) as? Bool ?? false
        let initialHotkey = defaults.object(forKey: DefaultsKey.globalHotkeyEnabled) as? Bool ?? true
        let initialShowInMenuBar = defaults.object(forKey: DefaultsKey.showInMenuBar) as? Bool ?? false
        let initialAlwaysOnTop = defaults.object(forKey: DefaultsKey.alwaysOnTop) as? Bool ?? false

        self.serviceEnabled = previewOnly ? true : initialService
        self.acceptingInput = previewOnly ? true : initialAccepting
        self.injectionMode = InjectionMode(rawValue: initialModeRaw) ?? .direct
        self.port = initialPort
        self.portDraft = String(initialPort)
        self.pairingToken = initialToken
        self.useBonjourURL = initialBonjour
        self.privacyMode = initialPrivacy
        self.globalHotkeyEnabled = initialHotkey
        self.showInMenuBar = initialShowInMenuBar
        self.alwaysOnTop = initialAlwaysOnTop

        if previewOnly {
            self.isListening = true
            self.boundPort = initialPort
            self.accessibilityGranted = true
            self.localIPv4 = "192.168.1.24"
            self.bonjourHost = "MacBook-Pro.local"
            self.connectedDevices = [
                ConnectedDeviceInfo(id: UUID(), endpointDescription: "192.168.1.88", deviceName: "iPhone · Safari", connectedAt: Date())
            ]
            self.recentEvents = [
                InputEventRecord(
                    timestamp: Date(),
                    summary: "Live +12",
                    previewText: L10n.t("今晚八点见，顺便聊聊设计", "See you at 8pm tonight!"),
                    characterCount: 12,
                    accepted: true
                )
            ]
            regenerateQRCode()
            return
        }

        self.accessibilityGranted = TextInjector.isAccessibilityTrusted(prompt: false)
        setupServer()
        refreshNetworkInfo()
        updatePermissionPolling()
        observeSystemWake()
        updateGlobalHotKey()

        if serviceEnabled {
            server?.start(port: port, enableBonjour: true)
        }
    }

    // MARK: - 连接地址与二维码

    var activePort: UInt16 {
        boundPort ?? port
    }

    /// 供浏览器打开的基础地址（不含配对码）
    var displayBaseURL: String {
        let host: String
        if useBonjourURL {
            host = bonjourHost
        } else {
            host = localIPv4 ?? bonjourHost
        }
        return "http://\(host):\(activePort)"
    }

    /// 供扫码免输配对码的完整连接地址
    var pairingURL: String {
        "\(displayBaseURL)/?token=\(pairingToken)"
    }

    func refreshNetworkInfo() {
        guard !isPreviewOnly else { return }
        allLocalAddresses = NetworkUtils.localIPv4Addresses()
        localIPv4 = allLocalAddresses.first?.ipAddress
        bonjourHost = NetworkUtils.bonjourHostName()
        accessibilityGranted = TextInjector.isAccessibilityTrusted(prompt: false)
        server?.updateAccessibilityStatus(accessibilityGranted)
        regenerateQRCode()
        onStatusVisualChanged?()
    }

    func regenerateToken() {
        let newToken = NetworkUtils.generatePairingToken()
        pairingToken = newToken
        server?.rotatePairingToken(newToken)
        showCopyFeedback(L10n.t("已生成新配对码，旧设备已断开", "Code rotated · old sessions disconnected"))
    }

    func applyPortDraft() {
        let trimmed = portDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = Int(trimmed), parsed >= 1024, parsed <= 65535 else {
            portDraft = String(port)
            showCopyFeedback(L10n.t("端口需在 1024–65535 之间", "Port must be 1024–65535"))
            return
        }
        applyNewPort(UInt16(parsed))
    }

    func applyNewPort(_ newPort: UInt16) {
        guard newPort >= 1024 else { return }
        port = newPort
        portDraft = String(newPort)
        lastError = nil
        boundPort = nil
        if serviceEnabled {
            server?.start(port: port, enableBonjour: true)
        }
        regenerateQRCode()
        showCopyFeedback(L10n.t("已切换至端口 \(String(newPort))", "Switched to port \(String(newPort))"))
    }

    func copyPairingURL() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(pairingURL, forType: .string)
        showCopyFeedback(L10n.t("已复制带配对码的链接", "Pairing URL copied"))
    }

    func copyTokenOnly() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(pairingToken, forType: .string)
        showCopyFeedback(L10n.t("已复制配对码 \(pairingToken)", "Code \(pairingToken) copied"))
    }

    func requestAccessibilityPermission() {
        _ = TextInjector.isAccessibilityTrusted(prompt: true)
        TextInjector.openAccessibilitySettings()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.checkAccessibilityNow()
        }
    }

    func shutdown() {
        permissionTimer?.invalidate()
        permissionTimer = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        hotKeyCenter?.unregisterAll()
        hotKeyCenter = nil
        injector.cancelPendingInjections()
        injector.flushPendingPasteboardRestoreSync()
        server?.stop()
    }

    /// 全局快捷键 ⌥⌘K 行为：仅在「局域网服务总开关」开启时切换允许/暂停接收，绝不绕过总开关私自重启端口
    func handleHotKeyToggle() {
        guard serviceEnabled else { return }
        acceptingInput.toggle()
    }

    // MARK: - 内部实现

    private func setupServer() {
        // 统一通过 DispatchQueue.main.async 保证严格 FIFO 顺序，防止状态回调乱序覆盖
        let callbacks = ServerCallbacks(
            onServerStateChanged: { [weak self] running, boundPort, errorMsg in
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.isListening = running
                    self.boundPort = boundPort
                    self.lastError = errorMsg
                    self.regenerateQRCode()
                    self.onStatusVisualChanged?()
                }
            },
            onClientsChanged: { [weak self] devices in
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.connectedDevices = devices
                    self.onStatusVisualChanged?()
                }
            },
            onInputEvent: { [weak self] record in
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.recentEvents.insert(record, at: 0)
                    if self.recentEvents.count > 12 {
                        self.recentEvents.removeLast(self.recentEvents.count - 12)
                    }
                }
            }
        )

        server = LocalServer(
            injector: injector,
            pairingToken: pairingToken,
            acceptingInput: acceptingInput,
            injectionMode: injectionMode,
            touchIconProvider: { AppIconGenerator.cachedTouchIconPNG },
            callbacks: callbacks
        )
    }

    private func applyServiceEnabledChange() {
        if serviceEnabled {
            lastError = nil
            boundPort = nil
            refreshNetworkInfo()
            updatePermissionPolling()
            server?.start(port: port, enableBonjour: true)
        } else {
            boundPort = nil
            lastError = nil
            server?.stop()
            updatePermissionPolling()
        }
        onStatusVisualChanged?()
    }

    private func updateGlobalHotKey() {
        hotKeyCenter?.unregisterAll()
        hotKeyCenter = nil
        if globalHotkeyEnabled {
            let center = GlobalHotKeyCenter()
            // ⌥⌘K (keyCode 40)：快速暂停/恢复实时接收
            center.register(keyCode: 40, modifiers: UInt32(optionKey | cmdKey)) { [weak self] in
                self?.handleHotKeyToggle()
            }
            // ⌥⌘O (keyCode 31)：随时唤出/隐藏主控制窗口
            center.register(keyCode: 31, modifiers: UInt32(optionKey | cmdKey)) { [weak self] in
                self?.onToggleMainWindowRequested?()
            }
            hotKeyCenter = center
        }
    }

    private func updatePermissionPolling() {
        permissionTimer?.invalidate()
        permissionTimer = nil
        guard serviceEnabled, !isPreviewOnly else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                self?.checkAccessibilityNow()
            }
        }
    }

    private func observeSystemWake() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.refreshNetworkInfo()
            }
        }
    }

    private func checkAccessibilityNow() {
        let granted = TextInjector.isAccessibilityTrusted(prompt: false)
        if granted != accessibilityGranted {
            accessibilityGranted = granted
            server?.updateAccessibilityStatus(granted)
            onStatusVisualChanged?()
        }
    }

    private func regenerateQRCode() {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(pairingURL.utf8)
        filter.correctionLevel = "M"

        guard let output = filter.outputImage else {
            qrImage = nil
            return
        }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = ciContext.createCGImage(scaled, from: scaled.extent) else {
            qrImage = nil
            return
        }
        qrImage = NSImage(cgImage: cgImage, size: NSSize(width: 180, height: 180))
    }

    private func showCopyFeedback(_ text: String) {
        copyFeedback = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            if self?.copyFeedback == text {
                self?.copyFeedback = nil
            }
        }
    }
}
