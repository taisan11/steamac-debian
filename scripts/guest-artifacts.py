#!/usr/bin/env python3
"""Input receipts for build steps (skip rebuilding host components when their inputs did not change).

Host build scripts call `begin NAME` before building and `finish NAME "$inputs"` after success;
`fresh NAME OUTPUT...` returns 0 when the saved receipt matches the current source inputs and every
listed output exists. Unknown artifact names keep the old git-HEAD receipt shape (guest builds).
"""
import hashlib
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RECEIPTS = ROOT / "work/out/receipts"

# Inputs of each host artifact. Paths are relative to the repository root and may be globs.
SPECS = {
    "kosmickrisp": [
        "host/kosmickrisp/build.sh", "host/kosmickrisp/PATCHES.txt",
        "host/kosmickrisp/patches/*.patch", "host/kosmickrisp/test/**",
    ],
    "libepoxy": ["host/libepoxy/build.sh"],
    "virglrenderer": [
        "host/virglrenderer/build.sh", "host/virglrenderer/merge-resolve.py",
        "host/virglrenderer/patches/*.patch", "host/virglrenderer/patches/venus-protocol-dgc.diff",
        "host/virglrenderer/test/**",
    ],
    "libkrun": [
        "host/libkrun/build.sh", "host/libkrun/patches/*.patch", "host/libkrun/test/**",
    ],
    "shader-store": [
        "host/shader-store/build.sh", "host/shader-store/Cargo.toml", "host/shader-store/Cargo.lock",
        "host/shader-store/src/**", "host/shader-store/include/**", "host/shader-store/tests/**",
    ],
    "dxmt-source": [
        "host/dxmt/build.sh", "host/dxmt/pin.env", "host/dxmt/patches/*.patch",
    ],
    "dxmt-native": [
        "host/dxmt/build.sh", "host/dxmt/pin.env", "host/dxmt/patches/*.patch",
    ],
    "wmtr-host": [
        "host/dxmt/build.sh", "host/dxmt/pin.env", "host/dxmt/patches/*.patch", "wmtr/**",
        "host/launcher/Sources/CFrameGeneration/include/**", "host/vrhost/include/**",
        "guest/vr/include/**",
    ],
    "dxmt-pe": [
        "host/dxmt/build.sh", "host/dxmt/pin.env", "host/dxmt/patches/*.patch",
    ],
    "dxmt-pe-arm64ec": [
        "host/dxmt/build.sh", "host/dxmt/pin.env", "host/dxmt/patches/*.patch",
    ],
    "dxmt-client": [
        "host/dxmt/build.sh", "host/dxmt/pin.env", "host/dxmt/patches/*.patch", "wmtr/**",
    ],
    "dxmt-client-arm64": [
        "host/dxmt/build.sh", "host/dxmt/pin.env", "host/dxmt/patches/*.patch", "wmtr/**",
    ],
    "dxmt": [
        "host/dxmt/build.sh", "host/dxmt/pin.env", "host/dxmt/patches/*.patch", "wmtr/**",
    ],
    "dxmt-arm64ec": [
        "host/dxmt/build.sh", "host/dxmt/pin.env", "host/dxmt/patches/*.patch", "wmtr/**",
    ],
}


def head():
    try:
        return subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True).strip()
    except Exception:
        return "unknown"


def fingerprint(name):
    patterns = SPECS.get(name)
    if patterns is None:
        return None
    h = hashlib.sha256(b"steamac-fresh-v1\0")
    seen = set()
    for pattern in patterns:
        for path in sorted(ROOT.glob(pattern)):
            if not path.is_file() or path in seen:
                continue
            seen.add(path)
            h.update(str(path.relative_to(ROOT)).encode() + b"\0")
            h.update(hashlib.sha256(path.read_bytes()).digest())
    return h.hexdigest()


def receipt_path(name):
    return RECEIPTS / f"{name}.inputs.json"


def main():
    if len(sys.argv) < 2:
        return 0
    cmd = sys.argv[1]
    name = sys.argv[2] if len(sys.argv) > 2 else ""
    if cmd == "begin":
        fp = fingerprint(name)
        if fp is None:
            print(json.dumps({"git": head(), "name": name}))
        else:
            print(json.dumps({"name": name, "fingerprint": fp}))
    elif cmd == "finish":
        try:
            RECEIPTS.mkdir(parents=True, exist_ok=True)
            receipt_path(name).write_text((sys.argv[3] if len(sys.argv) > 3 else "{}") + "\n")
        except OSError:
            pass
    elif cmd == "fresh":
        fp = fingerprint(name)
        if fp is None or len(sys.argv) < 4:
            return 1
        try:
            saved = json.loads(receipt_path(name).read_text())
        except (OSError, ValueError):
            return 1
        if saved.get("fingerprint") != fp:
            return 1
        for output in sys.argv[3:]:
            p = Path(output)
            if not p.is_absolute():
                p = ROOT / p
            if not p.exists() or (p.is_file() and p.stat().st_size == 0):
                return 1
        return 0
    # check / invalidate / check-release / check-bundle: nothing to verify in this minimal fork
    return 0


if __name__ == "__main__":
    sys.exit(main())
