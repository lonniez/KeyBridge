<p align="center">
  <img src="docs/assets/banner-en.svg" alt="KeyBridge — Real-time iPhone to Mac wireless keyboard" width="100%" />
</p>

<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/lonniez/KeyBridge/releases/latest"><img src="https://img.shields.io/badge/Download-macOS%20DMG%20(2%20MB)-C86442?style=flat-square&logo=apple&logoColor=white" alt="Download macOS DMG" /></a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B%20Universal-181715?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+ Universal" />
  <img src="https://img.shields.io/badge/Swift-5.10%2B%20%2F%206%20Native-2F7D65?style=flat-square&logo=swift&logoColor=white" alt="Pure Swift" />
  <img src="https://img.shields.io/badge/Dependencies-Zero-4A5568?style=flat-square&logoColor=white" alt="Zero Dependencies" />
  <img src="https://img.shields.io/badge/License-MIT-6B675E?style=flat-square" alt="MIT License" />
</p>

---

**KeyBridge** turns your iPhone into a **real-time wireless keyboard and voice dictation pad** for your Mac over your local Wi-Fi network — **without installing any iOS app, without touching your clipboard, and with instant physical-style kill switches.**

Apple's Continuity ecosystem gets surprisingly close, yet leaves one gap wide open:
- **Universal Clipboard** requires copy → paste and isn't real-time.
- **Universal Control** works across Macs and iPads, not iPhones.
- **iPhone Mirroring** types *from* Mac *to* iPhone — the opposite direction.
- **Bluetooth HID** is restricted on iOS (`CoreBluetooth` blocks standard HID `0x1812` peripheral advertising).

KeyBridge fills that gap cleanly with a single native macOS Swift app (~2 MB universal DMG installer) that serves a lightweight Safari/PWA canvas on your LAN.

<p align="center">
  <img src="docs/assets/demo.gif" alt="KeyBridge animated walkthrough of live typing, dictation diff, and ⌥⌘K mute lock" width="100%" />
  <br />
  <sub><em>Animated UI walkthrough illustrating live typing, dictation diff, and instant <code>⌥⌘K</code> mute lock.</em></sub>
</p>

<p align="center">
  <img src="docs/assets/showcase.png" alt="KeyBridge macOS console and iPhone Safari PWA interface" width="100%" />
</p>

---

## Why KeyBridge?

| Capability | Universal Clipboard | iPhone Mirroring | Remote Suites (Node/Electron) | **KeyBridge** |
| :--- | :---: | :---: | :---: | :---: |
| **Direction** | Copy / Paste | Mac → iPhone | iPhone → Mac | **iPhone → Mac (Live)** |
| **iOS App Install Required** | No | No | Usually / Terminal | **Zero install (Safari / PWA)** |
| **Clipboard Untouched** | No | Yes | Often uses paste | **Yes (`CGEvent` Direct Mode)** |
| **CJK IME & Dictation Revision** | Manual | N/A | Often drops/scrambles | **Grapheme prefix diff + `\u200B` sentinel** |
| **Instant Kill Switches** | Toggle Handoff | Close window | Rare | **3-tier switches + `⌥⌘K` global mute** |
| **Notched MacBook Friendly** | — | — | Menu-bar only | **Standalone window + Dock badge (`⌥⌘O`)** |
| **Third-Party Dependencies** | — | — | Heavy runtime | **Zero (Pure Apple Frameworks)** |

---

## Key Features

- **Scan & Type in 3 Seconds** — Open KeyBridge on Mac, scan the QR code with iPhone Camera, and start typing with any iOS keyboard (built-in 9-key/QWERTY, swipe, handwriting, iOS Dictation, or third-party IMEs). Add to Home Screen for a full-screen PWA feel.
- **Triple Kill-Switch Control**
  1. **Master Server Switch**: Closes the TCP listener, halts any queued input, and removes Bonjour advertising completely — zero open ports when off (and `⌥⌘K` will never reopen it).
  2. **Live Input Gate (`⌥⌘K`)**: Global shortcut that atomically cancels in-flight keystrokes, mutes injection on Mac, and locks the iPhone canvas (`readOnly`) in real time.
  3. **iPhone Local Lock**: One tap on the phone prevents accidental pocket keystrokes.
