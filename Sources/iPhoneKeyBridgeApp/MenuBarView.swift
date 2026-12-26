import SwiftUI
import AppKit
import KeyBridgeCore

/// 原生 macOS 毛玻璃底材
struct VisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

/// 精致触感彩色开关（即使窗口失焦切到其他软件打字，也能一眼清晰分辨开关状态）
private struct TactileSwitch: View {
    @Binding var isOn: Bool
    var tint: Color = .green
    var disabled: Bool = false

    var body: some View {
        Button {
            guard !disabled else { return }
            withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(isOn ? tint : Color.primary.opacity(0.16))
                    .frame(width: 38, height: 22)
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.primary.opacity(isOn ? 0.08 : 0.12), lineWidth: 0.75)
                    )

                Circle()
                    .fill(Color.white)
                    .frame(width: 18, height: 18)
                    .shadow(color: Color.black.opacity(0.20), radius: 2, x: 0, y: 1)
                    .padding(2)
            }
        }
        .buttonStyle(.plain)
        .opacity(disabled ? 0.45 : 1.0)
    }
}

/// 精致键帽式快捷键标签（如 ⌥ ⌘ K）
private struct KeycapBadge: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(keys, id: \.self) { k in
                Text(k)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 16, minHeight: 16)
                    .padding(.horizontal, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(Color.primary.opacity(0.12), lineWidth: 0.75)
                    )
            }
        }
    }
}

/// 主控制面板（双栏精密外设台 + 同窗偏好设置页）
struct MenuBarView: View {
    @ObservedObject var controller: BridgeController
    var isPopoverMode: Bool = false

    var body: some View {
        ZStack {
            VisualEffectBackground(material: .underWindowBackground, blendingMode: .behindWindow)
                .ignoresSafeArea()

            // 顶部极淡的状态氛围光晕，随通断状态自然呼吸变色
            RadialGradient(
                colors: [statusAccent.opacity(0.14), Color.clear],
                center: .topLeading,
                startRadius: 10,
                endRadius: 340
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                topBar
                Divider().opacity(0.45)

                if controller.showingSettings {
                    settingsPage
                        .transition(.opacity)
                } else {
                    dashboardPage
                        .transition(.opacity)
                }
            }
        }
        .frame(width: 568, height: 396)
        .onAppear {
            controller.portDraft = String(controller.port)
            controller.refreshNetworkInfo()
        }
    }

