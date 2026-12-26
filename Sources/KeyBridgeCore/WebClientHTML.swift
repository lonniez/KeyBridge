import Foundation

/// 内嵌零依赖 iPhone Safari / PWA 网页端（Pure Canvas 极简高级交互设计）
public enum WebClientHTML {
    public static func render() -> String {
        return #"""
<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover" />
  <meta name="apple-mobile-web-app-capable" content="yes" />
  <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent" />
  <meta name="apple-mobile-web-app-title" content="KeyBridge" />
  <meta name="format-detection" content="telephone=no" />
  <link rel="manifest" href="/manifest.json" />
  <link rel="apple-touch-icon" href="/apple-touch-icon.png" />
  <title>KeyBridge</title>
  <style>
    :root {
      --bg: #ffffff;
      --bg-subtle: #f5f5f7;
      --pill: rgba(118, 118, 128, 0.10);
      --pill-hover: rgba(118, 118, 128, 0.16);
      --sheet: #ffffff;
      --hairline: rgba(0, 0, 0, 0.065);
      --text: #09090b;
      --text-2: #71717a;
      --text-3: #a1a1aa;
      --primary: #09090b;
      --primary-text: #ffffff;
      --green: #10b981;
      --green-glow: rgba(16, 185, 129, 0.22);
      --amber: #f59e0b;
      --amber-soft: rgba(245, 158, 11, 0.14);
      --red: #ef4444;
      --red-soft: rgba(239, 68, 68, 0.12);
      --float-bg: rgba(250, 250, 250, 0.86);
      --float-shadow: 0 8px 28px rgba(0, 0, 0, 0.08), 0 0 0 0.5px rgba(0, 0, 0, 0.07);
      --overlay-bg: rgba(255, 255, 255, 0.72);
    }

    @media (prefers-color-scheme: dark) {
      :root {
        --bg: #000000;
        --bg-subtle: #111216;
        --pill: rgba(255, 255, 255, 0.085);
        --pill-hover: rgba(255, 255, 255, 0.14);
        --sheet: #16171b;
        --hairline: rgba(255, 255, 255, 0.085);
        --text: #fafafa;
        --text-2: #8e8e93;
        --text-3: #52525b;
        --primary: #fafafa;
        --primary-text: #09090b;
        --green: #34d399;
        --green-glow: rgba(52, 211, 153, 0.24);
        --amber: #fbbf24;
        --amber-soft: rgba(251, 191, 36, 0.15);
        --red: #f87171;
        --red-soft: rgba(248, 113, 113, 0.16);
        --float-bg: rgba(24, 24, 28, 0.84);
        --float-shadow: 0 10px 32px rgba(0, 0, 0, 0.55), 0 0 0 0.5px rgba(255, 255, 255, 0.10);
        --overlay-bg: rgba(0, 0, 0, 0.68);
      }
    }

    * {
      box-sizing: border-box;
      -webkit-tap-highlight-color: transparent;
    }

    html, body {
      margin: 0;
      padding: 0;
      width: 100%;
      height: 100%;
      overflow: hidden;
      background: var(--bg);
      color: var(--text);
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "SF Pro Text", "PingFang SC", sans-serif;
      -webkit-font-smoothing: antialiased;
      overscroll-behavior: none;
    }

    #app {
      position: fixed;
      inset: 0;
      z-index: 1;
      height: 100dvh;
      display: flex;
      flex-direction: column;
      padding-top: env(safe-area-inset-top, 0px);
      padding-bottom: env(safe-area-inset-bottom, 0px);
      background: var(--bg);
    }

