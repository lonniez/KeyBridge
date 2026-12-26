# Changelog

All notable changes to **KeyBridge** are documented in this file.

## [1.0.1] - 2026-12-26

### Security
- **macOS Keychain storage**: Moved pairing code persistence from plaintext `UserDefaults` into the macOS Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`) and automatically purge legacy plaintext entries.
- **CSWSH & DNS Rebinding protection**: Added strict HTTP method (`GET`-only), `Host` allowlist, and WebSocket `Origin` same-origin checks (`403 Forbidden` on mismatch), plus `Content-Security-Policy`, `X-Frame-Options: DENY`, `X-Content-Type-Options: nosniff`, and `Referrer-Policy: no-referrer`.
- **Rate limiting & Slowloris defense**: Added per-IP brute-force lockout on `/ws` (`429 Too Many Requests` after 6 failed attempts in 60s), global/per-IP connection caps, 5-second idle timeouts on non-WebSocket sockets, 64 KB WebSocket payload limit, and per-message text length bounds.
- **Release hardening**: Disabled local `client.html` hot-reloading in Release builds (Debug-only with symlink rejection), disabled AWDL (`includePeerToPeer = false`), anonymized Bonjour service name to `KeyBridge`, and removed unused high-risk remote shortcut actions (`cmd_a`, `cmd_c`, `cmd_v`, `cmd_shift_z`) from the protocol.
- **Strict Master Switch boundary**: `⌥⌘K` now only toggles Live Input while the Master Server Switch is on and never restarts a stopped server.
- **Active Secure Input detection & atomic cancellation**: Actively checks `Carbon.IsSecureEventInputEnabled()` before injecting and atomically cancels in-flight keystroke chunks the instant input is muted, rotated, or stopped.

### Fixed
- **Non-QWERTY keyboard layouts**: Dynamically resolve physical key codes for `Cmd+Z` / `Cmd+V` via `TISCopyCurrentKeyboardLayoutInputSource` + `UCKeyTranslate` so AZERTY/Dvorak/QWERTZ users never trigger accidental `Cmd+W`.
- **Multi-IP `en0` sorting**: Fixed non-strict weak ordering in `NetworkUtils` address sorting and replaced deprecated `Host.current()` with `ProcessInfo.processInfo.hostName`.
- **iOS Safari edge cases**: Wrapped `localStorage` in a memory-backed fallback (preventing `SecurityError` crashes in restricted private browsing), blurred/locked `#inputArea` while muted to prevent input replay on resume, synced bottom sheets with `visualViewport` so the 6-character pairing modal stays above the iOS keyboard, prevented long-press callouts and stuck repeat timers on backgrounding, preserved `?lang=` query params, and reset the live buffer after cursor/undo keys.
- **Clipboard Fallback reliability**: Detected `ConcealedType` password pasteboards (falling back to Direct Mode), added bounded main-thread semaphore timeouts, verified `changeCount` before pasting, restored using `clearContents()` to preserve Universal Clipboard, and flushed pending restorations on app quit.
- **Full bilingual coverage**: Completed missing English translations across macOS menus, Dock badges, status bar tooltips, `/manifest.json`, iPhone `aria-label` attributes, and added dedicated English vector diagrams (`banner-en.svg`, `architecture-en.svg`, `ime-diff-flow-en.svg`).
- **Unified packaging & slim repository**: Unified `build_app.sh` and `build_dmg.sh` around `KeyBridge.app`, fixed Intel fallback arch labeling, expanded self-tests to 10 core cases plus `scripts/test_web_client.py`, verified Swift 6 compatibility, and reduced repository asset footprint by ~70%.

## [1.0.0] - 2026-12-26

### Added
- **Zero-install iPhone Safari / PWA client** served over single-port HTTP + RFC 6455 WebSocket (`Network.framework`) with Bonjour `.local` discovery and QR code pairing.
- **Pure Canvas mobile UI**: distraction-free adaptive light/dark canvas, dynamic status pill, 4-key floating dock closely anchored via `visualViewport`, expandable 8-key cursor/modifier bar, iOS bottom sheets, and 6-slot code entry.
- **CJK IME, dictation & empty-backspace engine**: `compositionstart/end` state machine, `Intl.Segmenter` grapheme-safe prefix diff, and invisible `\u200B` zero-width space sentinel for infinite backspacing.
- **Dual-engine macOS text injector**:
  - Default **Direct Mode** (`CGEventKeyboardSetUnicodeString` in `≤16` UTF-16 grapheme-safe chunks, empty `keyUp` to prevent Electron/Chromium duplicate characters, zero clipboard touch).
  - Optional **Clipboard Fallback Mode** (`.currentHostOnly` + `org.nspasteboard.TransientType` + automatic snapshot restore).
- **Triple kill-switch control**: Master Server switch, Live Input Gate (`⌥⌘K` global shortcut), and iPhone local lock.
- **Notch-friendly desktop console**: standalone frosted SwiftUI dual-column window (`⌥⌘O` toggle) with Dock status badge and optional menu bar icon.
- **Automatic bilingual UI** (English & Simplified Chinese) on both Mac and iPhone.
- **Built-in self-test suite** (`KeyBridgeSelfTest`).
