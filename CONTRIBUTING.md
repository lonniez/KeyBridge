# Contributing to KeyBridge

Thanks for considering contributing! KeyBridge is intentionally lightweight, native Swift, and zero-dependency.

## Local Development

Requirements:
- macOS 14.0+ (Apple Silicon or Intel)
- Xcode Command Line Tools (`xcode-select --install`) — full Xcode.app is **not** required.

```bash
# Run core unit & end-to-end server self-tests
make test

# Build release app bundle -> dist/iPhoneKeyBridge.app
make app

# Build & install to /Applications
make install
```

### Hot-reloading the iPhone Web Client (No Recompile Needed)

If you are iterating on the mobile web UI (`Sources/KeyBridgeCore/WebClientHTML.swift`), `LocalServer` checks for an optional override file at:

```
~/Library/Application Support/KeyBridge/client.html
```

When present, refreshing Safari on your iPhone serves that file immediately without recompiling the Mac binary (so macOS Accessibility permissions stay intact while iterating). Remember to fold your final changes back into `WebClientHTML.swift` before opening a PR.

## Pull Request Guidelines

- Keep `KeyBridgeCore` free of external third-party dependencies.
- Run `make test` and verify the iPhone web script passes WebKit `JavaScriptCore` checks.
- Test CJK IME composition (`compositionstart` / `compositionend`), voice dictation revisions, and empty-canvas backspace on real iOS Safari when touching the web client.
- Follow the project's privacy-first defaults (no cloud calls, no clipboard pollution in Direct Mode).
