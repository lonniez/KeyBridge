<p align="center">
  <img src="docs/assets/banner.svg" alt="KeyBridge — 实时通过 iPhone 键盘与语音打字到 Mac" width="100%" />
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong>
</p>

<p align="center">
  <a href="https://github.com/lonniez/KeyBridge/releases/latest"><img src="https://img.shields.io/badge/立即下载-macOS%20通用安装包%20(2%20MB)-C86442?style=flat-square&logo=apple&logoColor=white" alt="下载 macOS DMG" /></a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B%20M系列%2FIntel通用-181715?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+ Universal" />
  <img src="https://img.shields.io/badge/Swift-5.10%2B%20%2F%206%20纯原生-2F7D65?style=flat-square&logo=swift&logoColor=white" alt="纯原生 Swift" />
  <img src="https://img.shields.io/badge/第三方依赖-零依赖-4A5568?style=flat-square" alt="零依赖" />
  <img src="https://img.shields.io/badge/License-MIT-6B675E?style=flat-square" alt="MIT License" />
</p>

---

**KeyBridge** 是一款纯原生 Swift 打造的轻量级 macOS 工具：在同一 Wi-Fi 下，**无需在 iPhone 安装任何 App**，直接调用手机自带九宫格、全键盘、双拼、手写、iOS 语音听写或微信/搜狗输入法，**毫秒级实时打字到 Mac 当前光标处**，且**不碰剪贴板、由你随时掌控开关**。

苹果原生连续互通一直缺了这块拼图：
- **通用剪贴板（Universal Clipboard）**：需要手动复制 → 粘贴，不是实时打字，也无法单键开关。
- **通用控制（Universal Control）**：只支持 Mac ↔ iPad / Mac，官方不支持 iPhone。
- **iPhone 镜像（iPhone Mirroring）**：是 Mac 键盘打字到 iPhone，方向正好相反。
- **蓝牙 HID 限制**：iOS `CoreBluetooth` 禁止普通 App 模拟标准蓝牙键盘（`0x1812`）。

KeyBridge 用一个极轻量的纯原生 Mac 应用（通用 DMG 安装包仅约 2 MB，内置单端口 HTTP + WebSocket 服务）优雅补齐了这块短板。

<p align="center">
  <img src="docs/assets/demo.gif" alt="KeyBridge 实时打字、语音改词 Diff 与 ⌥⌘K 一键静音演示" width="100%" />
  <br />
  <sub><em>界面动效演示：展示实时打字、语音改词 Diff 纠错与 <code>⌥⌘K</code> 一键静音锁闭环。</em></sub>
</p>

<p align="center">
  <img src="docs/assets/showcase-zh.png" alt="KeyBridge Mac 控制台与 iPhone 极简画布实机展示" width="100%" />
</p>

---

## 核心差异对比

| 能力维度 | 苹果通用剪贴板 | iPhone 镜像 | 开源遥控全家桶 (Node/Electron) | **KeyBridge** |
| :--- | :---: | :---: | :---: | :---: |
| **输入方向** | 复制 / 粘贴 | Mac → iPhone | iPhone → Mac | **iPhone → Mac 实时直输** |
| **手机端是否装 App** | 不需要 | 不需要 | 需装 App 或终端启动 | **免安装（Safari 扫码 / 主屏幕 PWA）** |
| **是否污染剪贴板** | 覆盖剪贴板 | 否 | 多数靠粘贴实现 | **默认完全不碰剪贴板（`CGEvent` 直输）** |
| **中文选词与语音改字** | 手动 | 不适用 | 易乱飞拼音/丢字 | **字素前缀 Diff + `\u200B` 哨兵无限退格** |
| **防误触与开关控制** | 需关整个接力 | 关镜像窗 | 较少 | **三重独立开关 + 全局 `⌥⌘K` 一键静音** |
| **刘海屏状态栏友好** | — | — | 常驻状态栏易被遮 | **独立原生窗口 + Dock 角标（`⌥⌘O` 呼出）** |
| **第三方依赖** | — | — | 运行时臃肿 | **零依赖（100% 苹果原生框架）** |

---

## 功能亮点

- **扫码即用，3 秒上手**：iPhone 原生相机扫一下 Mac 窗口上的二维码即可打字；在 Safari 点「分享 → 添加到主屏幕」即可变成全屏类原生 App，配对码自动记住（无痕/禁 Cookie 模式也可安全内存降级不崩溃）。
- **三重物理感开关，绝不误触**
  1. **总开关「局域网服务」**：关闭后立刻刹停队列、停止监听端口并注销 Bonjour 广播，零端口暴露（关闭期间误按 `⌥⌘K` 绝不会绕过总开关重启端口）。
  2. **快开关「允许实时打字」（全局快捷键 `⌥⌘K`）**：服务在线时毫秒级硬刹停并拦截所有按键，同时锁住并失焦手机画布，再按一秒恢复。
  3. **手机端本地锁屏**：点击手机右上角暂停钮，放口袋也不怕误触或内容倒灌。
- **不碰剪贴板的双引擎注入**
  - **直输模式（默认推荐）**：使用 `CGEventKeyboardSetUnicodeString` 按完整字素簇切分为 `≤ 16` UTF-16 码元分块（规避 macOS 隐性 20 字符截断且绝不拆碎 Emoji），`keyUp` 留空防 Electron/Chrome 重复出字，主动检测 macOS Secure Input 密码框保护，并动态适配 AZERTY / Dvorak / QWERTZ 键盘布局。
  - **兼容粘贴模式（可选）**：面对个别不支持直输的远程桌面或特殊软件，一键切换为本机隔离剪贴板（检测密码管理器 `ConcealedType` 自动避让，使用 `.currentHostOnly` + `TransientType` 并在 0.3 秒后自动还原原剪贴板）。
