#!/usr/bin/env python3
"""使用 macOS 内置 WebKit JavaScriptCore 验证 iPhone 网页端脚本逻辑、双语与无痕存储降级。"""

import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HTML_SWIFT = os.path.join(ROOT, "Sources", "KeyBridgeCore", "WebClientHTML.swift")
JSC = "/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc"


def extract_script() -> str:
    with open(HTML_SWIFT, "r", encoding="utf-8") as f:
        src = f.read()
    m = re.search(r"<script>(.*?)</script>", src, re.S)
    if not m:
        raise RuntimeError("Could not find <script> block in WebClientHTML.swift")
    return m.group(1)


def run_scenario(name: str, js_code: str, env_setup: str, assertions: str) -> None:
    harness = f"""
const noop = () => {{}};
const els = new Map();
const makeEl = (id) => ({{
  id,
  style: {{}},
  attrs: {{}},
  children: Array.from({{ length: 6 }}, () => ({{ textContent: "", classList: {{ toggle: noop }} }})),
  classList: {{
    _s: new Set(),
    add(c) {{ this._s.add(c); }},
    remove(c) {{ this._s.delete(c); }},
    toggle(c, force) {{ if (force === undefined) {{ this._s.has(c) ? this._s.delete(c) : this._s.add(c); }} else if (force) {{ this._s.add(c); }} else {{ this._s.delete(c); }} }},
    contains(c) {{ return this._s.has(c); }}
  }},
  addEventListener: noop,
  setAttribute(k, v) {{ this.attrs[k] = String(v); }},
  getAttribute(k) {{ return k in this.attrs ? this.attrs[k] : null; }},
  focus: noop,
  blur: noop,
  setSelectionRange: noop,
  readOnly: false,
  value: "",
  textContent: "",
  selectionStart: 0,
  selectionEnd: 0
}});
let replacedURL = null;
{env_setup}
globalThis.navigator = globalThis.window.navigator;
globalThis.document = {{
  title: "KeyBridge",
  documentElement: {{ lang: "zh-CN" }},
  activeElement: null,
  visibilityState: "visible",
  body: {{ classList: {{ toggle: noop }} }},
  getElementById: (id) => {{ if (!els.has(id)) els.set(id, makeEl(id)); return els.get(id); }},
  querySelectorAll: () => [],
  addEventListener: noop
}};
globalThis.URLSearchParams = class {{
  constructor(s) {{
    this._map = new Map();
    const cleaned = String(s || "").replace(/^\\?/, "");
    if (cleaned) {{
      for (const pair of cleaned.split("&")) {{
        const idx = pair.indexOf("=");
        const k = decodeURIComponent(idx >= 0 ? pair.slice(0, idx) : pair);
        const v = decodeURIComponent(idx >= 0 ? pair.slice(idx + 1) : "");
        this._map.set(k, v);
      }}
    }}
  }}
  get(k) {{ return this._map.has(k) ? this._map.get(k) : null; }}
  delete(k) {{ this._map.delete(k); }}
  toString() {{
    const parts = [];
    for (const [k, v] of this._map.entries()) {{
      parts.push(encodeURIComponent(k) + "=" + encodeURIComponent(v));
    }}
    return parts.join("&");
  }}
}};
globalThis.performance = {{ now: () => 100 }};
globalThis.setTimeout = () => 1;
globalThis.clearTimeout = noop;
globalThis.setInterval = () => 1;
globalThis.clearInterval = noop;
globalThis.fetch = () => Promise.resolve({{ ok: false }});
globalThis.WebSocket = class {{
  static OPEN = 1;
  constructor(url) {{ this.url = url; this.readyState = 0; }}
  close() {{}}
  send() {{}}
}};
{js_code}
{assertions}
print("PASS: {name}");
"""
    with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as tf:
        tf.write(harness)
        temp_path = tf.name
    try:
        res = subprocess.run([JSC, temp_path], capture_output=True, text=True)
        if res.returncode != 0:
            sys.stderr.write(f"FAILED [{name}]:\n{res.stdout}\n{res.stderr}\n")
            sys.exit(1)
        print(res.stdout.strip())
    finally:
        os.unlink(temp_path)


