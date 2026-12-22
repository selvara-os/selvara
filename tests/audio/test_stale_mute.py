#!/usr/bin/python3 -I
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks packages/distro-base/audio/audio-stale-mute (ADR-0941) on copies of the
files of the machine the bug was found on, in a private home. Nothing outside
the temporary folder is read or written."""

import importlib.machinery
import importlib.util
import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "packages" / "distro-base" / "audio" / "audio-stale-mute"

USB = "alsa_card.usb-C-Media_Electronics_Inc._USB_Audio_Device-00"
HDMI = "alsa_card.pci-0000_01_00.1"

# default-routes of the owner's computer: the monitor's output muted, the USB
# adapter's output and microphone not.
ROUTES = (
    "[default-routes]\n"
    f'{HDMI}:output:hdmi-output-0={{"channelMap":["FL", "FR"], "mute":true, "channelVolumes":[0.063997, 0.063997], "iec958Codecs":["PCM"], "latencyOffsetNsec":0}}\n'
    f'{HDMI}:profile:output:hdmi-stereo=["hdmi-output-0"]\n'
    f'{USB}:input:analog-input-mic={{"latencyOffsetNsec":0, "channelMap":["MONO"], "mute":false, "channelVolumes":[1.000000]}}\n'
    f'{USB}:output:analog-output={{"latencyOffsetNsec":0, "channelMap":["FL", "FR"], "mute":false, "channelVolumes":[1.000000, 1.000000]}}\n'
    f'{USB}:profile:output:analog-stereo+input:mono-fallback=["analog-output", "analog-input-mic"]\n'
)


def load():
    loader = importlib.machinery.SourceFileLoader("stale_mute", str(SCRIPT))
    spec = importlib.util.spec_from_loader("stale_mute", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


class StaleMute(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.home = Path(self.temporary.name)
        self.config = self.home / "config"
        self.state = self.home / "state" / "wireplumber"
        self.config.mkdir()
        self.state.mkdir(parents=True)
        self.routes = self.state / "default-routes"
        self.routes.write_text(ROUTES)
        self.routes.chmod(0o664)
        self.plasmaparc = self.config / "plasmaparc"

    def tearDown(self):
        self.temporary.cleanup()

    def run_script(self):
        env = {"PATH": os.environ["PATH"], "XDG_CONFIG_HOME": str(self.config), "XDG_STATE_HOME": str(self.home / "state"), "HOME": str(self.home)}
        return subprocess.run([sys.executable, "-I", str(SCRIPT)], env=env, capture_output=True, text=True, check=True)

    def route(self, name):
        for line in self.routes.read_text().splitlines():
            if line.startswith(name + "="):
                return json.loads(line.partition("=")[2])
        self.fail(f"{name} is not in default-routes")

    def test_global_mute_left_behind_is_cleared(self):
        self.plasmaparc.write_text("[General]\nGlobalMute=true\nVolumeStep=5\n")
        result = self.run_script()
        hdmi = self.route(f"{HDMI}:output:hdmi-output-0")
        self.assertFalse(hdmi["mute"])
        self.assertEqual(hdmi["channelVolumes"], [0.063997, 0.063997], "a volume the user set is not touched")
        self.assertFalse(self.route(f"{USB}:output:analog-output")["mute"])
        self.assertEqual(self.plasmaparc.read_text(), "[General]\nVolumeStep=5\n")
        self.assertIn("1 saved output", result.stderr)
        self.assertEqual(stat.S_IMODE(self.routes.stat().st_mode), 0o664)
        self.assertIn(f'{HDMI}:profile:output:hdmi-stereo=["hdmi-output-0"]', self.routes.read_text())

    def test_second_run_changes_nothing(self):
        self.plasmaparc.write_text("[General]\nGlobalMute=true\n")
        self.run_script()
        before = self.routes.read_text()
        self.assertEqual(self.run_script().stderr, "")
        self.assertEqual(self.routes.read_text(), before)

    def test_a_mute_chosen_without_global_mute_stays(self):
        # No GlobalMute in plasmaparc: the mute was chosen with the volume keys
        # or the Control Center and is restored as it was.
        self.plasmaparc.write_text("[General]\nVolumeStep=5\n")
        self.run_script()
        self.assertTrue(self.route(f"{HDMI}:output:hdmi-output-0")["mute"])
        self.assertEqual(self.routes.read_text(), ROUTES)

    def test_no_plasmaparc_at_all(self):
        self.run_script()
        self.assertEqual(self.routes.read_text(), ROUTES)

    def test_a_device_muted_before_the_global_mute_stays_muted(self):
        self.plasmaparc.write_text("[General]\nGlobalMute=true\nGlobalMuteDevices=alsa_output.pci-0000_01_00.1.hdmi-stereo.0\n")
        self.run_script()
        self.assertTrue(self.route(f"{HDMI}:output:hdmi-output-0")["mute"])
        self.assertNotIn("GlobalMute", self.plasmaparc.read_text())

    def test_a_silent_route_comes_back_audible(self):
        self.routes.write_text(ROUTES.replace("0.063997", "0.000000"))
        self.plasmaparc.write_text("[General]\nGlobalMute=true\n")
        self.run_script()
        hdmi = self.route(f"{HDMI}:output:hdmi-output-0")
        self.assertFalse(hdmi["mute"])
        self.assertEqual(hdmi["channelVolumes"], [0.015625, 0.015625])

    def test_inputs_are_never_touched(self):
        routes = ROUTES.replace('"mute":false, "channelVolumes":[1.000000]}', '"mute":true, "channelVolumes":[1.000000]}')
        self.routes.write_text(routes)
        self.plasmaparc.write_text("[General]\nGlobalMute=true\n")
        self.run_script()
        self.assertTrue(self.route(f"{USB}:input:analog-input-mic")["mute"])

    def test_missing_or_damaged_state_is_not_an_error(self):
        self.plasmaparc.write_text("[General]\nGlobalMute=true\n")
        self.routes.write_text("[default-routes]\n" + f"{HDMI}:output:hdmi-output-0=not json\n")
        self.run_script()
        self.assertNotIn("GlobalMute", self.plasmaparc.read_text())
        self.routes.unlink()
        self.plasmaparc.write_text("[General]\nGlobalMute=true\n")
        self.run_script()

    def test_card_prefix(self):
        module = load()
        self.assertEqual(module.card_prefix("alsa_output.pci-0000_01_00.1.hdmi-stereo.0"), "alsa_card.pci-0000_01_00.1:")
        self.assertEqual(module.card_prefix("alsa_output.usb-C-Media_Electronics_Inc._USB_Audio_Device-00.analog-stereo.1"),
                         f"{USB}:")
        self.assertEqual(module.card_prefix("bluez_output.AA_BB_CC_DD_EE_FF.1.0"), "bluez_card.AA_BB_CC_DD_EE_FF:")
        self.assertIsNone(module.card_prefix("something-else"))


if __name__ == "__main__":
    unittest.main()
