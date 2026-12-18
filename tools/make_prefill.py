#!/usr/bin/env python3
"""把节点接入信息写入 ios/NodeDeck/Prefill.swift（构建时注入，不入库）。

环境变量：
  ND_TOKYO_URL, ND_TOKYO_TOKEN, ND_HZ_URL, ND_HZ_TOKEN

若四个变量都为空：保持 Prefill.swift 原样（空字符串 → App 进入演示模式）。
"""
from pathlib import Path
import json
import os
import sys
import urllib.parse

ROOT = Path(__file__).resolve().parent.parent
TARGET = ROOT / "ios" / "NodeDeck" / "Prefill.swift"


def clean(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        return ""
    if any(ch in value for ch in ['"', "\\", "\n", "\r", "\t", "\x00"]):
        sys.exit(f"[make_prefill] {name}: 含有非法字符（引号/反斜杠/换行），拒绝写入")
    if len(value) > 512:
        sys.exit(f"[make_prefill] {name}: 长度超过 512，拒绝写入")
    return value


def masked(url: str) -> str:
    parsed = urllib.parse.urlparse(url)
    return f"{parsed.scheme}://{parsed.netloc}/…/{os.path.basename(parsed.path.rstrip('/'))[:7]}…"


def main() -> None:
    tokyo_url = clean("ND_TOKYO_URL")
    tokyo_token = clean("ND_TOKYO_TOKEN")
    hz_url = clean("ND_HZ_URL")
    hz_token = clean("ND_HZ_TOKEN")

    if not any([tokyo_url, tokyo_token, hz_url, hz_token]):
        print("[make_prefill] 未提供 ND_* 变量，保留空 Prefill.swift（App 将以演示模式启动）")
        return

    for label, url, token in [("东京机", tokyo_url, tokyo_token), ("杭州机", hz_url, hz_token)]:
        if bool(url) != bool(token):
            sys.exit(f"[make_prefill] {label} 的 URL 与 TOKEN 必须同时提供")
        if url and not (url.startswith("https://") or url.startswith("http://")):
            sys.exit(f"[make_prefill] {label} 的 URL 必须以 https:// 或 http:// 开头")
        if token and len(token) < 16:
            sys.exit(f"[make_prefill] {label} 的 TOKEN 长度异常（过短）")
        if url:
            print(f"[make_prefill] {label}: {masked(url)} (token 长度 {len(token)})")

    content = (
        "// 由 tools/make_prefill.py 在构建时注入（来自 CI Secrets，不入库）。\n"
        "// 仓库中保留空字符串版本：App 未配置节点时自动进入演示模式。\n"
        "enum Prefill {\n"
        f"    static let tokyoURL = {json.dumps(tokyo_url)}\n"
        f"    static let tokyoToken = {json.dumps(tokyo_token)}\n"
        f"    static let hzURL = {json.dumps(hz_url)}\n"
        f"    static let hzToken = {json.dumps(hz_token)}\n"
        "}\n"
    )
    TARGET.write_text(content, encoding="utf-8")
    print(f"[make_prefill] wrote {TARGET.name} ({len(content)} bytes)")


if __name__ == "__main__":
    main()
