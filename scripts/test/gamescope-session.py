#!/usr/bin/env python3
"""Exercise the Debian gamescope session script and gamescope-onready helpers."""

from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SESSION = ROOT / "guest/debian/overlay/usr/lib/steamos/gamescope-session"
ONREADY = ROOT / "guest/debian/overlay/usr/lib/steamos/gamescope-onready"
CLEANUP = ROOT / "guest/debian/overlay/usr/lib/steamos/gamescope-cleanup"


class GamescopeSessionTests(unittest.TestCase):
    def run_session(self, cmdline, env_extra=None):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            bin_dir = root / "bin"
            bin_dir.mkdir()
            (root / "run").mkdir()
            (root / "share").mkdir()
            (root / "cmdline").write_text(cmdline + "\n")
            (root / "home").mkdir()
            (root / "cleanup").write_text("")
            for name in ("cursor.png", "cursor-24.png", "cursor-48.png"):
                (root / "share" / name).write_bytes(b"PNG")

            def command(name, body):
                path = bin_dir / name
                path.write_text("#!/bin/bash\n" + body + "\n")
                path.chmod(0o755)

            for name in ("ln", "mkfifo", "rm"):
                (bin_dir / name).symlink_to(shutil.which(name))
            command("mktemp", "printf 'run\\n'")
            command("flock", ":")
            command("gamescope", "if [ -n \"${STEAMAC_TEST_XKB:-}\" ]; then printf 'XKB=%s\\nVAR=%s\\n' \"${XKB_DEFAULT_LAYOUT-}\" \"${XKB_DEFAULT_VARIANT-}\"; fi; printf '%s\\n' \"${XCURSOR_SIZE-<unset>}\" \"$@\"")

            script = (SESSION.read_text()
                      .replace("/proc/cmdline", "cmdline")
                      .replace("/usr/lib/steamos/gamescope-cleanup", "./cleanup")
                      .replace("/usr/share/steamac", "./share")
                      .replace("/usr/games/gamescope", "gamescope")
                      .replace("/usr/lib/steamos/gamescope-onready", "./onready"))
            env = {"PATH": f"{bin_dir}:/usr/bin:/bin", "XDG_RUNTIME_DIR": str(root), "HOME": str(root / "home"),
                   "NOTIFY_SOCKET": "/tmp/notify.sock"}
            if env_extra:
                env.update(env_extra)
            run = subprocess.run(["/bin/bash", "-c", script], cwd=root, env=env,
                                 check=True, text=True, capture_output=True, timeout=5)
            lines = run.stdout.splitlines()
            xcursor, args = lines[0], lines[1:]
            return xcursor, args, run.stderr

    def arg(self, args, flag):
        return args[args.index(flag) + 1]

    def test_default_session_arguments(self):
        xcursor, args, _ = self.run_session("rootwait")
        self.assertEqual(xcursor, "24")
        self.assertEqual(self.arg(args, "--backend"), "drm")
        self.assertEqual(self.arg(args, "--xwayland-count"), "2")
        self.assertEqual(self.arg(args, "--max-scale"), "2")
        self.assertEqual(self.arg(args, "--cursor"), "./share/cursor-24.png")
        self.assertEqual(self.arg(args, "--cursor-hotspot"), "4,2")
        self.assertEqual(self.arg(args, "--cursor-scale-height"), "0")
        self.assertIn("--steam", args)
        self.assertIn("--keep-alive", args)
        self.assertNotIn("--mangoapp", args)
        self.assertEqual(args[-2:], ["--", "./onready"])

    def test_cursor_presets(self):
        cases = [
            ("rootwait", "24", "./share/cursor-24.png", "4,2", "0"),
            ("steamac.cursor_scale_height=0", "24", "./share/cursor-24.png", "4,2", "0"),
            ("steamac.cursor_scale_height=30", "48", "./share/cursor-48.png", "8,5", "0"),
            ("steamac.cursor_scale_height=240", "<unset>", "./share/cursor.png", "5,3", "240"),
            ("steamac.cursor_scale_height=360", "<unset>", "./share/cursor.png", "5,3", "360"),
            ("steamac.cursor_scale_height=720", "<unset>", "./share/cursor.png", "5,3", "720"),
            ("steamac.cursor_scale_height=720 steamac.cursor_scale_height=48", "24", "./share/cursor-24.png", "4,2", "0"),
        ]
        for cmdline, xcursor, cursor, hotspot, scale in cases:
            with self.subTest(cmdline=cmdline):
                got_xcursor, args, _ = self.run_session(cmdline)
                self.assertEqual(got_xcursor, xcursor)
                self.assertEqual(self.arg(args, "--cursor"), cursor)
                self.assertEqual(self.arg(args, "--cursor-hotspot"), hotspot)
                self.assertEqual(self.arg(args, "--cursor-scale-height"), scale)

    def test_overrides(self):
        xcursor, args, _ = self.run_session(
            "rootwait",
            {"STEAMAC_GAMESCOPE_BACKEND": "sdl", "STEAMAC_GAMESCOPE_MANGOAPP": "1",
             "STEAMAC_GAMESCOPE_EXTRA_ARGS": "--prefer-output DP-1 --adaptive-sync"})
        self.assertEqual(self.arg(args, "--backend"), "sdl")
        self.assertIn("--mangoapp", args)
        self.assertIn("--prefer-output", args)
        self.assertEqual(self.arg(args, "--prefer-output"), "DP-1")
        self.assertIn("--adaptive-sync", args)

    def xkb(self, cmdline, env_extra=None, saved=None):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            bin_dir = root / "bin"
            bin_dir.mkdir()
            (root / "run").mkdir()
            (root / "share").mkdir()
            (root / "home").mkdir()
            if saved is not None:
                (root / "home/.config/steamac").mkdir(parents=True)
                (root / "home/.config/steamac/keyboard-layout").write_text(saved + "\n")
            (root / "cmdline").write_text(cmdline + "\n")
            (root / "cleanup").write_text("")

            def command(name, body):
                path = bin_dir / name
                path.write_text("#!/bin/bash\n" + body + "\n")
                path.chmod(0o755)

            for name in ("ln", "mkfifo", "rm"):
                (bin_dir / name).symlink_to(shutil.which(name))
            command("mktemp", "printf 'run\\n'")
            command("flock", ":")
            command("gamescope", "printf 'XKB=%s\\nVAR=%s\\n' \"${XKB_DEFAULT_LAYOUT-}\" \"${XKB_DEFAULT_VARIANT-}\"")
            script = (SESSION.read_text()
                      .replace("/proc/cmdline", "cmdline")
                      .replace("/usr/lib/steamos/gamescope-cleanup", "./cleanup")
                      .replace("/usr/share/steamac", "./share")
                      .replace("/usr/games/gamescope", "gamescope")
                      .replace("/usr/lib/steamos/gamescope-onready", "./onready"))
            env = {"PATH": f"{bin_dir}:/usr/bin:/bin", "XDG_RUNTIME_DIR": str(root), "HOME": str(root / "home")}
            if env_extra:
                env.update(env_extra)
            run = subprocess.run(["/bin/bash", "-c", script], cwd=root, env=env,
                                 check=True, text=True, capture_output=True, timeout=5)
            return run.stdout.splitlines()[:2]

    def test_xkb_layout_from_cmdline_saved_file_and_invalid(self):
        self.assertEqual(self.xkb("rootwait steamac.xkb=jp"), ["XKB=jp", "VAR="])
        self.assertEqual(self.xkb("steamac.xkb=jp(OADG109A)"), ["XKB=jp", "VAR=OADG109A"])
        self.assertEqual(self.xkb("steamac.xkb=us(dvorak-l)"), ["XKB=us", "VAR=dvorak-l"])
        self.assertEqual(self.xkb("rootwait", saved="jp(kana)"), ["XKB=jp", "VAR=kana"])
        self.assertEqual(self.xkb("steamac.xkb=jp", saved="us"), ["XKB=jp", "VAR="])
        self.assertEqual(self.xkb("steamac.xkb=../bad", saved="jp"), ["XKB=us", "VAR="])
        self.assertEqual(self.xkb("rootwait", saved="../bad"), ["XKB=us", "VAR="])

    def test_cleanup_unsets_session_environment(self):
        run = subprocess.run(
            ["/bin/bash", "-c",
             'DISPLAY=:1 WAYLAND_DISPLAY=wayland-1 GAMESCOPE_WAYLAND_DISPLAY=x ENABLE_GAMESCOPE_WSI=1 '
             'XDG_SESSION_TYPE=wayland QT_QPA_PLATFORM=xcb; source "$1"; '
             'for v in DISPLAY WAYLAND_DISPLAY GAMESCOPE_WAYLAND_DISPLAY ENABLE_GAMESCOPE_WSI XDG_SESSION_TYPE QT_QPA_PLATFORM; do '
             '  eval "test -z \\"\\${$v+x}\\"" || { echo "$v still set"; exit 1; }; done',
             "_", str(CLEANUP)],
            text=True, capture_output=True, timeout=5)
        self.assertEqual(run.returncode, 0, run.stderr)


