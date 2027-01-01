#!/usr/bin/env python3
"""Host-side tests for the guest keyboard-layout helper (steam-keyboard)."""
import contextlib
import importlib.machinery
import importlib.util
import io
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

path = Path(__file__).resolve().parents[2] / "guest/layer/usr/lib/steamac/steam-keyboard"
loader = importlib.machinery.SourceFileLoader("steam_keyboard", str(path))
spec = importlib.util.spec_from_loader(loader.name, loader)
keyboard = importlib.util.module_from_spec(spec)
loader.exec_module(keyboard)


class SteamKeyboardTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.home = self.root / "home"
        self.home.mkdir()
        self.cmdline = self.root / "cmdline"
        self.cmdline.write_text("rootwait\n")
        self.symbols = self.root / "symbols"
        self.symbols.mkdir()
        for layout in ("us", "jp", "ru", "de", "fr", "es", "ca"):
            (self.symbols / layout).write_text('default xkb_symbols "basic" { };\n')
        with (self.symbols / "jp").open("a") as out:
            out.write('xkb_symbols "kana" { };\nxkb_symbols "OADG109A" { };\n')
        with (self.symbols / "us").open("a") as out:
            out.write('xkb_symbols "dvorak-l" { };\n// xkb_symbols "ghost" { };\n'
                      '/* xkb_symbols "phantom" { }; */\n')
        with (self.symbols / "ca").open("a") as out:
            out.write('xkb_symbols "fr-legacy" { };\n')
        self.calls = []
        self.fail_displays = set()
        self.now = 0.0

        def run(cmd, **kwargs):
            self.calls.append((list(cmd), dict(kwargs)))
            display = int(cmd[cmd.index("-display") + 1].lstrip(":"))
            ok = display not in self.fail_displays
            return subprocess.CompletedProcess(cmd, 0 if ok else 1, "", "")

        self.start_patch(patch.dict(os.environ, {"HOME": str(self.home)}))
        self.start_patch(patch.object(keyboard, "XKB_SYMBOLS", self.symbols))
        self.start_patch(patch.object(keyboard, "CMDLINE", self.cmdline))
        self.start_patch(patch.object(keyboard.subprocess, "run", run))
        self.start_patch(patch.object(keyboard.time, "monotonic", lambda: self.now))
        self.start_patch(patch.object(keyboard.time, "sleep", lambda s: setattr(self, "now", self.now + s)))

    def start_patch(self, patcher):
        patcher.start()
        self.addCleanup(patcher.stop)

    def invoke(self, *args):
        with contextlib.redirect_stderr(io.StringIO()), contextlib.redirect_stdout(io.StringIO()) as out:
            rc = keyboard.main(["steam-keyboard", *args])
        return rc, out.getvalue()

    def setxkb_calls(self):
        return [cmd for cmd, _ in self.calls if cmd[0] == "setxkbmap"]

    def saved(self):
        return (self.home / ".config/steamac/keyboard-layout").read_text().strip()

    def test_active_layout_is_saved_and_applied_to_both_xwaylands(self):
        rc, out = self.invoke("1", "us", "jp")
        self.assertEqual(rc, 0)
        self.assertEqual(self.saved(), "jp")
        self.assertIn("layout jp", out)
        calls = self.setxkb_calls()
        self.assertEqual(len(calls), 2)
        self.assertEqual(calls[0], ["setxkbmap", "-display", ":0", "-layout", "jp"])
        self.assertEqual(calls[1], ["setxkbmap", "-display", ":1", "-layout", "jp"])
        self.assertEqual((self.home / ".config/steamac/keyboard-layout").stat().st_mode & 0o777, 0o600)

    def test_variants_and_comment_declarations(self):
        rc, _ = self.invoke("2", "us(ghost)", "us(phantom)", "us(dvorak-l)", "jp(kana)", "ca(fr-legacy)")
        self.assertEqual(rc, 0)
        self.assertEqual(self.saved(), "us(dvorak-l)")
        call = self.setxkb_calls()[0]
        self.assertEqual(call[call.index("-layout") + 1], "us")
        self.assertEqual(call[call.index("-variant") + 1], "dvorak-l")

    def test_oadg109a_variant_is_accepted(self):
        rc, _ = self.invoke("0", "jp(OADG109A)")
        self.assertEqual(rc, 0)
        self.assertEqual(self.saved(), "jp(OADG109A)")
        call = self.setxkb_calls()[0]
        self.assertEqual(call[call.index("-variant") + 1], "OADG109A")

    def test_unavailable_active_layout_is_ignored(self):
        for spec in ("zz", "us(ghost)", "jp(unknown)"):
            with self.subTest(spec=spec):
                self.calls.clear()
                rc, _ = self.invoke("0", spec, "us")
                self.assertEqual(rc, 0)
                self.assertFalse(self.setxkb_calls())
                self.assertFalse((self.home / ".config/steamac/keyboard-layout").exists())

    def test_invalid_syntax_and_index_are_rejected(self):
        for index, layouts in (("0", ["../us"]), ("0", ["us(bad/variant)"]), ("0", ["us\n"]),
                               ("-1", ["us"]), ("1", ["us"]), ("x", ["us"])):
            with self.subTest(index=index, layouts=layouts):
                self.calls.clear()
                rc, _ = self.invoke(index, *layouts)
                self.assertEqual(rc, 2)
                self.assertFalse(self.calls)

    def test_retries_until_xwayland_is_up(self):
        self.fail_displays = {0, 1}
        attempts = 0
        original_run = keyboard.subprocess.run

        def run(cmd, **kwargs):
            nonlocal attempts
            attempts += 1
            if attempts == 3:
                self.fail_displays = set()
            return original_run(cmd, **kwargs)

        with patch.object(keyboard.subprocess, "run", run):
            rc, _ = self.invoke("0", "jp")
        self.assertEqual(rc, 0)
        self.assertEqual(self.saved(), "jp")
        self.assertGreaterEqual(self.now, 0.1)
        self.assertLess(self.now, 1.0)

    def test_apply_failure_is_reported(self):
        self.fail_displays = {0, 1}
        rc, _ = self.invoke("0", "jp")
        self.assertEqual(rc, 1)
        self.assertGreaterEqual(self.now, keyboard.LIVE_WAIT - 0.2)
        self.assertLess(self.now, keyboard.LIVE_WAIT + 0.2)

    def test_boot_spec_prefers_cmdline_then_saved_then_us(self):
        self.assertEqual(keyboard.boot_spec(), "us")
        (self.home / ".config/steamac").mkdir(parents=True)
        (self.home / ".config/steamac/keyboard-layout").write_text("jp(kana)\n")
        self.assertEqual(keyboard.boot_spec(), "jp(kana)")
        self.cmdline.write_text("rootwait steamac.xkb=us(dvorak-l)\n")
        self.assertEqual(keyboard.boot_spec(), "us(dvorak-l)")
        self.cmdline.write_text("steamac.xkb=zz steamac.xkb=jp\n")
        self.assertEqual(keyboard.boot_spec(), "jp")

    def test_apply_boot_uses_cmdline_layout(self):
        self.cmdline.write_text("steamac.xkb=jp\n")
        rc, out = self.invoke("--apply-boot")
        self.assertEqual(rc, 0)
        self.assertIn("layout jp", out)
        self.assertEqual(self.setxkb_calls()[0][:6], ["setxkbmap", "-display", ":0", "-layout", "jp"])

    def test_boot_spec_rejects_bad_saved_file(self):
        (self.home / ".config/steamac").mkdir(parents=True)
        (self.home / ".config/steamac/keyboard-layout").write_text("../evil\n")
        self.assertEqual(keyboard.boot_spec(), "us")


if __name__ == "__main__":
    unittest.main()