- **专为手机真实打字场景打磨**
  - **实时模式** & **草稿模式** 一键切换：日常聊天/语音边说边上屏；长段落可先在草稿模式说完改好，一键「发送」或「发送并回车」（草稿内换行自动转 `Shift+Return` 防聊天软件提前误发）。
  - **极简 4 键悬浮 Dock**：通过 `visualViewport` 紧贴 iPhone 键盘上方（退格长按 · `⇧⏎` 换行 · `⌘` 展开 · 回车），点击绝不收起键盘；点 `⌘` 原地展开 `← → ↑ ↓ 撤销 ⌘发 Tab Esc` 8 键齐平微调条。
- **不占顶部状态栏**：默认采用独立毛玻璃窗口 + Dock 图标角标（`关`/`停`/已连台数）+ 全局 `⌥⌘O` 随时呼出；如果你想要顶部菜单栏图标，也可在偏好设置中自行开启。
- **完整中英文双语自动适配**：Mac 端窗口、系统顶栏菜单、Dock 角标与 iPhone 端网页均自动适配简体中文与英文。

---

## 架构原理与安全边界

<p align="center">
  <img src="docs/assets/architecture.svg" alt="KeyBridge 架构与三重开关安全链路" width="100%" />
</p>

所有输入数据仅在局域网内点对点直连（禁用 AWDL 近场广播），零云端中转、零遥测、零第三方库；6 位配对码存于 **macOS 钥匙串（Keychain）**、采用常量时间校验，并内置 `Host`/`Origin` 同源守卫（跨站 `403`）、单 IP 错码限速（`429`）与一键换码即刻踢旧连接（`4001`）。完整安全模型与明文局域网/网页密码框边界说明请参阅 [SECURITY.md](SECURITY.md)。

---

## 硬核细节：中文选词、语音改错与空框无限退格

<p align="center">
  <img src="docs/assets/ime-diff-flow.svg" alt="中文 IME 字素 Diff 与零宽空格哨兵机制" width="100%" />
</p>

---

## 直接下载与快速开始

### 方式一：直接下载安装包（推荐，仅 2 MB，M 系列 & Intel 通用）

1. 前往 **[Releases 页面下载 `KeyBridge-1.0.1-macOS-universal.dmg`](https://github.com/lonniez/KeyBridge/releases/latest)**（支持 macOS 14.0+）。
   - 可选校验 SHA-256 完整性（一并下载同名 `.sha256` 文件）：
     ```bash
     shasum -a 256 -c KeyBridge-1.0.1-macOS-universal.dmg.sha256
     ```
2. 双击打开 `.dmg`，将 **`KeyBridge.app`** 拖进 **Applications（应用程序）** 文件夹。
3. **首次打开说明（未购买 Apple 公证）**：由于开源版本暂未使用付费 Apple Developer 证书公证，首次打开如提示「无法验证开发者 / 已损坏」，在终端执行一次以下命令解除下载隔离后即可正常双击使用：
   ```bash
   xattr -dr com.apple.quarantine /Applications/KeyBridge.app
   ```

### 方式二：15 秒源码自编译（无需完整 Xcode）

仅需 **macOS 14.0+** 和系统自带的 **Xcode Command Line Tools**（`xcode-select --install`）：

```bash
git clone https://github.com/lonniez/KeyBridge.git
cd KeyBridge

# 运行 10 组核心安全/端到端自测 + WebKit JavaScriptCore 前端测试
make test

# 编译打包为独立原生应用 -> dist/KeyBridge.app
make app

# 或构建 Apple Silicon + Intel 通用 DMG -> dist/release/
make dmg
```

### 首次使用（一次性授权）
1. **开启辅助功能权限**：点击 KeyBridge 窗口底部的橙色提示条，前往 *系统设置 → 隐私与安全性 → 辅助功能* 勾选 **KeyBridge**（开启后 2 秒内自动变绿生效，无需重启）。
2. **手机扫码连接**：确保 iPhone 与 Mac 在同一 Wi-Fi，用 iPhone 相机扫码即可实时打字。
3. **常用全局快捷键**：
   - `⌥ ⌘ K`：服务开启状态下，在任意软件中一键暂停 / 恢复实时输入
   - `⌥ ⌘ O`：随时唤出 / 隐藏 KeyBridge 控制窗口

### 进阶技巧：开发重编译不掉辅助功能权限
- 默认 `./scripts/build_app.sh` 使用 ad-hoc 临时签名（`--sign -`），重新编译后因文件哈希变化会导致 macOS 要求重新勾选辅助功能权限。如果你计划长期二次开发，在「钥匙串访问」里建一张本地自签名代码签名证书，打包时指定即可永久不掉权限：
  ```bash
  KEYBRIDGE_SIGN_IDENTITY="你的本地证书名" ./scripts/build_app.sh
  ```
- 在 **Debug 调试模式**（`swift run iPhoneKeyBridge`）下修改手机端 UI 时，可将自定义 HTML 放进 `~/Library/Application Support/KeyBridge/client.html` 实时热加载（为保证安全，Release 正式包已禁用该覆盖路径）。

---

## 开源协议

基于 [MIT License](LICENSE) 开源，欢迎提 Issue、PR 与分享你的使用反馈！
