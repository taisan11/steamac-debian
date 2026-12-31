#!/usr/bin/env python3
"""Check the guest URL forwarder and xdg-open wrapper."""

from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
OPEN = ROOT / "guest/debian/overlay/usr/local/bin/steamac-open-url"
XDG = ROOT / "guest/debian/overlay/usr/local/bin/xdg-open"


class OpenURLTests(unittest.TestCase):
    def test_forwards_http_links_to_the_port(self):
        with tempfile.TemporaryDirectory() as directory:
            port = Path(directory) / "fx.url"
            env = dict(os.environ, STEAMAC_OPEN_URL_PORT=str(port))
            run = subprocess.run(["/bin/sh", str(OPEN), "https://example.com/a?b=1\n"],
                                 env=env, text=True, capture_output=True, timeout=5)
            self.assertEqual(run.returncode, 0, run.stderr)
            self.assertEqual(port.read_text(), "https://example.com/a?b=1\n")

    def test_xdg_open_only_forwards_http_links(self):
        with tempfile.TemporaryDirectory() as directory:
            port = Path(directory) / "fx.url"
            bin_dir = Path(directory) / "bin"
            bin_dir.mkdir()
            (bin_dir / "steamac-open-url").write_text(OPEN.read_text())
            (bin_dir / "steamac-open-url").chmod(0o755)
            script = (XDG.read_text()
                      .replace("/usr/local/bin/steamac-open-url", "steamac-open-url"))
            xdg = Path(directory) / "xdg-open"
            xdg.write_text(script)
            xdg.chmod(0o755)
            env = dict(os.environ, STEAMAC_OPEN_URL_PORT=str(port), PATH=f"{bin_dir}:/usr/bin:/bin")
            for target in ("http://example.com/x", "https://steamcommunity.com/"):
                run = subprocess.run(["/bin/sh", str(xdg), target], env=env,
                                     text=True, capture_output=True, timeout=5)
                self.assertEqual(run.returncode, 0, run.stderr)
            self.assertEqual(port.read_text(),
                             "http://example.com/x\nhttps://steamcommunity.com/\n")
            port.unlink()
            run = subprocess.run(["/bin/sh", str(xdg), "mailto:user@example.com"], env=env,
                                 text=True, capture_output=True, timeout=5)
            self.assertEqual(run.returncode, 0, run.stderr)
            self.assertFalse(port.exists())


if __name__ == "__main__":
    unittest.main()