    body.keyboard-open #app {
      padding-bottom: 0;
    }

    body.modal-open .dock-area {
      visibility: hidden;
    }

    /* ============================================================
       1. 极简无边框顶栏：灵动状态胶囊 + 暂停锁 + 更多
       ============================================================ */
    .topbar {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      padding: 12px 18px 8px;
      flex-shrink: 0;
      z-index: 6;
    }

    .status-capsule {
      display: inline-flex;
      align-items: center;
      gap: 8px;
      height: 34px;
      padding: 0 12px 0 11px;
      border-radius: 999px;
      border: none;
      background: var(--pill);
      color: var(--text);
      font-size: 13px;
      font-weight: 600;
      letter-spacing: -0.01em;
      max-width: 62%;
      cursor: pointer;
      transition: background 0.18s ease, transform 0.12s ease;
    }

    .status-capsule:active {
      transform: scale(0.97);
      background: var(--pill-hover);
    }

    .pulse-dot {
      width: 7.5px;
      height: 7.5px;
      border-radius: 50%;
      background: var(--red);
      flex-shrink: 0;
      transition: background 0.25s ease, box-shadow 0.25s ease;
    }

    .pulse-dot.ok {
      background: var(--green);
      box-shadow: 0 0 0 4px var(--green-glow);
    }

    .pulse-dot.paused {
      background: var(--amber);
      box-shadow: 0 0 0 4px var(--amber-soft);
    }

    .pulse-dot.off {
      background: var(--red);
      box-shadow: 0 0 0 4px var(--red-soft);
    }

    .capsule-host {
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }

    .capsule-meta {
      font-size: 11.5px;
      font-weight: 500;
      color: var(--text-2);
      font-variant-numeric: tabular-nums;
      flex-shrink: 0;
    }

    .top-right {
      display: flex;
      align-items: center;
      gap: 8px;
      flex-shrink: 0;
    }

    .mode-chip {
      height: 34px;
      padding: 0 12px;
      border-radius: 999px;
      border: none;
      background: var(--pill);
      color: var(--text-2);
      font-size: 12.5px;
      font-weight: 600;
      cursor: pointer;
      transition: all 0.16s ease;
    }

    .mode-chip.is-draft {
      background: var(--primary);
      color: var(--primary-text);
    }

    .circle-btn {
      width: 34px;
      height: 34px;
      border-radius: 50%;
      border: none;
      background: var(--pill);
      color: var(--text);
      display: inline-flex;
      align-items: center;
      justify-content: center;
      cursor: pointer;
      transition: background 0.16s ease, transform 0.12s ease, color 0.16s ease;
    }

    .circle-btn:active {
      transform: scale(0.93);
      background: var(--pill-hover);
    }

    .circle-btn.is-paused {
      background: var(--amber-soft);
      color: var(--amber);
    }

    .circle-btn svg {
      width: 16px;
      height: 16px;
    }

    /* 轻量提醒条（仅权限缺失等异常时现身） */
    .notice {
      display: none;
      margin: 2px 18px 4px;
      padding: 9px 13px;
      border-radius: 12px;
      font-size: 12.5px;
      font-weight: 500;
      line-height: 1.45;
      background: var(--amber-soft);
      color: var(--amber);
      flex-shrink: 0;
    }

    .notice.show { display: block; }

    /* ============================================================
       2. 纯净无边空气画布（焦点 100% 归还给文字）
       ============================================================ */
    .canvas-wrap {
      position: relative;
      flex: 1;
      min-height: 0;
      display: flex;
      flex-direction: column;
      padding: 6px 20px 0;
    }

    .echo-line {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      min-height: 22px;
      margin-bottom: 4px;
      flex-shrink: 0;
    }

    .echo-text {
      font-size: 12.5px;
      color: var(--text-3);
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
      flex: 1;
    }

    .echo-pulse {
      font-size: 11.5px;
      font-weight: 600;
      font-variant-numeric: tabular-nums;
      color: var(--green);
      opacity: 0;
      transform: translateY(2px);
      transition: opacity 0.2s ease, transform 0.2s ease;
      flex-shrink: 0;
    }

    .echo-pulse.show {
      opacity: 1;
      transform: translateY(0);
    }

    #inputArea {
      width: 100%;
      flex: 1;
      min-height: 0;
      border: none;
      outline: none;
      resize: none;
      padding: 6px 0 24px;
      background: transparent;
      color: var(--text);
      font-size: 21px;
      font-weight: 400;
      line-height: 1.62;
      letter-spacing: -0.005em;
      font-family: inherit;
      caret-color: var(--green);
      -webkit-appearance: none;
      transition: filter 0.22s ease, opacity 0.22s ease;
    }

    #inputArea::placeholder {
      color: var(--text-3);
      font-weight: 400;
    }

    .canvas-wrap.locked #inputArea {
      filter: blur(5px);
      opacity: 0.28;
      pointer-events: none;
    }

    /* 柔和无压迫感锁屏浮层 */
    .lock-veil {
      position: absolute;
      inset: 0;
      display: none;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      gap: 10px;
      padding: 28px;
      text-align: center;
      background: var(--overlay-bg);
      z-index: 4;
    }

    .lock-veil.show { display: flex; }

    .lock-emblem {
      width: 48px;
      height: 48px;
      border-radius: 16px;
      background: var(--pill);
      color: var(--amber);
      display: flex;
      align-items: center;
      justify-content: center;
      margin-bottom: 2px;
    }

    .lock-emblem.is-off {
      color: var(--text-2);
    }

    .lock-title {
      font-size: 17px;
      font-weight: 700;
      letter-spacing: -0.02em;
    }

    .lock-desc {
      font-size: 13.5px;
      color: var(--text-2);
      max-width: 248px;
      line-height: 1.5;
    }

    .lock-actions {
      display: flex;
      gap: 8px;
      margin-top: 8px;
    }

    .btn-pill-primary {
      border: none;
      background: var(--primary);
      color: var(--primary-text);
      font-size: 13.5px;
      font-weight: 600;
      padding: 10px 20px;
      border-radius: 999px;
      cursor: pointer;
    }

    .btn-pill-soft {
      border: none;
      background: var(--pill);
      color: var(--text);
      font-size: 13.5px;
      font-weight: 600;
      padding: 10px 16px;
      border-radius: 999px;
      cursor: pointer;
    }

    /* ============================================================
       3. 紧贴键盘正上方的极简悬浮胶囊 Dock（默认仅 4 个核心动作）
       ============================================================ */
    .dock-area {
      flex-shrink: 0;
      padding: 6px 14px 10px;
      display: flex;
      flex-direction: column;
      gap: 8px;
      z-index: 5;
    }

    /* 可折叠的精简扩展行：8 枚键刚好整排齐平无裁切 */
    .extra-bar {
      display: none;
      align-items: center;
      justify-content: space-between;
      gap: 4px;
      padding: 5px 6px;
      border-radius: 16px;
      background: var(--float-bg);
      backdrop-filter: blur(22px);
      -webkit-backdrop-filter: blur(22px);
      box-shadow: var(--float-shadow);
    }

    .extra-bar.show { display: flex; }

    .floating-dock {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      padding: 6px 7px;
      border-radius: 20px;
      background: var(--float-bg);
      backdrop-filter: blur(24px);
      -webkit-backdrop-filter: blur(24px);
      box-shadow: var(--float-shadow);
    }

    .dock-group {
      display: flex;
      align-items: center;
      gap: 4px;
    }

    .act-btn {
      height: 36px;
      min-width: 36px;
      padding: 0 11px;
      gap: 5px;
      border: none;
      border-radius: 13px;
      background: transparent;
      color: var(--text);
      font-size: 13px;
      font-weight: 600;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      user-select: none;
      -webkit-user-select: none;
      -webkit-touch-callout: none;
      touch-action: manipulation;
      transition: background 0.12s ease, transform 0.1s ease, color 0.12s ease;
    }

    .act-btn svg {
      width: 16px;
      height: 16px;
      stroke-width: 2;
    }

    .act-btn:active, .act-btn.active-press {
      background: var(--pill-hover);
      transform: scale(0.93);
    }

    .act-btn.is-open {
      background: var(--pill-hover);
    }

    .act-btn.subtle {
      color: var(--text-2);
    }

    .act-btn.danger {
      color: var(--red);
    }

    .act-btn.send-primary {
      height: 36px;
      padding: 0 16px;
      border-radius: 14px;
      background: var(--primary);
      color: var(--primary-text);
      font-weight: 650;
      letter-spacing: -0.01em;
    }

    .act-btn.send-primary:active, .act-btn.send-primary.active-press {
      opacity: 0.84;
      transform: scale(0.95);
      background: var(--primary);
    }

    .act-btn.send-accent {
      height: 36px;
      padding: 0 14px;
      border-radius: 14px;
      background: var(--pill);
      color: var(--text);
    }

    .mini-key {
      flex: 1 1 0;
      height: 33px;
      min-width: 0;
      padding: 0 4px;
      border: none;
      border-radius: 10px;
      background: var(--pill);
      color: var(--text);
      font-size: 11.5px;
      font-weight: 600;
      white-space: nowrap;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      user-select: none;
      -webkit-user-select: none;
      -webkit-touch-callout: none;
      touch-action: manipulation;
      transition: transform 0.08s ease, background 0.1s ease;
    }

    .mini-key svg {
      width: 15px;
      height: 15px;
      stroke-width: 2.1;
    }

    .mini-key:active, .mini-key.active-press {
      transform: scale(0.92);
      background: var(--pill-hover);
    }

    /* 隐藏非当前模式 Dock */
    .hidden { display: none !important; }

    /* ============================================================
       4. iOS 原生风底部抽屉 Sheet（低频功能收纳 + 6 格高级配对码）
       ============================================================ */
    .backdrop {
      position: fixed;
      top: 0;
      left: 0;
      right: 0;
      height: 100dvh;
      background: rgba(0, 0, 0, 0.50);
      backdrop-filter: blur(10px);
      -webkit-backdrop-filter: blur(10px);
      display: none;
      align-items: flex-end;
      justify-content: center;
      z-index: 100;
      isolation: isolate;
    }

    .backdrop.show { display: flex; }

    .sheet {
      position: relative;
      z-index: 101;
      width: 100%;
      max-width: 440px;
      max-height: 92%;
      overflow-y: auto;
      background: var(--sheet);
      border-top-left-radius: 26px;
      border-top-right-radius: 26px;
      border-top: 0.5px solid var(--hairline);
      box-shadow: 0 -14px 40px rgba(0, 0, 0, 0.30);
      padding: 10px 20px calc(24px + env(safe-area-inset-bottom, 0px));
    }

    body.keyboard-open .sheet {
      padding-bottom: 16px;
    }

    .sheet-grabber {
      width: 36px;
      height: 4px;
      border-radius: 999px;
      background: var(--text-3);
      opacity: 0.45;
      margin: 0 auto 16px;
    }

    .sheet-title {
      font-size: 16px;
      font-weight: 700;
      letter-spacing: -0.02em;
      margin: 0 0 14px;
    }

    .sheet-list {
      display: flex;
      flex-direction: column;
      gap: 8px;
    }

    .sheet-row {
      width: 100%;
      display: flex;
      align-items: center;
      justify-content: space-between;
      padding: 13px 15px;
      border-radius: 15px;
      border: none;
      background: var(--pill);
      color: var(--text);
      font-size: 14.5px;
      font-weight: 550;
      text-align: left;
      cursor: pointer;
    }

    .sheet-row:active {
      background: var(--pill-hover);
    }

    .sheet-row .sub {
      font-size: 12px;
      font-weight: 500;
      color: var(--text-2);
    }

    /* 6 格验证码风配对码输入框 */
    .pin-wrap {
      position: relative;
      margin: 14px 0 10px;
    }

    .pin-slots {
      display: grid;
      grid-template-columns: repeat(6, 1fr);
      gap: 8px;
      pointer-events: none;
    }

    .pin-slot {
      height: 52px;
      border-radius: 13px;
      background: var(--pill);
      border: 1.5px solid transparent;
      display: flex;
      align-items: center;
      justify-content: center;
      font-size: 22px;
      font-weight: 700;
      font-family: ui-monospace, "SF Mono", Menlo, monospace;
      color: var(--text);
      transition: border-color 0.15s ease, background 0.15s ease;
    }

    .pin-slot.active {
      border-color: var(--text);
      background: var(--bg-subtle);
    }

    .pin-real-input {
      position: absolute;
      inset: 0;
      width: 100%;
      height: 100%;
      opacity: 0.01;
      font-size: 22px;
      border: none;
      outline: none;
      background: transparent;
      color: transparent;
      caret-color: transparent;
    }

    .modal-err {
      font-size: 12.5px;
      color: var(--red);
      min-height: 18px;
      margin-bottom: 10px;
    }
  </style>