class GamescopePackagingTests(unittest.TestCase):
    def test_helpers_are_linked_into_local_bin(self):
        script = (ROOT / "scripts/debian/in-container.sh").read_text()
        self.assertIn('for helper in /usr/games/gamescope*; do\n'
                      '    ln -sfn "$helper" "/usr/local/bin/${helper##*/}"\n'
                      'done', script)


class GamescopeOnreadyTests(unittest.TestCase):
    def test_publishes_environment_and_notifies(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            bin_dir = root / "bin"
            bin_dir.mkdir()
            log = root / "calls"
            (root / "share").mkdir()
            (root / "run").mkdir()
            for name, body in {
                "keyboard": f'echo "keyboard $*" >> "{log}"',
                "systemctl": f'echo "systemctl $*" >> "{log}"\n[ "$1 $2" = "--user set-environment" ] && echo "$3" >> "{log}" || true',
                "systemd-notify": f'echo "notify $* NOTIFY_SOCKET=${{NOTIFY_SOCKET-}}" >> "{log}"',
                "xhost": f'echo "xhost $*" >> "{log}"',
                "xrdb": f'echo "xrdb $*" >> "{log}"',
            }.items():
                path = bin_dir / name
                path.write_text("#!/bin/bash\n" + body + "\n")
                path.chmod(0o755)
            script = (ONREADY.read_text()
                      .replace("/usr/lib/steamac/steam-keyboard", str(bin_dir / "keyboard"))
                      .replace("exec sleep infinity", "exit 0"))
            (root / "onready").write_text(script)
            env = {
                "PATH": f"{bin_dir}:/usr/bin:/bin", "XDG_RUNTIME_DIR": str(root / "run"),
                "GAMESCOPE_READY_NOTIFY_SOCKET": "/tmp/gamescope.notify",
                "DISPLAY": ":0", "GAMESCOPE_WAYLAND_DISPLAY": "gamescope-0",
            }
            run = subprocess.run(["/bin/bash", str(root / "onready")], env=env,
                                 text=True, capture_output=True, timeout=5)
            self.assertEqual(run.returncode, 0, run.stderr)
            calls = log.read_text()
            self.assertIn("set-environment DISPLAY=:0", calls)
            self.assertIn("set-environment GAMESCOPE_WAYLAND_DISPLAY=gamescope-0", calls)
            self.assertIn("set-environment ENABLE_GAMESCOPE_WSI=1", calls)
            self.assertIn("notify --ready NOTIFY_SOCKET=/tmp/gamescope.notify", calls)
            self.assertIn("start --no-block steam.service", calls)
            self.assertIn("keyboard --apply-boot", calls)
            envfile = (root / "run/gamescope-steam.env").read_text()
            self.assertIn("DISPLAY=:0", envfile)
            self.assertIn("ENABLE_GAMESCOPE_WSI=1", envfile)


if __name__ == "__main__":
    unittest.main()