- **Zero Clipboard Pollution (Dual Injection Engine)**
  - **Direct Mode (Default)**: Injects Unicode via `CGEventKeyboardSetUnicodeString` in grapheme-safe chunks (`≤ 16` UTF-16 code units, dodging macOS's undocumented 20-unit truncation limit) with empty `keyUp` events (preventing duplicate characters in Electron/Chromium), active `IsSecureEventInputEnabled()` checks, and dynamic keyboard layout resolution (AZERTY / Dvorak / QWERTZ safe).
  - **Clipboard Fallback (Optional)**: For edge-case remote desktop or legacy apps, writes to `.currentHostOnly` + `org.nspasteboard.TransientType` pasteboard (skipping password manager `ConcealedType` items) and restores your previous clipboard after 300ms.
- **Built for Real Writing**
  - **Live Mode** streams every committed word & dictation correction directly to your active Mac cursor.
  - **Draft Mode** lets you dictate or edit a full paragraph first, then send (or send + Return) in one tap.
  - **Floating 4-Key Dock** (`Backspace`, `Shift+Return`, `⌘` Expand, `Return`) hugs the iOS keyboard via `visualViewport` without dismissing focus; tap `⌘` to reveal `← → ↑ ↓`, `Undo`, `⌘⏎`, `Tab`, and `Esc`.
- **Automatic Bilingual UI** — Automatically adapts to English or Simplified Chinese based on system/browser language (with `?lang=en` / `?lang=zh` override).

---

## Architecture & Security Model

<p align="center">
  <img src="docs/assets/architecture-en.svg" alt="KeyBridge architecture and triple-gate security pipeline" width="100%" />
</p>

All traffic stays strictly inside your local Wi-Fi network (AWDL disabled). WebSocket upgrades enforce a Keychain-backed 6-character pairing code verified in constant time, strict `Host`/`Origin` same-origin checks (`HTTP 403` on cross-site attempts), per-IP brute-force rate limiting (`HTTP 429`), and instant session revocation (`4001`) on code rotation. See [SECURITY.md](SECURITY.md) for the full threat model and honest plaintext LAN / password-field boundaries.

---

## Engineering Deep Dive: CJK IME, Dictation & Empty Backspace

Building a browser-based remote keyboard for iOS Safari hits two notorious WebKit edge cases: live dictation edits previous characters mid-sentence, and pressing Backspace in an empty `<textarea>` emits no input events at all.

<p align="center">
  <img src="docs/assets/ime-diff-flow-en.svg" alt="Grapheme-safe prefix diff and invisible zero-width space sentinel" width="100%" />
</p>

---

## Download & Quick Start

### Option 1: Direct Download (Recommended, ~2 MB Universal DMG)

1. Download **[KeyBridge-1.0.1-macOS-universal.dmg](https://github.com/lonniez/KeyBridge/releases/latest)** (supports both Apple Silicon & Intel Macs, macOS 14.0+).
   - Optional checksum verification (download the matching `.sha256` file alongside the `.dmg`):
     ```bash
     shasum -a 256 -c KeyBridge-1.0.1-macOS-universal.dmg.sha256
     ```
2. Open the `.dmg` and drag **KeyBridge.app** into **Applications**.
3. **First launch note (Not yet Apple-notarized)**: Because this open-source build uses ad-hoc signing without a paid Apple Developer ID, run once in Terminal to clear the download quarantine flag, then open normally:
   ```bash
   xattr -dr com.apple.quarantine /Applications/KeyBridge.app
   ```

### Option 2: Build from Source in ~15s (No Full Xcode Required)

Only **macOS 14.0+** and **Xcode Command Line Tools** are required:

```bash
git clone https://github.com/lonniez/KeyBridge.git
cd KeyBridge

# Run 10 Swift core/security self-tests + WebKit JavaScriptCore mobile tests
make test

# Build signed native app bundle -> dist/KeyBridge.app
make app

# Or build a universal drag-and-drop DMG -> dist/release/
make dmg
```

### First-Time Setup
1. **Grant Accessibility Permission (one-time)**: Click the orange banner in KeyBridge → *System Settings → Privacy & Security → Accessibility* → enable **KeyBridge**. It activates automatically within 2 seconds without restarting.
2. **Connect iPhone**: Make sure your iPhone and Mac are on the same Wi-Fi, scan the QR code with iPhone Camera, and start typing.
3. **Shortcuts**:
   - `⌥ ⌘ K` — Toggle live input mute/resume from any app (while server is on)
   - `⌥ ⌘ O` — Show/hide the KeyBridge control window (menu bar icon is optional in Preferences for crowded notched screens)

### Tip: Keep Accessibility Permission Across Rebuilds
By default, `./scripts/build_app.sh` uses ad-hoc signing (`--sign -`), which binds macOS TCC permissions to the binary's `cdhash`. If you plan to modify the code frequently, create a local self-signed Code Signing certificate in **Keychain Access** once, then build with:

```bash
KEYBRIDGE_SIGN_IDENTITY="Your Local Cert Name" ./scripts/build_app.sh
```

During **Debug** development (`swift run iPhoneKeyBridge`), you can also hot-reload the iPhone web UI from `~/Library/Application Support/KeyBridge/client.html` (disabled in Release builds for security).

---

## Project Structure

```text
Sources/
├── KeyBridgeCore/           # Zero-dependency core library (Swift 6 strict-concurrency ready)
│   ├── Protocol.swift       # Minimal-privilege bidirectional JSON WebSocket messages
│   ├── WebSocketCodec.swift # Pure RFC 6455 handshake, masking, security headers & frame codec
│   ├── LocalServer.swift    # Single-port NWListener (HTTP + WS + Bonjour + Origin/Host + 429 guard)
│   ├── TextInjector.swift   # Dual-engine injector (≤16 UTF-16 CGEvent, Secure Input, dynamic layout)
│   ├── NetworkUtils.swift   # Physical LAN IPv4 (filters utun/VPN) & .local resolver
│   └── WebClientHTML.swift  # Embedded zero-dependency iPhone Safari / PWA client
├── iPhoneKeyBridgeApp/      # Native SwiftUI/AppKit macOS desktop app (Keychain + Carbon hotkeys)
└── KeyBridgeSelfTest/       # Standalone 10-suite security & integration test runner
scripts/
├── build_app.sh             # Unified signed KeyBridge.app bundler
├── build_dmg.sh             # Universal (arm64 + x86_64) drag-and-drop DMG packager
└── test_web_client.py       # WebKit JavaScriptCore tests for mobile client JS
```

## Contributing & License

Contributions, bug reports, and IME compatibility reports are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).

Released under the [MIT License](LICENSE).
