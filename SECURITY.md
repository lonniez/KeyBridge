# Security Policy

Because KeyBridge requires macOS **Accessibility** permission to inject synthetic keystrokes into the active application, transparency and explicit user control are first-class design goals.

## Security Model & Boundaries

1. **100% Local & Zero Telemetry**
   - KeyBridge never makes outbound internet requests, never connects to cloud relays, and ships with zero third-party packages.
   - All traffic stays strictly inside your local Wi-Fi network between your iPhone browser and your Mac.

2. **Pairing PIN Authentication**
   - Every WebSocket upgrade (`/ws`) requires the 6-digit pairing PIN verified in constant time. Unauthenticated requests receive `HTTP 401 Unauthorized`.
   - Rotating the PIN in the Mac console immediately closes all active WebSocket sessions with close code `4001`.

3. **Triple Kill-Switch Control**
   - **Master Server Switch**: Turning off "Local Network Server" cancels `NWListener`, removes the Bonjour advertisement, and closes the TCP port completely.
   - **Live Input Gate (`⌥⌘K`)**: Hard-blocks all incoming keystroke frames on the Mac side while pushing a locked state to connected iPhones.
   - **iPhone Local Lock**: One-tap lock on the phone prevents accidental pocket typing.

4. **Known Boundary: Plaintext LAN Transport (`HTTP / WS`)**
   - To keep iPhone setup truly zero-install (avoiding manual root CA profile installation for self-signed TLS certs on iOS), KeyBridge uses plaintext HTTP/WebSocket over your local network.
   - **Recommendation**: Use KeyBridge on trusted home or personal Wi-Fi networks. On public or shared Wi-Fi, toggle off the Master Server Switch (or quit the app with `⌘Q`).

5. **macOS Secure Input Protection**
   - macOS intentionally blocks synthetic `CGEvent` keystrokes inside password fields (Secure Input mode). KeyBridge respects this OS boundary and does not attempt to bypass it.

## Reporting a Vulnerability

If you discover a security issue (for example, an authentication bypass or protocol parsing flaw), please open a private security advisory on GitHub or contact the maintainers before public disclosure.