</head>
<body>
  <div id="app">
    <!-- 1. 极简无边框顶栏 -->
    <header class="topbar">
      <button id="statusCapsule" class="status-capsule" type="button" aria-label="连接状态">
        <span class="pulse-dot off" id="statusDot"></span>
        <span class="capsule-host" id="statusTitle">连接中…</span>
        <span class="capsule-meta" id="statusSub"></span>
      </button>

      <div class="top-right">
        <button id="btnModeToggle" class="mode-chip" type="button">实时</button>
        <button id="btnLocalPause" class="circle-btn" type="button" aria-label="暂停或继续同步">
          <svg id="iconPause" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><rect x="6" y="5" width="4" height="14" rx="1.2"/><rect x="14" y="5" width="4" height="14" rx="1.2"/></svg>
          <svg id="iconPlay" class="hidden" viewBox="0 0 24 24" fill="currentColor"><path d="M8 5.8v12.4a1 1 0 0 0 1.54.84l9.6-6.2a1 1 0 0 0 0-1.68l-9.6-6.2A1 1 0 0 0 8 5.8Z"/></svg>
        </button>
        <button id="btnMore" class="circle-btn" type="button" aria-label="更多设置">
          <svg viewBox="0 0 24 24" fill="currentColor"><circle cx="6" cy="12" r="1.75"/><circle cx="12" cy="12" r="1.75"/><circle cx="18" cy="12" r="1.75"/></svg>
        </button>
      </div>
    </header>

    <div id="banner" class="notice"></div>

    <!-- 2. 纯净无边空气画布 -->
    <main class="canvas-wrap" id="canvasWrap">
      <div class="echo-line">
        <div class="echo-text" id="historyPreview">点这里，直接用键盘或语音输入到 Mac</div>
        <span class="echo-pulse" id="syncBadge"></span>
      </div>

      <textarea
        id="inputArea"
        autocomplete="off"
        autocapitalize="off"
        spellcheck="false"
        enterkeyhint="send"
        placeholder="开始输入…"
      ></textarea>

      <!-- 柔和防误触锁屏 -->
      <div id="pauseOverlay" class="lock-veil">
        <div class="lock-emblem" id="lockEmblem">
          <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="11" width="16" height="10" rx="2.5"/><path d="M8 11V7.5a4 4 0 0 1 8 0V11"/></svg>
        </div>
        <div class="lock-title" id="overlayTitle">已暂停同步</div>
        <div class="lock-desc" id="overlayDesc">当前误触不会发到 Mac</div>
        <div class="lock-actions">
          <button id="btnOverlayResume" class="btn-pill-primary" type="button">恢复输入</button>
          <button id="btnOverlayDraft" class="btn-pill-soft" type="button">先写草稿</button>
        </div>
      </div>
    </main>

    <!-- 3. 悬浮胶囊交互 Dock（紧贴键盘上方，克制极简） -->
    <div class="dock-area">
      <!-- 按需展开的微调控制条（8 枚键刚好满屏齐平，零裁切） -->
      <div id="extraBar" class="extra-bar">
        <button id="keyLeft" class="mini-key" data-key="left" data-repeat="1" type="button" aria-label="左">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>
        </button>
        <button id="keyRight" class="mini-key" data-key="right" data-repeat="1" type="button" aria-label="右">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"><polyline points="9 18 15 12 9 6"/></svg>
        </button>
        <button id="keyUp" class="mini-key" data-key="up" data-repeat="1" type="button" aria-label="上">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"><polyline points="18 15 12 9 6 15"/></svg>
        </button>
        <button id="keyDown" class="mini-key" data-key="down" data-repeat="1" type="button" aria-label="下">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 12 15 18 9"/></svg>
        </button>
        <button class="mini-key" data-key="cmd_z" id="keyUndo" type="button">撤销</button>
        <button class="mini-key" data-key="cmd_enter" id="keyCmdEnter" type="button">⌘发</button>
        <button class="mini-key" data-key="tab" type="button">Tab</button>
        <button class="mini-key" data-key="escape" type="button">Esc</button>
      </div>

      <!-- 实时模式主悬浮条（只放 4 个最高频核心操作） -->
      <div id="liveDock" class="floating-dock">
        <div class="dock-group">
          <button id="keyBackspace" class="act-btn danger" data-key="backspace" data-repeat="1" type="button" aria-label="退格">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"><path d="M21 4H8l-7 8 7 8h13a2 2 0 0 0 2-2V6a2 2 0 0 0-2-2z"/><line x1="18" y1="9" x2="12" y2="15"/><line x1="12" y1="9" x2="18" y2="15"/></svg>
          </button>
          <button class="act-btn" data-key="shift_enter" id="keyShiftEnter" type="button">换行</button>
          <button class="act-btn subtle" id="btnToggleExtra" type="button" aria-label="更多按键">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"><path d="M18 3a3 3 0 0 0-3 3v12a3 3 0 0 0 3 3 3 3 0 0 0 3-3 3 3 0 0 0-3-3H6a3 3 0 0 0-3 3 3 3 0 0 0 3 3 3 3 0 0 0 3-3V6a3 3 0 0 0-3-3 3 3 0 0 0-3 3 3 3 0 0 0 3 3h12a3 3 0 0 0 3-3 3 3 0 0 0-3-3z"/></svg>
          </button>
        </div>

        <button class="act-btn send-primary" data-key="enter" type="button">
          <span id="keyEnterLabel">回车</span>
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"><polyline points="9 10 4 15 9 20"/><path d="M20 4v7a4 4 0 0 1-4 4H4"/></svg>
        </button>
      </div>

      <!-- 草稿模式主悬浮条 -->
      <div id="draftDock" class="floating-dock hidden">
        <button class="act-btn subtle" id="btnDraftClear" type="button">清空</button>
        <div class="dock-group">
          <button class="act-btn send-accent" id="btnDraftSend" type="button">发送</button>
          <button class="act-btn send-primary" id="btnDraftSendEnter" type="button">
            <span id="btnDraftSendEnterLabel">发送并回车</span>
          </button>
        </div>
      </div>
    </div>
  </div>

  <!-- 更多操作底部抽屉 -->
  <div id="moreSheet" class="backdrop">
    <div class="sheet">
      <div class="sheet-grabber"></div>
      <h3 class="sheet-title" id="sheetTitle">输入设置</h3>
      <div class="sheet-list">
        <button id="sheetSwitchMode" class="sheet-row" type="button">
          <span id="sheetSwitchModeTitle">切换输入模式</span>
          <span class="sub" id="sheetModeLabel">当前：实时同步</span>
        </button>
        <button id="sheetClearScreen" class="sheet-row" type="button">
          <span id="sheetClearScreenTitle">清空手机画布</span>
          <span class="sub" id="sheetClearScreenSub">不影响 Mac 已有文字</span>
        </button>
        <button id="sheetOpenToken" class="sheet-row" type="button">
          <span id="sheetOpenTokenTitle">更改 6 位配对码</span>
          <span class="sub" id="sheetTokenHint">已保存</span>
        </button>
      </div>
    </div>
  </div>

  <!-- 6 格高级配对码输入抽屉 -->
  <div id="tokenModal" class="backdrop">
    <div class="sheet">
      <div class="sheet-grabber"></div>
      <h3 class="sheet-title" id="tokenTitle">输入 Mac 配对码</h3>
      <div id="tokenDesc" style="font-size:13px;color:var(--text-2);line-height:1.5;">
        输入 Mac 端 KeyBridge 窗口上的 6 位配对码，或直接用相机扫描二维码自动连接。
      </div>
      <div class="pin-wrap">
        <div class="pin-slots" id="pinSlots">
          <div class="pin-slot"></div>
          <div class="pin-slot"></div>
          <div class="pin-slot"></div>
          <div class="pin-slot"></div>
          <div class="pin-slot"></div>
          <div class="pin-slot"></div>
        </div>
        <input id="tokenInput" class="pin-real-input" autocomplete="off" autocorrect="off" autocapitalize="characters" spellcheck="false" enterkeyhint="done" />
      </div>
      <div id="tokenError" class="modal-err"></div>
      <button id="btnSaveToken" class="btn-pill-primary" style="width:100%;padding:13px;" type="button">连接 Mac</button>
    </div>
  </div>

  <script>
    (function () {
      'use strict';

      // ============================================================
      // 0. 轻量双语自动适配 & 安全存储（兼容无痕/禁用 Cookie 模式）
      // ============================================================
      const urlParamsInit = new URLSearchParams(window.location.search);
      const langParam = (urlParamsInit.get('lang') || '').toLowerCase();
      const isZh = langParam ? langParam.startsWith('zh') : ((navigator.language || 'zh').toLowerCase().startsWith('zh'));
      const T = (zh, en) => (isZh ? zh : en);

      if (document.documentElement) {
        document.documentElement.lang = isZh ? 'zh-CN' : 'en';
      }

      const memoryStorage = Object.create(null);
      function safeGetStorage(key) {
        try {
          return window.localStorage.getItem(key);
        } catch (_) {
          return key in memoryStorage ? memoryStorage[key] : null;
        }
      }
      function safeSetStorage(key, value) {
        const strVal = String(value);
        memoryStorage[key] = strVal;
        try {
          window.localStorage.setItem(key, strVal);
        } catch (_) {}
      }

      // ============================================================
      // 1. 纯函数工具：Unicode 字素切分、配对码清洗与最长公共前缀 Diff
      // ============================================================
      const SENTINEL = '\u200B';
      const MAX_LIVE_BUFFER_GRAPHEMES = 160;
      const TRIM_KEEP_GRAPHEMES = 80;
      const segmenter = typeof Intl !== 'undefined' && Intl.Segmenter
        ? new Intl.Segmenter(undefined, { granularity: 'grapheme' })
        : null;

      function toGraphemes(str) {
        if (!str) return [];
        if (segmenter) {
          const out = [];
          for (const seg of segmenter.segment(str)) {
            out.push(seg.segment);
          }
          return out;
        }
        return Array.from(str);
      }

      function computeLiveDiff(oldText, newText) {
        const oldArr = toGraphemes(oldText);
        const newArr = toGraphemes(newText);
        let prefix = 0;
        const limit = Math.min(oldArr.length, newArr.length);
        while (prefix < limit && oldArr[prefix] === newArr[prefix]) {
          prefix++;
        }
        return {
          backspaces: oldArr.length - prefix,
          text: newArr.slice(prefix).join('')
        };
      }

      function sanitizePairingCode(raw) {
        return String(raw || '').toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 6);
      }

      window.__keyBridgeComputeDiff = computeLiveDiff;
      window.__keyBridgeSanitizeCode = sanitizePairingCode;

      // ============================================================
      // 2. 状态与 DOM 引用
      // ============================================================
      const els = {
        app: document.getElementById('app'),
        statusCapsule: document.getElementById('statusCapsule'),
        statusDot: document.getElementById('statusDot'),
        statusTitle: document.getElementById('statusTitle'),
        statusSub: document.getElementById('statusSub'),
        btnModeToggle: document.getElementById('btnModeToggle'),
        btnLocalPause: document.getElementById('btnLocalPause'),
        iconPause: document.getElementById('iconPause'),
        iconPlay: document.getElementById('iconPlay'),
        btnMore: document.getElementById('btnMore'),
        banner: document.getElementById('banner'),
        canvasWrap: document.getElementById('canvasWrap'),
        historyPreview: document.getElementById('historyPreview'),
        syncBadge: document.getElementById('syncBadge'),
        inputArea: document.getElementById('inputArea'),
        pauseOverlay: document.getElementById('pauseOverlay'),
        lockEmblem: document.getElementById('lockEmblem'),
        overlayTitle: document.getElementById('overlayTitle'),
        overlayDesc: document.getElementById('overlayDesc'),
        btnOverlayResume: document.getElementById('btnOverlayResume'),
        btnOverlayDraft: document.getElementById('btnOverlayDraft'),
        extraBar: document.getElementById('extraBar'),
        btnToggleExtra: document.getElementById('btnToggleExtra'),
        liveDock: document.getElementById('liveDock'),
        draftDock: document.getElementById('draftDock'),
        btnDraftClear: document.getElementById('btnDraftClear'),
        btnDraftSend: document.getElementById('btnDraftSend'),
        btnDraftSendEnter: document.getElementById('btnDraftSendEnter'),
        moreSheet: document.getElementById('moreSheet'),
        sheetSwitchMode: document.getElementById('sheetSwitchMode'),
        sheetModeLabel: document.getElementById('sheetModeLabel'),
        sheetClearScreen: document.getElementById('sheetClearScreen'),
        sheetOpenToken: document.getElementById('sheetOpenToken'),
        sheetTokenHint: document.getElementById('sheetTokenHint'),
        tokenModal: document.getElementById('tokenModal'),
        tokenInput: document.getElementById('tokenInput'),
        pinSlots: document.getElementById('pinSlots'),
        tokenError: document.getElementById('tokenError'),
        btnSaveToken: document.getElementById('btnSaveToken')
      };

      const STORAGE_TOKEN_KEY = 'iphone_key_bridge_token_v1';
      const STORAGE_MODE_KEY = 'iphone_key_bridge_mode_v1';

      let mode = safeGetStorage(STORAGE_MODE_KEY) === 'draft' ? 'draft' : 'live';
      let localPaused = false;
      let extraExpanded = false;
      let token = loadInitialToken();
      let ws = null;
      let wsConnected = false;
      let reconnectTimer = null;
      let reconnectAttempt = 0;
      let consecutiveHandshakeFailures = 0;
      let pingTimer = null;
      let seqCounter = 1;
      let lastRttMs = null;
      let echoHideTimer = null;
      let wasCanvasLocked = false;

      let serverState = {
        acceptingInput: true,
        injectionMode: 'direct',
        accessibilityGranted: true,
        hostName: 'Mac'
      };

      let isComposing = false;
      let committedText = '';
      let isProgrammaticUpdate = false;
      let recentSentHistory = '';
      const activeRepeatCleanups = new Set();

      function stopAllRepeats() {
        for (const fn of activeRepeatCleanups) {
          try { fn(); } catch (_) {}
        }
      }

      function loadInitialToken() {
        const params = new URLSearchParams(window.location.search);
        const urlToken = sanitizePairingCode(params.get('token') || '');
        if (urlToken) {
          safeSetStorage(STORAGE_TOKEN_KEY, urlToken);
          try {
            params.delete('token');
            const nextQuery = params.toString();
            const nextURL = window.location.pathname + (nextQuery ? `?${nextQuery}` : '') + (window.location.hash || '');
            window.history.replaceState({}, document.title, nextURL);
          } catch (_) {}
          return urlToken;
        }
        return sanitizePairingCode(safeGetStorage(STORAGE_TOKEN_KEY) || '');
      }

      // ============================================================
      // 3. iOS Safari 键盘弹出视口与底部抽屉动态贴合
      // ============================================================
      function syncViewportHeight() {
        const vv = window.visualViewport;
        const h = vv ? vv.height : window.innerHeight;
        const top = vv ? vv.offsetTop : 0;
        const kbOpen = vv ? (window.innerHeight - vv.height > 110) : false;

        document.body.classList.toggle('keyboard-open', kbOpen);
        els.app.style.height = h + 'px';
        els.app.style.top = top + 'px';

        // 同步底部抽屉高度，避免弹起软键盘时挡住 6 格配对码或确认按钮
        for (const backdrop of [els.moreSheet, els.tokenModal]) {
          if (backdrop && backdrop.style) {
            backdrop.style.height = h + 'px';
            backdrop.style.top = top + 'px';
          }
        }
      }

      if (window.visualViewport) {
        window.visualViewport.addEventListener('resize', syncViewportHeight);
        window.visualViewport.addEventListener('scroll', syncViewportHeight);
      }
      window.addEventListener('resize', syncViewportHeight);
      window.addEventListener('orientationchange', () => setTimeout(syncViewportHeight, 120));
      syncViewportHeight();

      // ============================================================
      // 4. WebSocket 连接管理与自动重连（区分离线与配对码失效）
      // ============================================================
      function canTransmitLive() {
        return wsConnected && !localPaused && serverState.acceptingInput && serverState.accessibilityGranted;
      }

      function sendWS(payload) {
        if (!ws || ws.readyState !== WebSocket.OPEN) return false;
        try {
          ws.send(JSON.stringify(payload));
          return true;
        } catch (_) {
          return false;
        }
      }

      function probeHealthForAuthMismatch() {
        if (typeof fetch !== 'function') return Promise.resolve(false);
        return fetch('/api/health', { cache: 'no-store' })
          .then((res) => res && res.ok)
          .catch(() => false);
      }

      function connectWebSocket() {
        clearTimeout(reconnectTimer);
        clearInterval(pingTimer);

        if (!token) {
          wsConnected = false;
          updateUIState();
          openTokenModal('');
          return;
        }

        if (ws) {
          const oldSocket = ws;
          ws = null;
          try { oldSocket.close(); } catch (_) {}
        }

        const proto = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
        const url = `${proto}//${window.location.host}/ws?token=${encodeURIComponent(token)}`;
        updateUIState();

        const socket = new WebSocket(url);
        let openedOnce = false;
        ws = socket;

        socket.onopen = () => {
          if (ws !== socket) return;
          openedOnce = true;
          wsConnected = true;
          reconnectAttempt = 0;
          consecutiveHandshakeFailures = 0;
          closeTokenModal();
          const uaDevice = /iPad/i.test(navigator.userAgent) ? 'iPad' : 'iPhone';
          const isPWA = window.navigator.standalone === true;
          const surface = isPWA ? T('主屏幕', 'Home Screen') : 'Safari';
          sendWS({ type: 'hello', deviceName: `${uaDevice} · ${surface}` });
          sendWS({ type: 'ping', ts: performance.now() });

          pingTimer = setInterval(() => {
            if (ws === socket && wsConnected) sendWS({ type: 'ping', ts: performance.now() });
          }, 8000);

          updateUIState();
        };

        socket.onmessage = (event) => {
          if (ws !== socket) return;
          let msg;
          try { msg = JSON.parse(event.data); } catch (_) { return; }

          if (msg.type === 'state') {
            serverState.acceptingInput = !!msg.acceptingInput;
            serverState.injectionMode = msg.injectionMode || 'direct';
            serverState.accessibilityGranted = msg.accessibilityGranted !== false;
            serverState.hostName = msg.hostName || 'Mac';
            updateUIState();
          } else if (msg.type === 'pong' && typeof msg.ts === 'number') {
            lastRttMs = Math.max(1, Math.round(performance.now() - msg.ts));
            updateUIState();
          } else if (msg.type === 'ack' && !msg.accepted) {
            if (msg.reason === 'paused') {
              serverState.acceptingInput = false;
              flashEcho(T('Mac 已暂停', 'Mac Muted'));
            } else if (msg.reason === 'no_accessibility') {
              serverState.accessibilityGranted = false;
              flashEcho(T('待授权限', 'No Access'));
            } else if (msg.reason === 'secure_input') {
              flashEcho(T('密码框已保护', 'Secure Input'));
            } else if (msg.reason === 'payload_too_large') {
              flashEcho(T('单次文本过长', 'Text Too Long'));
            }
            updateUIState();
          }
        };

        socket.onclose = (event) => {
          if (ws !== socket) return;
          wsConnected = false;
          clearInterval(pingTimer);
          stopAllRepeats();
          updateUIState();

          if (event.code === 4001) {
            openTokenModal(T('Mac 已更换配对码，请输入新码或重新扫码。', 'Pairing code rotated on Mac. Enter the new code or scan the QR code.'));
            return;
          }

          if (!openedOnce) {
            consecutiveHandshakeFailures++;
            if (consecutiveHandshakeFailures >= 2) {
              probeHealthForAuthMismatch().then((serverAlive) => {
                if (ws !== socket || wsConnected) return;
                if (serverAlive) {
                  openTokenModal(T('配对码不正确或尝试过于频繁，请核对 Mac 窗口中的 6 位配对码。', 'Invalid pairing code or rate-limited. Check the 6-character code on your Mac.'));
                } else {
                  scheduleReconnect();
                }
              });
              return;
            }
          }

          scheduleReconnect();
        };

        socket.onerror = () => {
          if (ws !== socket) return;
        };
      }

      function scheduleReconnect() {
        reconnectAttempt++;
        const delay = Math.min(1000 * Math.pow(1.4, Math.min(reconnectAttempt - 1, 5)), 5000);
        clearTimeout(reconnectTimer);
        reconnectTimer = setTimeout(connectWebSocket, delay);
      }

      document.addEventListener('visibilitychange', () => {
        if (document.visibilityState !== 'visible') {
          stopAllRepeats();
        } else if (!wsConnected && token) {
          reconnectAttempt = 0;
          consecutiveHandshakeFailures = 0;
          connectWebSocket();
        }
      });
      window.addEventListener('blur', stopAllRepeats);
      window.addEventListener('pagehide', stopAllRepeats);

      // ============================================================
      // 5. 实时输入缓冲区 & 中文 IME / 语音 Diff 同步核心
      // ============================================================
      function resetLiveBuffer(keepFocus) {
        isProgrammaticUpdate = true;
        committedText = '';
        els.inputArea.value = SENTINEL;
        if (keepFocus && document.activeElement === els.inputArea) {
          try { els.inputArea.setSelectionRange(1, 1); } catch (_) {}
        }
        isProgrammaticUpdate = false;
      }

      function appendHistory(text) {
        const clean = text.replace(/\s+/g, ' ').trim();
        if (!clean) return;
        recentSentHistory = (recentSentHistory + ' ' + clean).trim();
        if (recentSentHistory.length > 56) {
          recentSentHistory = '…' + recentSentHistory.slice(-54);
        }
        els.historyPreview.textContent = recentSentHistory;
      }

      function flashEcho(text) {
        els.syncBadge.textContent = text;
        els.syncBadge.classList.add('show');
        clearTimeout(echoHideTimer);
        echoHideTimer = setTimeout(() => {
          els.syncBadge.classList.remove('show');
        }, 1200);
      }

      function syncLiveBuffer() {
        if (mode !== 'live' || isProgrammaticUpdate || isComposing) return;
        if (!canTransmitLive()) return;

        const raw = els.inputArea.value;

        if (!raw.startsWith(SENTINEL)) {
          if (committedText === '' && raw === '') {
            sendWS({ type: 'key', key: 'backspace', repeatCount: 1, seq: seqCounter++ });
            flashEcho('⌫');
            resetLiveBuffer(true);
            return;
          }

          const cleaned = raw.replaceAll(SENTINEL, '');
          const selEnd = els.inputArea.selectionEnd || cleaned.length;
          isProgrammaticUpdate = true;
          els.inputArea.value = SENTINEL + cleaned;
          if (document.activeElement === els.inputArea) {
            const pos = Math.min(selEnd + 1, els.inputArea.value.length);
            try { els.inputArea.setSelectionRange(pos, pos); } catch (_) {}
          }
          isProgrammaticUpdate = false;
        }

        const currentText = els.inputArea.value.slice(1).replaceAll(SENTINEL, '');
        if (currentText === committedText) return;

        const diff = computeLiveDiff(committedText, currentText);
        if (diff.backspaces > 0 || diff.text.length > 0) {
          sendWS({
            type: 'delta',
            backspaces: diff.backspaces,
            text: diff.text,
            seq: seqCounter++
          });

          if (diff.backspaces > 0 && diff.text.length > 0) {
            flashEcho(`-${diff.backspaces} / +${toGraphemes(diff.text).length}`);
          } else if (diff.backspaces > 0) {
            flashEcho(`⌫ -${diff.backspaces}`);
          } else {
            flashEcho(`+${toGraphemes(diff.text).length}`);
          }
        }

        committedText = currentText;

        if (currentText.endsWith('\n')) {
          appendHistory(currentText);
          resetLiveBuffer(true);
          return;
        }

        const graphemes = toGraphemes(committedText);
        if (graphemes.length > MAX_LIVE_BUFFER_GRAPHEMES) {
          const dropCount = graphemes.length - TRIM_KEEP_GRAPHEMES;
          const dropped = graphemes.slice(0, dropCount).join('');
          const kept = graphemes.slice(dropCount).join('');
          appendHistory(dropped);

          isProgrammaticUpdate = true;
          committedText = kept;
          els.inputArea.value = SENTINEL + kept;
          if (document.activeElement === els.inputArea) {
            const end = els.inputArea.value.length;
            try { els.inputArea.setSelectionRange(end, end); } catch (_) {}
          }
          isProgrammaticUpdate = false;
        }
      }

      els.inputArea.addEventListener('compositionstart', () => {
        if (mode !== 'live') return;
        isComposing = true;
      });

      els.inputArea.addEventListener('compositionend', () => {
        if (mode !== 'live') return;
        isComposing = false;
        syncLiveBuffer();
        setTimeout(syncLiveBuffer, 16);
      });

      els.inputArea.addEventListener('input', (e) => {
        if (mode !== 'live' || isProgrammaticUpdate) return;
        if (isComposing && e.isComposing === false) isComposing = false;
        if (isComposing || e.isComposing) return;
        syncLiveBuffer();
      });

      function guardSentinelCursor() {
        if (mode !== 'live' || isComposing || document.activeElement !== els.inputArea) return;
        if (els.inputArea.value.startsWith(SENTINEL) &&
            els.inputArea.selectionStart === 0 &&
            els.inputArea.selectionEnd === 0) {
          try { els.inputArea.setSelectionRange(1, 1); } catch (_) {}
        }
      }

      els.inputArea.addEventListener('focus', () => {
        if (mode === 'live') {
          if (!els.inputArea.value.startsWith(SENTINEL)) {
            resetLiveBuffer(true);
          } else {
            const end = els.inputArea.value.length;
            setTimeout(() => {
              try { els.inputArea.setSelectionRange(end, end); } catch (_) {}
            }, 0);
          }
        }
      });

      els.inputArea.addEventListener('click', () => setTimeout(guardSentinelCursor, 0));
      els.inputArea.addEventListener('keyup', guardSentinelCursor);

      // ============================================================
      // 6. 模式切换、草稿发送与扩展条控制
      // ============================================================
      function setMode(nextMode) {
        mode = nextMode;
        safeSetStorage(STORAGE_MODE_KEY, mode);
        isComposing = false;

        if (mode === 'live') {
          els.btnModeToggle.textContent = T('实时', 'Live');
          els.btnModeToggle.classList.remove('is-draft');
          els.liveDock.classList.remove('hidden');
          els.draftDock.classList.add('hidden');
          els.inputArea.placeholder = T('开始输入…', 'Start typing or dictating…');
          els.inputArea.setAttribute('enterkeyhint', 'send');
          resetLiveBuffer(true);
        } else {
          els.btnModeToggle.textContent = T('草稿', 'Draft');
          els.btnModeToggle.classList.add('is-draft');
          els.liveDock.classList.add('hidden');
          els.draftDock.classList.remove('hidden');
          extraExpanded = false;
          els.extraBar.classList.remove('show');
          els.btnToggleExtra.classList.remove('is-open');
          els.inputArea.placeholder = T('先编辑或语音说完，再一键发送到 Mac…', 'Compose or dictate freely, then send to Mac…');
          els.inputArea.setAttribute('enterkeyhint', 'enter');
          isProgrammaticUpdate = true;
          els.inputArea.value = els.inputArea.value.replaceAll(SENTINEL, '');
          committedText = '';
          isProgrammaticUpdate = false;
        }
        updateUIState();
      }

      function clearPhoneCanvas() {
        if (mode === 'live') {
          appendHistory(committedText);
          resetLiveBuffer(true);
        } else {
          els.inputArea.value = '';
        }
        flashEcho(T('已清屏', 'Cleared'));
      }

      function sendDraft(withEnter) {
        if (!wsConnected) { flashEcho(T('未连接', 'Offline')); return; }
        if (!serverState.acceptingInput) { flashEcho(T('Mac 已暂停', 'Mac Muted')); return; }
        if (!serverState.accessibilityGranted) { flashEcho(T('待授权限', 'No Access')); return; }
        const text = els.inputArea.value.replaceAll(SENTINEL, '');
        if (!text && !withEnter) return;

        sendWS({ type: 'text', text: text, submit: !!withEnter, seq: seqCounter++ });
        appendHistory(text);
        flashEcho(withEnter ? T('已发送 ⏎', 'Sent ⏎') : T(`已发 ${toGraphemes(text).length} 字`, `Sent ${toGraphemes(text).length}`));
        els.inputArea.value = '';
        els.inputArea.focus();
      }

      els.btnModeToggle.addEventListener('click', () => {
        setMode(mode === 'live' ? 'draft' : 'live');
      });

      els.btnLocalPause.addEventListener('click', () => {
        localPaused = !localPaused;
        updateUIState();
      });

      els.btnOverlayResume.addEventListener('click', () => {
        if (localPaused) {
          localPaused = false;
          updateUIState();
          els.inputArea.focus();
        } else if (!wsConnected) {
          reconnectAttempt = 0;
          consecutiveHandshakeFailures = 0;
          connectWebSocket();
        }
      });

      els.btnOverlayDraft.addEventListener('click', () => setMode('draft'));
      els.btnDraftSend.addEventListener('click', () => sendDraft(false));
      els.btnDraftSendEnter.addEventListener('click', () => sendDraft(true));
      els.btnDraftClear.addEventListener('click', () => {
        els.inputArea.value = '';
        els.inputArea.focus();
      });

      els.btnToggleExtra.addEventListener('pointerdown', (e) => {
        e.preventDefault();
        extraExpanded = !extraExpanded;
        els.extraBar.classList.toggle('show', extraExpanded);
        els.btnToggleExtra.classList.toggle('is-open', extraExpanded);
      });

      // ============================================================
      // 7. 快捷按键（防键盘收起 + 长按连发 + 光标移位后缓冲同步重置）
      // ============================================================
      const BUFFER_RESET_KEYS = new Set([
        'enter', 'shift_enter', 'cmd_enter',
        'left', 'right', 'up', 'down',
        'cmd_z', 'tab', 'escape'
      ]);

      function triggerSpecialKey(key) {
        if (!wsConnected || !serverState.acceptingInput || localPaused || !serverState.accessibilityGranted) {
          flashEcho(T('已暂停', 'Paused'));
          return;
        }
        sendWS({ type: 'key', key: key, repeatCount: 1, seq: seqCounter++ });
        if (mode === 'live') {
          if (BUFFER_RESET_KEYS.has(key)) {
            isComposing = false;
            appendHistory(committedText);
            resetLiveBuffer(true);
          } else if (key === 'backspace') {
            const g = toGraphemes(committedText);
            if (g.length > 0) {
              g.pop();
              const next = g.join('');
              isProgrammaticUpdate = true;
              committedText = next;
              els.inputArea.value = SENTINEL + next;
              if (document.activeElement === els.inputArea) {
                const end = els.inputArea.value.length;
                try { els.inputArea.setSelectionRange(end, end); } catch (_) {}
              }
              isProgrammaticUpdate = false;
            }
          }
        }
        flashEcho(key === 'backspace' ? '⌫' : key === 'enter' ? '⏎' : key === 'shift_enter' ? '⇧⏎' : key);
      }

      document.querySelectorAll('[data-key]').forEach((btn) => {
        const key = btn.getAttribute('data-key');
        const repeatable = btn.getAttribute('data-repeat') === '1';
        let holdTimeout = null;
        let holdInterval = null;

        const stopRepeat = () => {
          clearTimeout(holdTimeout);
          clearInterval(holdInterval);
          holdTimeout = null;
          holdInterval = null;
          btn.classList.remove('active-press');
          activeRepeatCleanups.delete(stopRepeat);
        };

        const startPress = (e) => {
          e.preventDefault();
          stopRepeat();
          btn.classList.add('active-press');
          activeRepeatCleanups.add(stopRepeat);
          triggerSpecialKey(key);
          if (repeatable) {
            holdTimeout = setTimeout(() => {
              holdInterval = setInterval(() => triggerSpecialKey(key), 65);
            }, 360);
          }
        };

        btn.addEventListener('contextmenu', (e) => e.preventDefault());
        btn.addEventListener('pointerdown', startPress);
        btn.addEventListener('pointerup', stopRepeat);
        btn.addEventListener('pointercancel', stopRepeat);
        btn.addEventListener('pointerleave', stopRepeat);
      });

      // ============================================================
      // 8. 底部抽屉与 6 格高级配对码输入
      // ============================================================
      function syncModalBodyClass() {
        const anyOpen = els.moreSheet.classList.contains('show') || els.tokenModal.classList.contains('show');
        document.body.classList.toggle('modal-open', anyOpen);
      }

      function openMoreSheet() {
        els.sheetModeLabel.textContent = mode === 'live' ? T('当前：实时同步', 'Current: Live Sync') : T('当前：草稿发送', 'Current: Draft');
        els.sheetTokenHint.textContent = token ? T(`已配对 (${token.slice(0, 2)}••••)`, `Paired (${token.slice(0, 2)}••••)`) : T('未设置', 'Not set');
        els.moreSheet.classList.add('show');
        syncModalBodyClass();
        syncViewportHeight();
      }

      function closeMoreSheet() {
        els.moreSheet.classList.remove('show');
        syncModalBodyClass();
      }

      els.btnMore.addEventListener('click', openMoreSheet);
      els.statusCapsule.addEventListener('click', openMoreSheet);
      els.moreSheet.addEventListener('click', (e) => {
        if (e.target === els.moreSheet) closeMoreSheet();
      });

      els.sheetSwitchMode.addEventListener('click', () => {
        closeMoreSheet();
        setMode(mode === 'live' ? 'draft' : 'live');
      });

      els.sheetClearScreen.addEventListener('click', () => {
        closeMoreSheet();
        clearPhoneCanvas();
      });

      els.sheetOpenToken.addEventListener('click', () => {
        closeMoreSheet();
        openTokenModal('');
      });

      function renderPinSlots() {
        const val = sanitizePairingCode(els.tokenInput.value);
        if (els.tokenInput.value !== val) {
          els.tokenInput.value = val;
        }
        const slots = els.pinSlots ? els.pinSlots.children : [];
        for (let i = 0; i < slots.length; i++) {
          slots[i].textContent = val[i] || '';
          slots[i].classList.toggle('active', i === Math.min(val.length, 5));
        }
      }

      function openTokenModal(errorMessage) {
        els.tokenInput.value = token || '';
        els.tokenError.textContent = errorMessage || '';
        renderPinSlots();
        els.tokenModal.classList.add('show');
        syncModalBodyClass();
        syncViewportHeight();
        setTimeout(() => { try { els.tokenInput.focus(); } catch (_) {} }, 120);
      }

      function closeTokenModal() {
        els.tokenModal.classList.remove('show');
        els.tokenError.textContent = '';
        syncModalBodyClass();
      }

      function submitToken() {
        const nextToken = sanitizePairingCode(els.tokenInput.value);
        if (nextToken.length < 4) {
          els.tokenError.textContent = T('请输入 Mac 上显示的 6 位配对码。', 'Enter the 6-character pairing code shown on your Mac.');
          return;
        }
        token = nextToken;
        safeSetStorage(STORAGE_TOKEN_KEY, token);
        closeTokenModal();
        reconnectAttempt = 0;
        consecutiveHandshakeFailures = 0;
        connectWebSocket();
      }

      els.tokenInput.addEventListener('input', renderPinSlots);
      els.tokenInput.addEventListener('keydown', (e) => {
        if (e.key === 'Enter') {
          e.preventDefault();
          submitToken();
        }
      });
      els.tokenModal.addEventListener('click', (e) => {
        if (e.target === els.tokenModal && token) closeTokenModal();
      });
      els.btnSaveToken.addEventListener('click', submitToken);

      function applyStaticLocale() {
        if (isZh) return;
        const setTxt = (id, text) => { const n = document.getElementById(id); if (n) n.textContent = text; };
        const setAria = (id, label) => { const n = document.getElementById(id); if (n && n.setAttribute) n.setAttribute('aria-label', label); };

        setTxt('historyPreview', 'Tap below to type or dictate directly to your Mac');
        setTxt('keyUndo', 'Undo');
        setTxt('keyCmdEnter', '⌘⏎');
        setTxt('keyShiftEnter', 'Line');
        setTxt('keyEnterLabel', 'Return');
        setTxt('btnDraftClear', 'Clear');
        setTxt('btnDraftSend', 'Send');
        setTxt('btnDraftSendEnterLabel', 'Send ⏎');
        setTxt('sheetTitle', 'Preferences');
        setTxt('sheetSwitchModeTitle', 'Switch Input Mode');
        setTxt('sheetClearScreenTitle', 'Clear Phone Canvas');
        setTxt('sheetClearScreenSub', 'Does not delete text on Mac');
        setTxt('sheetOpenTokenTitle', 'Change 6-Character Code');
        setTxt('tokenTitle', 'Pair with Mac');
        setTxt('tokenDesc', 'Enter the 6-character code shown in KeyBridge on your Mac, or scan the QR code.');
        setTxt('btnSaveToken', 'Connect Mac');
        setTxt('btnOverlayDraft', 'Draft Mode');

        setAria('statusCapsule', 'Connection status');
        setAria('btnLocalPause', 'Pause or resume live typing');
        setAria('btnMore', 'More settings');
        setAria('btnToggleExtra', 'More keys');
        setAria('keyBackspace', 'Backspace');
        setAria('keyLeft', 'Left arrow');
        setAria('keyRight', 'Right arrow');
        setAria('keyUp', 'Up arrow');
        setAria('keyDown', 'Down arrow');
      }

      // ============================================================
      // 9. 全局状态渲染（含防锁屏期误敲倒灌保护）
      // ============================================================
      function updateUIState() {
        els.btnLocalPause.classList.toggle('is-paused', localPaused);
        els.iconPause.classList.toggle('hidden', localPaused);
        els.iconPlay.classList.toggle('hidden', !localPaused);

        const rttText = lastRttMs ? `${lastRttMs}ms` : '';

        if (!wsConnected) {
          els.statusDot.className = 'pulse-dot off';
          els.statusTitle.textContent = token ? T('未连接', 'Offline') : T('等待配对', 'Unpaired');
          els.statusSub.textContent = '';
        } else if (!serverState.accessibilityGranted) {
          els.statusDot.className = 'pulse-dot paused';
          els.statusTitle.textContent = serverState.hostName;
          els.statusSub.textContent = T('待授权', 'No Access');
        } else if (!serverState.acceptingInput) {
          els.statusDot.className = 'pulse-dot paused';
          els.statusTitle.textContent = serverState.hostName;
          els.statusSub.textContent = T('已静音', 'Muted');
        } else if (localPaused) {
          els.statusDot.className = 'pulse-dot paused';
          els.statusTitle.textContent = serverState.hostName;
          els.statusSub.textContent = T('已锁', 'Locked');
        } else {
          els.statusDot.className = 'pulse-dot ok';
          els.statusTitle.textContent = serverState.hostName;
          els.statusSub.textContent = rttText;
        }

        if (wsConnected && !serverState.accessibilityGranted) {
          els.banner.className = 'notice show';
          els.banner.textContent = T('Mac 尚未开启「辅助功能」权限，请在 Mac 窗口中点击授权。', 'Enable Accessibility permission for KeyBridge on your Mac to inject keystrokes.');
        } else if (wsConnected && !serverState.acceptingInput && mode === 'draft') {
          els.banner.className = 'notice show';
          els.banner.textContent = T('Mac 当前已静音，写完草稿后打开 Mac 开关即可发送。', 'Mac input is muted. Draft freely, then resume Mac to send.');
        } else {
          els.banner.className = 'notice';
          els.banner.textContent = '';
        }

        // 未设置配对码时只显示配对抽屉，避免背后重复叠加锁屏浮层
        const shouldLock = Boolean(token) && mode === 'live' && (!wsConnected || !serverState.acceptingInput || localPaused);
        els.canvasWrap.classList.toggle('locked', shouldLock);
        els.pauseOverlay.classList.toggle('show', shouldLock);
        els.lockEmblem.classList.toggle('is-off', !wsConnected);

        // 锁屏时置为只读并失焦，解锁时重置实时缓冲杜绝暂停期内容倒灌发给 Mac
        if (shouldLock && !wasCanvasLocked) {
          stopAllRepeats();
          isComposing = false;
          els.inputArea.readOnly = true;
          if (document.activeElement === els.inputArea) {
            try { els.inputArea.blur(); } catch (_) {}
          }
        } else if (!shouldLock && wasCanvasLocked) {
          els.inputArea.readOnly = false;
          if (mode === 'live') {
            isComposing = false;
            resetLiveBuffer(false);
          }
        } else if (!shouldLock) {
          els.inputArea.readOnly = false;
        }
        wasCanvasLocked = shouldLock;

        if (shouldLock) {
          if (!wsConnected) {
            els.overlayTitle.textContent = T('等待 Mac 开启', 'Waiting for Mac');
            els.overlayDesc.textContent = T('打开 Mac 端「局域网服务」开关后将自动连回', 'Turn on Local Server in KeyBridge on your Mac to reconnect automatically.');
            els.btnOverlayResume.textContent = T('立即重连', 'Reconnect');
            els.btnOverlayResume.style.display = 'inline-block';
          } else if (!serverState.acceptingInput) {
            els.overlayTitle.textContent = T('Mac 已暂停接收', 'Mac Input Muted');
            els.overlayDesc.textContent = T('按 ⌥⌘K 或打开 Mac 开关即可自动解锁', 'Press ⌥⌘K or toggle Live Input on your Mac to unlock automatically.');
            els.btnOverlayResume.style.display = 'none';
          } else {
            els.overlayTitle.textContent = T('已锁定输入', 'Canvas Locked');
            els.overlayDesc.textContent = T('误触不会向 Mac 发送任何按键', 'Accidental taps will not send keystrokes to your Mac.');
            els.btnOverlayResume.textContent = T('恢复输入', 'Resume');
            els.btnOverlayResume.style.display = 'inline-block';
          }
        }
      }

      applyStaticLocale();
      setMode(mode);
      connectWebSocket();
    })();
  </script>
</body>
</html>
"""#
    }
}
