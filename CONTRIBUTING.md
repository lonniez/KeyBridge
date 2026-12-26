# Contributing to KeyBridge

Thanks for considering contributing! KeyBridge is intentionally lightweight, native Swift, and zero-dependency.

## Local Development

Requirements:
- macOS 14.0+ (Apple Silicon or Intel)
- Xcode Command Line Tools (`xcode-select --install`) — full Xcode.app is **not** required.

```bash
# Run all 10 core Swift self-tests + WebKit JavaScriptCore mobile client tests
make test

# Build signed native app bundle -> dist/KeyBridge.app
make app

# Build universal drag-and-drop DMG -> dist/release/
make dmg

# Build & install to /Applications/KeyBridge.app
make install
```

### Hot-reloading the iPhone Web Client (Debug Builds Only)

When iterating on the mobile web UI (`Sources/KeyBridgeCore/WebClientHTML.swift`), **Debug builds** (`swift run iPhoneKeyBridge`) check for an optional regular file (symlinks are rejected) at:

```
~/Library/Application Support/KeyBridge/client.html
```

Refreshing Safari on your iPhone immediately serves that file without recompiling the Mac binary. Release builds (`make app` / `make dmg`) always disable local file overrides for security. Remember to fold your final changes back into `WebClientHTML.swift` before opening a PR.

## Pull Request Guidelines

- Keep `KeyBridgeCore` free of external third-party dependencies and compatible with both Swift 5.10+ and Swift 6 strict concurrency.
- Run `make test` to verify both `KeyBridgeSelfTest` and `scripts/test_web_client.py` pass.
- Test CJK IME composition (`compositionstart` / `compositionend`), voice dictation revisions, and empty-canvas backspace on real iOS Safari when touching the web client.
- Preserve privacy-first defaults (no cloud calls, no AWDL exposure, Keychain-backed pairing code, zero clipboard touch in Direct Mode).
