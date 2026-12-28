#!/usr/bin/env python3
"""Minimal guest artifact receipts (Phase 3 cleanup kept only the kernel build hooks)."""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def head():
    try:
        return subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True).strip()
    except Exception:
        return "unknown"


def main():
    if len(sys.argv) < 2:
        return 0
    cmd = sys.argv[1]
    if cmd == "begin":
        print(json.dumps({"git": head(), "name": sys.argv[2] if len(sys.argv) > 2 else ""}))
    elif cmd == "finish":
        name = sys.argv[2] if len(sys.argv) > 2 else "artifact"
        out = ROOT / "work/out"
        out.mkdir(parents=True, exist_ok=True)
        try:
            (out / f"{name}.inputs.json").write_text(sys.argv[3] + "\n")
        except Exception:
            pass
    # check / check-release / check-bundle: nothing to verify in this minimal fork
    return 0


if __name__ == "__main__":
    sys.exit(main())
