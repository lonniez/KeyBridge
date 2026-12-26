# Changelog

All notable changes to **KeyBridge** are documented in this file.

## [1.0.0] - 2026-12-26

### Added
- **Zero-install iPhone Safari / PWA client** served over single-port HTTP + RFC 6455 WebSocket (`Network.framework`) with Bonjour `.local` discovery and QR code pairing.
- **Pure Canvas mobile UI**: distraction-free adaptive light/dark canvas, dynamic status pill, 4-key floating dock closely anchored via `visualViewport`, expandable 8-key cursor/modifier bar, iOS bottom sheets, and 6-slot PIN entry.
- **CJK IME, dictation & empty-backspace engine**: `compositionstart/end` state machine, `Intl.Segmenter` grapheme-safe prefix diff, and invisible `\u200B` zero-width space sentinel for infinite backspacing.
- **Dual-engine macOS text injector**:
  - Default **Direct Mode** (`CGEventKeyboardSetUnicodeString` in `≤16` UTF-16 grapheme-safe chunks, empty `keyUp` to prevent Electron/Chromium duplicate characters, zero clipboard touch).
  - Optional **Clipboard Fallback Mode** (`.currentHostOnly` + `org.nspasteboard.TransientType` + 250ms snapshot restore).
- **Triple kill-switch control**: Master Server switch, Live Input Gate (`⌥⌘K` global shortcut), and iPhone local lock.
- **Notch-friendly desktop console**: standalone frosted SwiftUI dual-column window (`⌥⌘O` toggle) with Dock status badge and optional menu bar icon.
- **Automatic bilingual UI** (English & Simplified Chinese) on both Mac and iPhone.
- **Built-in self-test suite** (`KeyBridgeSelfTest`) covering RFC 6455 handshake vectors, fragmented frames, UTF-16 chunking, constant-time PIN auth, and end-to-end WebSocket pause/resume gates.