    // MARK: - 顶部标题与工具栏（为系统红黄绿交通灯留出安全区）
    private var topBar: some View {
        HStack(spacing: 10) {
            if !isPopoverMode {
                // 为 macOS 原生红黄绿窗口按钮预留精准空间
                Spacer().frame(width: 64)
            }

            if controller.showingSettings {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        controller.showingSettings = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                        Text(L10n.t("返回控制台", "Back"))
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.07))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(statusAccent.opacity(0.16))
                            .frame(width: 24, height: 24)
                        Image(systemName: "keyboard.badge.ellipsis")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(statusAccent)
                    }
                    Text("KeyBridge")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    Text("iPhone → Mac")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.055))
                        .clipShape(Capsule())
                }
            }

            Spacer()

            // 右侧轻反馈胶囊（如复制成功）
            if let fb = controller.copyFeedback {
                Text(fb)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.green.opacity(0.12))
                    .clipShape(Capsule())
                    .transition(.opacity)
            }

            // 窗口置顶图钉
            if !isPopoverMode {
                topIconButton(
                    systemName: controller.alwaysOnTop ? "pin.fill" : "pin",
                    active: controller.alwaysOnTop,
                    tint: .blue,
                    help: controller.alwaysOnTop ? L10n.t("取消窗口置顶", "Unpin Window") : L10n.t("窗口置顶显示", "Keep Window on Top")
                ) {
                    controller.alwaysOnTop.toggle()
                }
            }

            // 偏好设置切换
            topIconButton(
                systemName: "slider.horizontal.3",
                active: controller.showingSettings,
                tint: .primary,
                help: L10n.t("偏好设置", "Preferences")
            ) {
                withAnimation(.easeInOut(duration: 0.16)) {
                    controller.showingSettings.toggle()
                }
            }

            // 退出应用
            topIconButton(
                systemName: "power",
                active: false,
                tint: .red,
                help: L10n.t("彻底退出应用 (⌘Q)", "Quit KeyBridge (⌘Q)")
            ) {
                controller.shutdown()
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
    }

    private func topIconButton(
        systemName: String,
        active: Bool,
        tint: Color,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? tint : .secondary)
                .frame(width: 26, height: 26)
                .background(
                    Circle()
                        .fill(active ? tint.opacity(0.14) : Color.primary.opacity(0.055))
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - 主页面：双栏精密控制台
    private var dashboardPage: some View {
        HStack(alignment: .top, spacing: 14) {
            // 左栏：视觉状态桥 + 双实体控制开关 + 权限/底栏
            VStack(spacing: 11) {
                bridgeHeroCard
                controlSwitchesCard
                Spacer(minLength: 0)
                bottomStatusSlot
            }
            .frame(width: 304)

            // 右栏：精装扫码配对卡（服务关闭时切换为静谧安全锁卡）
            rightPairingCard
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(16)
    }

    // MARK: - 左上：iPhone ↔ Mac 可视化状态英雄卡
    private var bridgeHeroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                // 设备连接可视化图腾
                HStack(spacing: 8) {
                    deviceBadge(
                        icon: "iphone",
                        active: !controller.connectedDevices.isEmpty && controller.serviceEnabled
                    )

                    bridgeSignalLine

                    deviceBadge(
                        icon: "laptopcomputer",
                        active: controller.serviceEnabled && controller.isListening
                    )
                }

                Spacer()

                // 状态胶囊
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusAccent)
                        .frame(width: 6.5, height: 6.5)
                    Text(statusBadgeText)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(statusAccent)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(statusAccent.opacity(0.13))
                .clipShape(Capsule())
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(heroHeadline)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(heroSubline)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            // 已连设备或最近同步轻胶囊
            if let device = controller.connectedDevices.first {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(statusAccent)
                    Text(device.deviceName)
                        .font(.system(size: 11, weight: .medium))
                    if let latest = controller.recentEvents.first {
                        Text("·")
                            .foregroundStyle(.quaternary)
                        Text(controller.privacyMode ? latest.summary : (latest.previewText.map { "“\($0.replacingOccurrences(of: "\n", with: "⏎"))”" } ?? latest.summary))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(statusAccent.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(cardBorder(accent: statusAccent.opacity(0.24)))
    }

    private func deviceBadge(icon: String, active: Bool) -> some View {
        Image(systemName: icon)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(active ? statusAccent : .secondary)
            .frame(width: 32, height: 32)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(active ? statusAccent.opacity(0.14) : Color.primary.opacity(0.055))
            )
    }

    private var bridgeSignalLine: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { idx in
                Circle()
                    .fill(signalDotColor(index: idx))
                    .frame(width: idx == 1 ? 5.5 : 4, height: idx == 1 ? 5.5 : 4)
            }
        }
        .overlay {
            if controller.serviceEnabled && !controller.acceptingInput {
                Image(systemName: "pause.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.orange)
                    .padding(3)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .clipShape(Circle())
            }
        }
    }

    private func signalDotColor(index: Int) -> Color {
        if !controller.serviceEnabled || !controller.isListening {
            return Color.primary.opacity(0.15)
        }
        if !controller.acceptingInput {
            return Color.orange.opacity(0.45)
        }
        if !controller.connectedDevices.isEmpty {
            return Color.green.opacity(index == 1 ? 1.0 : 0.65)
        }
        return Color.blue.opacity(index == 1 ? 0.85 : 0.35)
    }

    // MARK: - 左中：双实体感核心开关卡片
    private var controlSwitchesCard: some View {
        VStack(spacing: 0) {
            // 主开关：启用局域网服务
            HStack(spacing: 10) {
                Image(systemName: "wifi")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(controller.serviceEnabled ? .blue : .secondary)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill((controller.serviceEnabled ? Color.blue : Color.primary).opacity(0.10))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("局域网服务", "Local Network Server"))
                        .font(.system(size: 13, weight: .semibold))
                    Text(
                        controller.serviceEnabled
                            ? L10n.t("端口 \(String(controller.activePort)) 运行中", "Listening on port \(String(controller.activePort))")
                            : L10n.t("已停机，彻底关闭端口", "Stopped · zero open ports")
                    )
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                TactileSwitch(isOn: $controller.serviceEnabled, tint: .blue)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.15)) {
                    controller.serviceEnabled.toggle()
                }
            }

            Divider().padding(.leading, 50).opacity(0.55)

            // 快开关：允许实时打字到 Mac
            HStack(spacing: 10) {
                Image(systemName: controller.acceptingInput ? "bolt.horizontal.fill" : "lock.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(acceptingIconColor)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(acceptingIconColor.opacity(0.12))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(L10n.t("允许实时打字", "Live Input Gate"))
                            .font(.system(size: 13, weight: .semibold))
                        if controller.globalHotkeyEnabled {
                            KeycapBadge(keys: ["⌥", "⌘", "K"])
                        }
                    }
                    Text(
                        controller.acceptingInput
                            ? L10n.t("手机输入实时写入当前光标", "Streams straight to active cursor")
                            : L10n.t("已静音锁止，手机端同步锁定", "Muted · iPhone canvas locked")
                    )
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                TactileSwitch(isOn: $controller.acceptingInput, tint: .green, disabled: !controller.serviceEnabled)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .opacity(controller.serviceEnabled ? 1.0 : 0.48)
            .contentShape(Rectangle())
            .onTapGesture {
                guard controller.serviceEnabled else { return }
                withAnimation(.easeInOut(duration: 0.15)) {
                    controller.acceptingInput.toggle()
                }
            }
        }
        .background(cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(cardBorder())
    }

    // MARK: - 左下：权限引导 / 静默就绪条
    @ViewBuilder
    private var bottomStatusSlot: some View {
        if let err = controller.lastError {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.octagon.fill")
                    .foregroundStyle(.red)
                Text(err)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Color.red.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.red.opacity(0.28), lineWidth: 1)
            )
        } else if !controller.accessibilityGranted {
            Button {
                controller.requestAccessibilityPermission()
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.t("尚未授予「辅助功能」权限", "Accessibility Permission Needed"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(L10n.t("点此去系统设置开启，勾选后自动生效", "Click to enable in System Settings"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.orange)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.orange.opacity(0.38), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        } else {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 6.5, height: 6.5)
                Text(L10n.t("辅助功能就绪", "Ready"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("·")
                    .foregroundStyle(.quaternary)
                Text(
                    controller.injectionMode == .direct
                        ? L10n.t("直输不碰剪贴板", "Direct Mode")
                        : L10n.t("兼容临时粘贴", "Clipboard Fallback")
                )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                if controller.globalHotkeyEnabled {
                    KeycapBadge(keys: ["⌥", "⌘", "O"])
                        .help(L10n.t("随时唤起或隐藏本窗口", "Toggle window visibility"))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(cardSurface.opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(cardBorder())
        }
    }

    // MARK: - 右栏：精装扫码配对卡
    private var rightPairingCard: some View {
        Group {
            if controller.serviceEnabled && controller.isListening {
                VStack(spacing: 11) {
                    // 顶部地址模式微切换
                    HStack {
                        Text(L10n.t("iPhone 扫码直连", "Scan with iPhone"))
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        HStack(spacing: 2) {
                            addressPill(title: "IP", selected: !controller.useBonjourURL) {
                                controller.useBonjourURL = false
                            }
                            addressPill(title: ".local", selected: controller.useBonjourURL) {
                                controller.useBonjourURL = true
                            }
                        }
                        .padding(2)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(Capsule())
                    }

                    // 精装纯白二维码卡片 + 四角微景框
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white)
                            .shadow(color: Color.black.opacity(0.09), radius: 8, x: 0, y: 3)

                        if let qr = controller.qrImage {
                            Image(nsImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .aspectRatio(1, contentMode: .fit)
                                .padding(10)
                        }
                    }
                    .frame(width: 146, height: 146)

                    // 6 位分格等宽配对码（点击一键复制）
                    VStack(spacing: 4) {
                        Button {
                            controller.copyTokenOnly()
                        } label: {
                            HStack(spacing: 4) {
                                ForEach(Array(controller.pairingToken.enumerated()), id: \.offset) { _, ch in
                                    Text(String(ch))
                                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                                        .frame(width: 26, height: 28)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(Color.primary.opacity(0.065))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .stroke(Color.primary.opacity(0.11), lineWidth: 0.75)
                                        )
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .help("点击复制 6 位配对码")

                        Text(controller.displayBaseURL.replacingOccurrences(of: "http://", with: ""))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: 0)

                    // 底部两枚精致等宽轻操作按钮
                    HStack(spacing: 7) {
                        actionButton(icon: "link", title: L10n.t("复制链接", "Copy URL")) {
                            controller.copyPairingURL()
                        }
                        actionButton(icon: "arrow.triangle.2.circlepath", title: L10n.t("换配对码", "Rotate PIN")) {
                            controller.regenerateToken()
                        }
                    }
                }
                .padding(14)
            } else {
                // 服务关闭时的静谧安全状态卡
                VStack(spacing: 12) {
                    Spacer()
                    ZStack {
                        Circle()
                            .fill(Color.primary.opacity(0.06))
                            .frame(width: 58, height: 58)
                        Image(systemName: "lock.shield")
                            .font(.system(size: 25, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    VStack(spacing: 4) {
                        Text(L10n.t("局域网服务已关闭", "Server Stopped"))
                            .font(.system(size: 14, weight: .semibold))
                        Text(L10n.t("监听端口已彻底释放\n同网络下零暴露、零后台连接", "Port closed completely.\nZero LAN exposure or background traffic."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(2)
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            controller.serviceEnabled = true
                        }
                    } label: {
                        Text(L10n.t("开启服务并生成二维码", "Start Server & Show QR"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Color.accentColor)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)

                    Spacer()
                }
                .padding(16)
            }
        }
        .background(cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(cardBorder())
    }

    private func addressPill(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? .primary : .secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(selected ? Color(nsColor: .controlBackgroundColor) : Color.clear)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func actionButton(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6.5)
            .background(Color.primary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 偏好设置页（收拢所有低频选项，让主屏保持高级清爽）
    private var settingsPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 1. 注入引擎对比双卡
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("文字注入引擎", "Text Injection Engine"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 2)

                HStack(spacing: 10) {
                    engineOptionCard(
                        mode: .direct,
                        icon: "keyboard",
                        title: L10n.t("直输模式（推荐）", "Direct Mode (Recommended)"),
                        desc: L10n.t("直接投递系统键盘事件，完全不碰剪贴板，不影响通用剪贴板。", "Streams CGEvent Unicode keystrokes directly without touching your clipboard.")
                    )
                    engineOptionCard(
                        mode: .clipboard,
                        icon: "doc.on.clipboard",
                        title: L10n.t("兼容粘贴模式", "Clipboard Fallback"),
                        desc: L10n.t("经本机隔离剪贴板粘贴并在 0.25s 后自动还原，适合少数特例应用。", "Uses host-only transient pasteboard and restores previous contents after 250ms.")
                    )
                }
            }

            // 2. 界面与快捷键偏好
            VStack(spacing: 0) {
                settingToggleRow(
                    title: L10n.t("在顶部状态栏显示图标", "Show Menu Bar Icon"),
                    subtitle: L10n.t("状态栏已满时保持关闭即可，通过 Dock 或 ⌥⌘O 唤起窗口", "Keep off on crowded notched screens; summon anytime via Dock or ⌥⌘O"),
                    isOn: $controller.showInMenuBar
                )
                Divider().padding(.leading, 14).opacity(0.5)
                settingToggleRow(
                    title: L10n.t("启用全局快捷键", "Global Shortcuts"),
                    subtitle: L10n.t("⌥⌘K 随时暂停/恢复实时输入 · ⌥⌘O 随时唤起/隐藏本窗口", "⌥⌘K toggles live input gate · ⌥⌘O toggles this control window"),
                    isOn: $controller.globalHotkeyEnabled
                )
                Divider().padding(.leading, 14).opacity(0.5)
                settingToggleRow(
                    title: L10n.t("隐私模式", "Privacy Mode"),
                    subtitle: L10n.t("状态栏与最近活动只显示输入字数，不展示具体文字内容", "Hide live text previews in activity indicators, showing counts only"),
                    isOn: $controller.privacyMode
                )
            }
            .background(cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(cardBorder())

            // 3. 端口与网络工具行
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Text(L10n.t("监听端口", "Port"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("18429", text: $controller.portDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 74)
                    Button(L10n.t("应用", "Apply")) {
                        if let p = UInt16(controller.portDraft), p >= 1024 {
                            controller.applyNewPort(p)
                        }
                    }
                    .controlSize(.small)
                }

                Spacer()

                Button {
                    controller.refreshNetworkInfo()
                } label: {
                    Label(L10n.t("刷新局域网地址", "Refresh LAN"), systemImage: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    controller.requestAccessibilityPermission()
                } label: {
                    Label(L10n.t("权限设置", "Permissions"), systemImage: "lock.open")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(cardBorder())
        }
        .padding(16)
    }

    private func engineOptionCard(mode: InjectionMode, icon: String, title: String, desc: String) -> some View {
        let selected = controller.injectionMode == mode
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                controller.injectionMode = mode
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 14))
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.45))
                }
                Text(desc)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(1.5)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.accentColor.opacity(0.08) : cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.09), lineWidth: selected ? 1.25 : 0.75)
            )
        }
        .buttonStyle(.plain)
    }

    private func settingToggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            TactileSwitch(isOn: isOn, tint: .accentColor)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
    }

    // MARK: - 视觉质感与状态文案
    private var cardSurface: Color {
        Color(nsColor: .controlBackgroundColor).opacity(0.72)
    }

    private func cardBorder(accent: Color = Color.primary.opacity(0.09)) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(accent, lineWidth: 0.85)
    }

    private var statusAccent: Color {
        if !controller.serviceEnabled || !controller.isListening { return .secondary }
        if !controller.accessibilityGranted || !controller.acceptingInput { return .orange }
        return controller.connectedDevices.isEmpty ? .blue : .green
    }

    private var acceptingIconColor: Color {
        if !controller.serviceEnabled { return .secondary }
        return controller.acceptingInput ? .green : .orange
    }

    private var statusBadgeText: String {
        if !controller.serviceEnabled { return L10n.t("已关闭", "Off") }
        if !controller.isListening { return L10n.t("启动中", "Starting") }
        if !controller.acceptingInput { return L10n.t("已静音", "Muted") }
        if !controller.connectedDevices.isEmpty { return L10n.t("已连 \(controller.connectedDevices.count) 台", "\(controller.connectedDevices.count) Connected") }
        return L10n.t("待连接", "Ready")
    }

    private var heroHeadline: String {
        if !controller.serviceEnabled { return L10n.t("桥接服务已休眠", "Bridge Sleeping") }
        if !controller.isListening { return L10n.t("正在启动局域网服务…", "Starting Local Server…") }
        if !controller.acceptingInput { return L10n.t("接收已暂停（防误触锁）", "Input Muted (Safe Lock)") }
        if !controller.connectedDevices.isEmpty { return L10n.t("实时打字通路已建立", "Live Typing Active") }
        return L10n.t("等待 iPhone 扫码加入", "Waiting for iPhone")
    }

    private var heroSubline: String {
        if !controller.serviceEnabled { return L10n.t("点击下方开关或右侧按钮随时开启", "Toggle the switch below to start listening") }
        if !controller.acceptingInput { return L10n.t("手机端已同步锁定 · 按 ⌥⌘K 可一秒恢复", "iPhone canvas locked · press ⌥⌘K to resume") }
        if !controller.connectedDevices.isEmpty { return L10n.t("手机上键入或语音听写将直接落入 Mac 光标处", "Keystrokes & dictation stream directly to Mac") }
        return L10n.t("同一 Wi-Fi 下用 iPhone 相机扫描右侧二维码即可", "Scan the QR code with iPhone Camera on the same Wi-Fi")
    }
}
