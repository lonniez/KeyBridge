import AppKit
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var mainWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var statusDotLayer: CALayer?
    private var popover: NSPopover?
    private var controller: BridgeController?

    static func main() {
        let app = NSApplication.shared
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--snapshot"), idx + 1 < args.count {
            app.setActivationPolicy(.prohibited)
            renderUISnapshots(to: args[idx + 1])
            return
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        // 正常桌面应用模式：显示在 Dock 与 ⌘Tab 中，不挤占已满的顶部状态栏
        app.setActivationPolicy(.regular)
        app.run()
    }

    /// 离线渲染 UI 快照用于像素级视觉自检（不启动真实服务）
    private static func renderUISnapshots(to dirPath: String) {
        let controller = BridgeController(previewOnly: true)
        let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        func capture(name: String, appearanceName: NSAppearance.Name, settings: Bool) {
            controller.showingSettings = settings
            let view = MenuBarView(controller: controller, isPopoverMode: false)
            let hosting = NSHostingView(rootView: view)
            hosting.appearance = NSAppearance(named: appearanceName)
            let size = NSSize(width: 568, height: 396)
            hosting.frame = NSRect(origin: .zero, size: size)

            let win = NSWindow(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.appearance = NSAppearance(named: appearanceName)
            win.backgroundColor = appearanceName == .darkAqua
                ? NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.15, alpha: 1.0)
                : NSColor(calibratedRed: 0.94, green: 0.94, blue: 0.95, alpha: 1.0)
            win.contentView = hosting
            hosting.layoutSubtreeIfNeeded()

            guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
            NSGraphicsContext.saveGraphicsState()
            if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
                NSGraphicsContext.current = ctx
                win.backgroundColor.setFill()
                hosting.bounds.fill()
            }
            NSGraphicsContext.restoreGraphicsState()
            hosting.cacheDisplay(in: hosting.bounds, to: rep)

            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: dirURL.appendingPathComponent(name))
            }
        }

        capture(name: "mac_dark_dashboard.png", appearanceName: .darkAqua, settings: false)
        capture(name: "mac_light_dashboard.png", appearanceName: .aqua, settings: false)
        capture(name: "mac_dark_settings.png", appearanceName: .darkAqua, settings: true)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupApplicationMenu()

        let controller = BridgeController()
        self.controller = controller
        controller.onStatusVisualChanged = { [weak self] in
            self?.updateVisualIndicators()
        }
        controller.onToggleMainWindowRequested = { [weak self] in
            self?.toggleMainWindow()
        }
        controller.onMenuBarVisibilityChanged = { [weak self] visible in
            self?.syncMenuBarItem(visible: visible)
        }
        controller.onWindowLevelChanged = { [weak self] alwaysOnTop in
            self?.mainWindow?.level = alwaysOnTop ? .floating : .normal
        }

        setupMainWindow(controller: controller)
        syncMenuBarItem(visible: controller.showInMenuBar)
        updateVisualIndicators()
        showMainWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.shutdown()
    }

    // 点红叉仅隐藏窗口，保持后台局域网服务与快捷键继续工作；按 ⌘Q 或点“退出”才彻底关闭
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    // MARK: - 独立主控制窗口

    private func setupMainWindow(controller: BridgeController) {
        let hosting = NSHostingController(rootView: MenuBarView(controller: controller, isPopoverMode: false))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 568, height: 396),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "KeyBridge"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentViewController = hosting
        window.delegate = self
        window.level = controller.alwaysOnTop ? .floating : .normal
        window.center()

        hosting.sizingOptions = [.preferredContentSize]
        self.mainWindow = window
    }

    private func showMainWindow() {
        controller?.refreshNetworkInfo()
        guard let window = mainWindow else { return }
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func toggleMainWindow() {
        guard let window = mainWindow else { return }
        if window.isVisible && NSApplication.shared.isActive {
            window.orderOut(nil)
        } else {
            showMainWindow()
        }
    }

    // MARK: - 可选顶部状态栏图标（默认关闭，不占用状态栏）

    private func syncMenuBarItem(visible: Bool) {
        if visible {
            guard statusItem == nil, let controller else { return }

            let popover = NSPopover()
            popover.behavior = .transient
            popover.animates = true
            popover.contentViewController = NSHostingController(rootView: MenuBarView(controller: controller, isPopoverMode: true))
            self.popover = popover

            let item = NSStatusBar.system.statusItem(withLength: 28)
            if let button = item.button {
                button.action = #selector(togglePopover(_:))
                button.target = self
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                button.wantsLayer = true

                let dot = CALayer()
                dot.frame = CGRect(x: 18.5, y: 3.5, width: 6.5, height: 6.5)
                dot.cornerRadius = 3.25
                dot.borderWidth = 0.75
                dot.borderColor = NSColor.black.withAlphaComponent(0.28).cgColor
                dot.isHidden = true
                button.layer?.addSublayer(dot)
                self.statusDotLayer = dot
            }
            self.statusItem = item
            updateVisualIndicators()
        } else {
            popover?.performClose(nil)
            popover = nil
            statusDotLayer = nil
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        }
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let popover, let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            controller?.refreshNetworkInfo()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    // MARK: - 状态同步（Dock 角标 + 可选状态栏图标）

    private func updateVisualIndicators() {
        guard let controller else { return }

        // 1. 更新 Dock 图标角标（跟随系统语言自动中英适配）
        if !controller.serviceEnabled || !controller.isListening {
            NSApp.dockTile.badgeLabel = L10n.t("关", "Off")
        } else if !controller.acceptingInput {
            NSApp.dockTile.badgeLabel = L10n.t("停", "Mute")
        } else if !controller.connectedDevices.isEmpty {
            NSApp.dockTile.badgeLabel = "\(controller.connectedDevices.count)"
        } else {
            NSApp.dockTile.badgeLabel = nil
        }

        // 2. 若用户手动开启了状态栏图标，同步更新它
        guard let button = statusItem?.button else { return }
        let symbolName: String
        let tooltip: String
        let badgeDotColor: NSColor?

        if !controller.serviceEnabled || !controller.isListening {
            symbolName = "keyboard"
            tooltip = L10n.t("KeyBridge：局域网服务已关闭", "KeyBridge: Server Off")
            badgeDotColor = nil
        } else if !controller.acceptingInput {
            symbolName = "keyboard"
            tooltip = L10n.t("KeyBridge：已暂停接收（按 ⌥⌘K 恢复）", "KeyBridge: Input Muted (press ⌥⌘K to resume)")
            badgeDotColor = .systemOrange
        } else if !controller.connectedDevices.isEmpty {
            symbolName = "keyboard.fill"
            tooltip = L10n.t(
                "KeyBridge：已连接 \(controller.connectedDevices.count) 台设备，正在实时接收",
                "KeyBridge: \(controller.connectedDevices.count) connected · Live"
            )
            badgeDotColor = .systemGreen
        } else {
            symbolName = "keyboard"
            tooltip = L10n.t(
                "KeyBridge：待连接（端口 \(String(controller.activePort))）",
                "KeyBridge: Ready on port \(String(controller.activePort))"
            )
            badgeDotColor = .systemBlue
        }

        let baseConfig = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: "KeyBridge")?
            .withSymbolConfiguration(baseConfig) {
            symbol.isTemplate = true
            button.image = symbol
        }
        button.toolTip = tooltip
        button.alphaValue = controller.serviceEnabled ? 1.0 : 0.50

        if let dot = statusDotLayer {
            if let badgeDotColor {
                dot.backgroundColor = badgeDotColor.cgColor
                dot.isHidden = false
            } else {
                dot.isHidden = true
            }
        }
    }

    // MARK: - 标准应用菜单（支持双语、⌘W 隐藏窗口、⌘Q 退出、输入框 ⌘C/V）

    private func setupApplicationMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "KeyBridge")
        appMenu.addItem(withTitle: L10n.t("显示控制窗口", "Show Control Window"), action: #selector(menuShowWindow), keyEquivalent: "")

        let toggleItem = NSMenuItem(
            title: L10n.t("切换暂停/恢复接收", "Toggle Live Input"),
            action: #selector(menuToggleAccepting),
            keyEquivalent: "k"
        )
        toggleItem.keyEquivalentModifierMask = [.option, .command]
        appMenu.addItem(toggleItem)

        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.t("隐藏窗口", "Hide Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: L10n.t("退出 KeyBridge", "Quit KeyBridge"), action: #selector(menuQuitApp), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: L10n.t("编辑", "Edit"))
        editMenu.addItem(withTitle: L10n.t("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.t("拷贝", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.t("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.t("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApplication.shared.mainMenu = mainMenu
    }

    @objc private func menuShowWindow() {
        showMainWindow()
    }

    @objc private func menuToggleAccepting() {
        controller?.handleHotKeyToggle()
    }

    @objc private func menuQuitApp() {
        controller?.shutdown()
        NSApplication.shared.terminate(nil)
    }
}