def main() -> None:
    if not os.path.exists(JSC):
        sys.stderr.write(f"WebKit jsc not found at {JSC}\n")
        sys.exit(1)

    js_code = extract_script()

    # 1. 英文环境 + ?lang=en 保留 + 无中文遗漏 + Diff / 清洗验证
    run_scenario(
        "en_locale_and_diff",
        js_code,
        r"""
globalThis.window = {
  location: { search: "?lang=en&token=k7m-9p2", pathname: "/", hash: "", protocol: "http:", host: "127.0.0.1:18429" },
  history: { replaceState: (_s, _t, u) => { replacedURL = u; } },
  innerHeight: 844,
  addEventListener: noop,
  navigator: { userAgent: "iPhone", language: "en-US", standalone: false },
  localStorage: { _m: {}, getItem(k) { return k in this._m ? this._m[k] : null; }, setItem(k, v) { this._m[k] = String(v); } }
};
""",
        r"""
function eq(a, b, msg) {
  if (JSON.stringify(a) !== JSON.stringify(b)) {
    throw new Error((msg || "Mismatch") + ": got " + JSON.stringify(a) + " expected " + JSON.stringify(b));
  }
}
eq(document.documentElement.lang, "en", "html lang");
eq(replacedURL, "/?lang=en", "replaceState must strip token but preserve ?lang=en");
eq(els.get("keyEnterLabel").textContent, "Return", "English Return label");
eq(els.get("sheetOpenTokenTitle").textContent, "Change 6-Character Code", "English 6-Character Code label");
eq(els.get("statusCapsule").getAttribute("aria-label"), "Connection status", "English aria-label");
eq(els.get("keyBackspace").getAttribute("aria-label"), "Backspace", "English backspace aria-label");

const diff = window.__keyBridgeComputeDiff;
eq(diff("今天", "今天天气"), { backspaces: 0, text: "天气" }, "append CJK");
eq(diff("在干嘛", "在干吗？"), { backspaces: 1, text: "吗？" }, "replace CJK tail");
eq(diff("hi👨‍👩‍👧‍👦", "hi"), { backspaces: 1, text: "" }, "delete compound emoji");
eq(diff("hello world", "hello Mac"), { backspaces: 5, text: "Mac" }, "replace English word");

const sanitize = window.__keyBridgeSanitizeCode;
eq(sanitize(" k7m - 9p2 "), "K7M9P2", "sanitize pasted code with spaces/dashes");
eq(sanitize("ab12-3456"), "AB1234", "truncate to 6 chars");
""",
    )

    # 2. 中文环境验证
    run_scenario(
        "zh_locale",
        js_code,
        r"""
globalThis.window = {
  location: { search: "?token=ABC234", pathname: "/", hash: "", protocol: "http:", host: "127.0.0.1:18429" },
  history: { replaceState: (_s, _t, u) => { replacedURL = u; } },
  innerHeight: 844,
  addEventListener: noop,
  navigator: { userAgent: "iPhone", language: "zh-CN", standalone: false },
  localStorage: { _m: {}, getItem(k) { return k in this._m ? this._m[k] : null; }, setItem(k, v) { this._m[k] = String(v); } }
};
""",
        r"""
if (document.documentElement.lang !== "zh-CN") throw new Error("Expected zh-CN");
if (replacedURL !== "/") throw new Error("Expected clean root path, got " + replacedURL);
if (els.get("btnModeToggle").textContent !== "实时") throw new Error("Expected 实时");
""",
    )

    # 3. 禁用 Cookie / 受限无痕模式（localStorage 抛 SecurityError）降级验证
    run_scenario(
        "restricted_storage_fallback",
        js_code,
        r"""
globalThis.window = {
  location: { search: "?lang=en&token=ZX89QP", pathname: "/", hash: "", protocol: "http:", host: "127.0.0.1:18429" },
  history: { replaceState: () => { throw new Error("SecurityError"); } },
  innerHeight: 844,
  addEventListener: noop,
  navigator: { userAgent: "iPhone", language: "en-US", standalone: true },
  get localStorage() { throw new Error("SecurityError: storage disabled"); }
};
""",
        r"""
if (document.documentElement.lang !== "en") throw new Error("Failed init under blocked localStorage");
if (els.get("btnModeToggle").textContent !== "Live") throw new Error("Expected Live mode under fallback");
""",
    )

    print("All WebClientHTML JavaScriptCore tests passed!")


if __name__ == "__main__":
    main()
