import Foundation
import Combine
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Carbon
import KeyBridgeCore

/// 管理局域网服务、双开关控制、安全配对码、权限轮询与实时日志
@MainActor
final class BridgeController: ObservableObject {
    private enum DefaultsKey {
        static let serviceEnabled = "kb.serviceEnabled"
        static let acceptingInput = "kb.acceptingInput"
        static let injectionMode = "kb.injectionMode"
        static let port = "kb.port"
        static let pairingToken = "kb.pairingToken"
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
            UserDefaults.standard.set(pairingToken, forKey: DefaultsKey.pairingToken)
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
    private var hotKeyCenter: GlobalHotKeyCenter?
    private let ciContext = CIContext()
    private let isPreviewOnly: Bool

    init(previewOnly: Bool = false) {
        self.isPreviewOnly = previewOnly
        let defaults = UserDefaults.standard

        // 首次启动默认开启局域网服务与实时接收，用户随时可在菜单栏或按 ⌥⌘K 关闭
        let initialService = defaults.object(forKey: DefaultsKey.serviceEnabled) as? Bool ?? true
        let initialAccepting = defaults.object(forKey: DefaultsKey.acceptingInput) as? Bool ?? true
        let initialModeRaw = defaults.string(forKey: DefaultsKey.injectionMode) ?? InjectionMode.direct.rawValue
        let initialPortInt = defaults.integer(forKey: DefaultsKey.port)
        let initialPort: UInt16 = (initialPortInt >= 1024 && initialPortInt <= 65535) ? UInt16(initialPortInt) : 18429
        let savedToken = defaults.string(forKey: DefaultsKey.pairingToken)
        let initialToken = previewOnly ? "K7M9P2" : ((savedToken?.count ?? 0) >= 4 ? savedToken! : NetworkUtils.generatePairingToken())
        let initialBonjour = defaults.object(forKey: DefaultsKey.useBonjourURL) as? Bool ?? false
        let initialPrivacy = defaults.object(forKey: DefaultsKey.privacyMode) as? Bool ?? false
        let initialHotkey = defaults.object(forKey: DefaultsKey.globalHotkeyEnabled) as? Bool ?? true
        // 默认不占顶部状态栏，使用独立窗口 + Dock 图标 + ⌥⌘O 随时唤起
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
                    summary: L10n.t("实时输入 +7 字", "Live +12 chars"),
                    previewText: L10n.t("今晚八点见，顺便聊聊设计", "See you at 8pm tonight!"),
                    characterCount: 12,
                    accepted: true
                )
            ]
            regenerateQRCode()
            return
        }

        defaults.set(initialToken, forKey: DefaultsKey.pairingToken)

        self.accessibilityGranted = TextInjector.isAccessibilityTrusted(prompt: false)
        setupServer()
        refreshNetworkInfo()
        startPermissionPolling()
        updateGlobalHotKey()

        if serviceEnabled {
            server?.start(port: port, enableBonjour: true)
        }
    }

    // MARK: - 连接地址与二维码

    var activePort: UInt16 {
        boundPort ?? port
    }

    /// 供浏览器打开的基础地址（不含 token）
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
        showCopyFeedback(L10n.t("已生成新配对码，旧设备已断开", "PIN rotated · old sessions disconnected"))
    }

    func applyNewPort(_ newPort: UInt16) {
        guard newPort >= 1024 else { return }
        port = newPort
        if serviceEnabled {
            server?.start(port: port, enableBonjour: true)
        }
        regenerateQRCode()
    }

    func copyPairingURL() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(pairingURL, forType: .string)
        showCopyFeedback(L10n.t("已复制带配对码的链接", "Pairing URL copied"))
    }

    func copyTokenOnly() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(pairingToken, forType: .string)
        showCopyFeedback(L10n.t("已复制配对码 \(pairingToken)", "PIN \(pairingToken) copied"))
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
        hotKeyCenter?.unregisterAll()
        hotKeyCenter = nil
        server?.stop()
    }

    /// 全局快捷键 ⌥⌘K 行为：若服务关着则打开并开启接收；若服务开着则切换允许/暂停接收
    func handleHotKeyToggle() {
        if !serviceEnabled {
            acceptingInput = true
            serviceEnabled = true
        } else {
            acceptingInput.toggle()
        }
    }

    // MARK: - 内部实现

    private func setupServer() {
        let callbacks = ServerCallbacks(
            onServerStateChanged: { [weak self] running, boundPort, errorMsg in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isListening = running
                    self.boundPort = boundPort
                    self.lastError = errorMsg
                    self.regenerateQRCode()
                    self.onStatusVisualChanged?()
                }
            },
            onClientsChanged: { [weak self] devices in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.connectedDevices = devices
                    self.onStatusVisualChanged?()
                }
            },
            onInputEvent: { [weak self] record in
                Task { @MainActor [weak self] in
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
            refreshNetworkInfo()
            server?.start(port: port, enableBonjour: true)
        } else {
            server?.stop()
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
                Task { @MainActor [weak self] in
                    self?.handleHotKeyToggle()
                }
            }
            // ⌥⌘O (keyCode 31)：随时唤出/隐藏主控制窗口
            center.register(keyCode: 31, modifiers: UInt32(optionKey | cmdKey)) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.onToggleMainWindowRequested?()
                }
            }
            hotKeyCenter = center
        }
    }

    private func startPermissionPolling() {
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkAccessibilityNow()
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
