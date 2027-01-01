#!/usr/bin/env python3
"""guest/layer/usr/lib/steamac/steam-fex-eac: VRChat compatibility-tool handoff and launch options."""
import importlib.machinery
import importlib.util
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / "guest/layer/usr/lib/steamac/steam-fex-eac"
sys.path.insert(0, str(SCRIPT.parent))


def load_module():
    loader = importlib.machinery.SourceFileLoader("steam_fex_eac", str(SCRIPT))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    mod = importlib.util.module_from_spec(spec)
    sys.dont_write_bytecode = True
    loader.exec_module(mod)
    return mod


CONFIG = '''"InstallConfigStore"
{
\t"Software"
\t{
\t\t"Valve"
\t\t{
\t\t\t"Steam"
\t\t\t{
\t\t\t\t"CompatToolMapping"
\t\t\t\t{
%s\t\t\t\t}
\t\t\t}
\t\t}
\t}
}
'''
LOCAL = '''"UserLocalConfigStore"
{
\t"Software"
\t{
\t\t"Valve"
\t\t{
\t\t\t"Steam"
\t\t\t{
\t\t\t\t"apps"
\t\t\t\t{
\t\t\t\t\t"438100"
\t\t\t\t\t{
%s\t\t\t\t\t}
\t\t\t\t}
\t\t\t}
\t\t}
\t}
}
'''


class FexEacTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name).resolve()
        self.home = self.root / "home"
        self.steam = self.home / ".local/share/Steam"
        self.state = self.root / "state/fex-eac"
        self.gfx_state = self.root / "state/gfx-path"
        self.payload = self.root / "payload"
        self.work = self.root / "fex-work"
        self.cmdline = self.root / "cmdline"
        self.cmdline.write_text("steamac.gfx=vulkan steamac.fex_eac=1\n")
        (self.steam / "steamapps").mkdir(parents=True)
        (self.steam / "steamapps/appmanifest_438100.acf").write_text('"AppState"\n{\n}\n')
        for d in ("Proton - Experimental", "Proton EasyAntiCheat Runtime"):
            (self.steam / "steamapps/common" / d).mkdir(parents=True)
        (self.steam / "config").mkdir(parents=True)
        self.write_config("")
        self.local = self.steam / "userdata/123/config/localconfig.vdf"
        self.local.parent.mkdir(parents=True)
        self.write_local("")
        self.saved_env = dict(os.environ)
        self.env = dict(os.environ, HOME=str(self.home), STEAMAC_CMDLINE=str(self.cmdline),
                        STEAMAC_STEAM_ROOT=str(self.steam), STEAMAC_DXMT_DIR=str(self.payload),
                        STEAMAC_FEX_DIR=str(self.payload), XDG_STATE_HOME=str(self.state.parent),
                        STEAMAC_GFX_STATE=str(self.gfx_state),
                        XDG_RUNTIME_DIR=str(self.root / "run"), XDG_DATA_HOME=str(self.home / ".local/share"),
                        XDG_CONFIG_HOME=str(self.home / ".config"))
        os.environ.clear(); os.environ.update(self.env)
        self.mod = load_module()
        self.mod.HOME, self.mod.STEAM, self.mod.STATE = self.home, self.steam, self.state
        self.mod.WORK, self.mod.PAYLOAD = self.work, self.payload
        self.mod.TOOL = self.steam / "steamapps/common/FEX-Emu"
        self.mod.PREBUILT = self.payload / "prebuilt.tar.gz"

    def tearDown(self):
        os.environ.clear(); os.environ.update(self.saved_env)
        self.tmp.cleanup()

    def write_config(self, entries):
        (self.steam / "config/config.vdf").write_text(CONFIG % entries)

    def write_local(self, entries):
        self.local.write_text(LOCAL % entries)

    def mapping(self):
        return self.mod.runpy.run_path(str(SCRIPT.with_name("steam-compat-default")))["mappings"](
            (self.steam / "config/config.vdf").read_text()).get("438100", {})

    def launch_options(self):
        values, _, _ = self.mod.runpy.run_path(str(SCRIPT.with_name("steam-compat-default")))["vdf_entries"](
            self.local.read_text())
        return values.get(("userlocalconfigstore", "software", "valve", "steam", "apps", "438100", "launchoptions"), ("",))[0]

    def test_sets_proton_experimental_and_wraps_launch_options(self):
        self.cmdline.write_text("steamac.gfx=dxmt steamac.fex_eac=1\n")
        self.write_local('\t\t\t\t\t\t"LaunchOptions"\t\t"WINEDEBUG=-all %command%"\n')
        self.mod.configure_vrchat()
        self.assertEqual(self.mapping()["name"], "proton_experimental")
        self.assertEqual(self.launch_options(), "WINEDEBUG=-all /usr/lib/steamac/eac-launch 438100 %command%")

    def test_dxmt_handoff_removes_only_our_proton_experimental_mapping(self):
        self.cmdline.write_text("steamac.gfx=dxmt steamac.fex_eac=1\n")
        self.write_config('\t\t\t\t\t"438100"\n\t\t\t\t\t{\n\t\t\t\t\t\t"name"\t\t"proton_experimental"\n'
                          '\t\t\t\t\t\t"config"\t\t""\n\t\t\t\t\t\t"priority"\t\t"250"\n\t\t\t\t\t}\n')
        (self.payload / "x86_64-unix").mkdir(parents=True)
        (self.payload / "x86_64-unix/winemetal.so").write_bytes(b"x")
        self.state.mkdir(parents=True)
        (self.state / "vrchat-compat-tool").write_text("proton_experimental\n")
        self.mod.configure_vrchat()
        self.assertEqual(self.mapping(), {})
        self.assertTrue((self.state / "vrchat-compat-handoff".replace("handoff", "handed-off")).exists())

    def test_owned_arm64ec_mapping_is_reclaimed_to_x86_proton_experimental(self):
        self.cmdline.write_text("steamac.gfx=dxmt steamac.fex_eac=1\n")
        self.write_config('\t\t\t\t\t"438100"\n\t\t\t\t\t{\n\t\t\t\t\t\t"name"\t\t"steamac_dxmt_arm64ec"\n'
                          '\t\t\t\t\t\t"config"\t\t""\n\t\t\t\t\t\t"priority"\t\t"250"\n\t\t\t\t\t}\n')
        self.gfx_state.mkdir(parents=True)
        (self.gfx_state / "compat-default.json").write_text(json.dumps({"mapped": {"438100": "steamac_dxmt_arm64ec"}}))
        self.mod.configure_vrchat()
        self.assertEqual(self.mapping()["name"], "proton_experimental")
        marker = self.gfx_state / "compat-default.json"
        self.assertTrue(not marker.exists() or "438100" not in json.loads(marker.read_text())["mapped"])

    def test_users_own_tool_is_kept(self):
        self.write_config('\t\t\t\t\t"438100"\n\t\t\t\t\t{\n\t\t\t\t\t\t"name"\t\t"proton_9"\n'
                          '\t\t\t\t\t\t"config"\t\t""\n\t\t\t\t\t\t"priority"\t\t"250"\n\t\t\t\t\t}\n')
        self.mod.configure_vrchat()
        self.assertEqual(self.mapping()["name"], "proton_9")
        self.assertEqual(self.launch_options(), "/usr/lib/steamac/eac-launch 438100 %command%")


if __name__ == "__main__":
    unittest.main()
