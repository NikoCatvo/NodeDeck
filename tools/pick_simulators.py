#!/usr/bin/env python3
"""从 `xcrun simctl list devices available -j` 中挑选用于截图的模拟器。

输出（每行一条，key|udid|name）：
  primary|...  主力 iPhone（非 Plus/Pro Max/SE/mini）
  large|...    大屏 iPhone（Pro Max / Plus，若存在）
  ipad|...     iPad（若存在）
优先选择最新 iOS 运行时。
"""
import json
import re
import subprocess
import sys


def fail(msg: str) -> None:
    print(msg, file=sys.stderr)
    sys.exit(1)


def main() -> None:
    proc = subprocess.run(
        ["xcrun", "simctl", "list", "devices", "available", "-j"],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        fail(proc.stderr.strip() or "simctl list failed")

    data = json.loads(proc.stdout).get("devices", {})
    entries = []
    for runtime, devices in data.items():
        if "iOS" not in runtime:
            continue
        m = re.search(r"iOS-(\d+)-(\d+)", runtime)
        ver = (int(m.group(1)), int(m.group(2))) if m else (0, 0)
        for dev in devices:
            if not dev.get("isAvailable", True):
                continue
            entries.append((ver, dev.get("name", ""), dev.get("udid", "")))

    if not entries:
        fail("no available iOS simulator found")

    newest = max(e[0] for e in entries)
    pool = [e for e in entries if e[0] == newest]

    def pick(pred, prefer):
        cands = [e for e in pool if pred(e[1])]
        for pattern in prefer:
            for e in cands:
                if re.search(pattern, e[1]):
                    return e
        return cands[0] if cands else None

    primary = pick(
        lambda n: "iPhone" in n and not re.search(r"Plus|Pro Max|SE|mini|e$", n),
        [r"iPhone 17 Pro$", r"iPhone 17$", r"iPhone 16 Pro$", r"iPhone 16$", r"iPhone"],
    )
    large = pick(
        lambda n: "iPhone" in n and re.search(r"Pro Max|Plus", n),
        [r"iPhone 17 Pro Max", r"iPhone 16 Pro Max", r"iPhone Air", r"Pro Max", r"Plus"],
    )
    ipad = pick(
        lambda n: "iPad" in n and "mini" not in n,
        [r"iPad Pro.*11", r"iPad Air.*11", r"iPad Air", r"iPad Pro", r"iPad"],
    )

    for key, e in [("primary", primary), ("large", large), ("ipad", ipad)]:
        if e:
            print(f"{key}|{e[2]}|{e[1]}")


if __name__ == "__main__":
    main()
