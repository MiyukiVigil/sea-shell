import importlib.util
import os
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('sea_gamepad', ROOT / 'quickshell/scripts/system/sea-gamepad.py')
gp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gp)


class ControllerDetectionTests(unittest.TestCase):
    def test_detect_family_by_vid_pid_and_name(self):
        self.assertEqual(gp.detect_family(0x057E, 0x2069, "Nintendo Co., Ltd. Pro Controller"), "switch2_pro")
        self.assertEqual(gp.detect_family(0x0000, 0x0000, "Nintendo Switch 2 Pro Controller"), "switch2_pro")
        self.assertEqual(gp.detect_family(0x057E, 0x2009, "Pro Controller"), "switch_pro")
        self.assertEqual(gp.detect_family(0x054C, 0x0CE6, "DualSense Wireless Controller"), "dualsense")
        self.assertEqual(gp.detect_family(0x054C, 0x0DF2, "DualSense Edge Wireless Controller"), "dualsense")
        self.assertEqual(gp.detect_family(0x0000, 0x0000, "Wireless Controller"), "dualsense")
        self.assertEqual(gp.detect_family(0x045E, 0x0B12, "Microsoft Xbox Series S|X Controller"), "xbox_series")
        self.assertEqual(gp.detect_family(0x045E, 0x0B13, "Xbox Wireless Controller"), "xbox_series")
        self.assertEqual(gp.detect_family(0x28DE, 0x1205, "Steam Deck"), "steamdeck")
        self.assertEqual(gp.detect_family(0x2DC8, 0x3106, "8BitDo Ultimate Wireless"), "generic")

    def test_face_button_mapping_positional_vs_xbox(self):
        # Xbox (xpad): 307 (BTN_X) is West (left), 308 (BTN_Y) is North (top)
        self.assertEqual(gp.inspect_button_name(gp.CODE_BTN_SOUTH, "xbox_series"), "south")
        self.assertEqual(gp.inspect_button_name(gp.CODE_BTN_EAST, "xbox_series"), "east")
        self.assertEqual(gp.inspect_button_name(gp.CODE_BTN_NORTH, "xbox_series"), "west")
        self.assertEqual(gp.inspect_button_name(gp.CODE_BTN_WEST, "xbox_series"), "north")

        # Positional drivers (DualSense, Switch Pro, Switch 2 Pro): 307 is North (top), 308 is West (left)
        for fam in ("dualsense", "switch_pro", "switch2_pro"):
            self.assertEqual(gp.inspect_button_name(gp.CODE_BTN_NORTH, fam), "north")
            self.assertEqual(gp.inspect_button_name(gp.CODE_BTN_WEST, fam), "west")

    def test_switch2_and_dualsense_extra_buttons(self):
        self.assertEqual(gp.inspect_button_name(gp.CODE_BTN_C, "switch2_pro"), "c")
        self.assertEqual(gp.inspect_button_name(gp.CODE_BTN_GRIPL, "switch2_pro"), "gl")
        self.assertEqual(gp.inspect_button_name(gp.CODE_BTN_GRIPR, "switch2_pro"), "gr")
        self.assertEqual(gp.inspect_button_name(gp.CODE_BTN_Z, "switch_pro"), "share")
        self.assertEqual(gp.inspect_button_name(gp.CODE_KEY_RECORD, "xbox_series"), "share")
        self.assertEqual(gp.inspect_button_name(gp.CODE_KEY_MICMUTE, "dualsense"), "mute")
        self.assertEqual(gp.inspect_button_name(gp.CODE_BTN_LEFT, "dualsense"), "touchpad")


class InspectStateTests(unittest.TestCase):
    def test_sticks_triggers_dpad_and_extra_buttons(self):
        pad = gp.Pad({
            gp.ec.ABS_X: (-32768, 32767),
            gp.ec.ABS_Y: (-32768, 32767),
            gp.ec.ABS_RX: (0, 255),
            gp.ec.ABS_RY: (0, 255),
            gp.ec.ABS_Z: (0, 255),
            gp.ec.ABS_RZ: (0, 255),
        })
        st = gp.InspectState("dualsense", True)
        st.feed(pad, gp.ec.EV_ABS, gp.ec.ABS_X, 32767)
        st.feed(pad, gp.ec.EV_ABS, gp.ec.ABS_RX, 0)
        st.feed(pad, gp.ec.EV_ABS, gp.ec.ABS_Z, 128)
        st.feed(pad, gp.ec.EV_ABS, gp.ec.ABS_HAT0Y, -1)
        st.feed(pad, gp.ec.EV_KEY, gp.CODE_BTN_SOUTH, 1)
        st.feed(pad, gp.ec.EV_KEY, 999, 1)

        snap = st.snapshot("event7")
        self.assertEqual(snap["id"], "event7")
        self.assertAlmostEqual(snap["axes"]["lx"], 1.0, places=2)
        self.assertAlmostEqual(snap["axes"]["rx"], -1.0, places=2)
        self.assertAlmostEqual(snap["axes"]["lt"], 0.502, places=2)
        self.assertIn("south", snap["buttons"])
        self.assertIn("up", snap["buttons"])
        self.assertEqual(snap["extra"], ["BTN_999"])

    def test_digital_triggers_drive_lt_rt_on_switch(self):
        pad = gp.Pad({})
        st = gp.InspectState("switch2_pro", True)
        st.feed(pad, gp.ec.EV_KEY, gp.CODE_BTN_TL2, 1)
        st.feed(pad, gp.ec.EV_KEY, gp.CODE_BTN_GRIPL, 1)
        snap = st.snapshot("event9")
        self.assertEqual(snap["axes"]["lt"], 1.0)
        self.assertIn("zl", snap["buttons"])
        self.assertIn("gl", snap["buttons"])
        st.feed(pad, gp.ec.EV_KEY, gp.CODE_BTN_TL2, 0)
        self.assertEqual(st.snapshot("event9")["axes"]["lt"], 0.0)


class SysfsHelpersTests(unittest.TestCase):
    def test_sysfs_has_bit_for_btn_south(self):
        # BTN_SOUTH = 304 -> word index 4, bit 48 on 64-bit (1 << 48 = 0x1000000000000)
        if gp.WORD_BITS == 64:
            cap = "1000000000000 0 0 0 0"
            self.assertTrue(gp.sysfs_has_bit(cap, gp.CODE_BTN_SOUTH))
            self.assertFalse(gp.sysfs_has_bit(cap, gp.CODE_BTN_EAST))

    def test_battery_and_rgb_led_sysfs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "hid"
            ev = root / "input" / "input1" / "event1"
            ev.mkdir(parents=True)
            ps = root / "power_supply" / "ps-controller-battery-aa:bb"
            ps.mkdir(parents=True)
            (ps / "capacity").write_text("82\n")
            (ps / "status").write_text("Discharging\n")

            led = root / "leds" / "0005:054C:0CE6:rgb:indicator"
            led.mkdir(parents=True)
            (led / "max_brightness").write_text("255\n")
            (led / "brightness").write_text("255\n")
            (led / "multi_intensity").write_text("10 20 30\n")

            bat_dir = gp.battery_dir(str(ev))
            self.assertEqual(bat_dir, str(ps))
            self.assertEqual(gp.read_battery(bat_dir), {"pct": 82, "status": "Discharging"})

            leds = gp.discover_leds(str(ev))
            self.assertEqual(len(leds), 1)
            self.assertEqual(leds[0]["kind"], "rgb_multi")
            self.assertTrue(gp.set_led_rgb(leds[0], 99, 199, 221))
            self.assertEqual((led / "multi_intensity").read_text().strip(), "99 199 221")
            info = gp.led_to_json(leds[0])
            self.assertEqual(info["color"], [99, 199, 221])
            self.assertEqual(info["brightness"], 100)


class PaddleRemapTests(unittest.TestCase):
    def test_gl_gr_c_emit_mapped_button_or_shell_action(self):
        emitted = []
        orig_emit = gp.emit
        try:
            gp.emit = emitted.append
            r = gp.Reader(allow_virtual=False, inspect=False)
            r.paddles = {"gl": "x", "gr": "screenshot", "c": "qam"}

            r.handle("gl", True)
            r.handle("gl", False)
            r.handle("gr", True)
            r.handle("gr", False)
            r.handle("c", True)
            r.handle("c", False)

            self.assertEqual(emitted, [
                {"t": "press", "b": "x"},
                {"t": "release", "b": "x"},
                {"t": "action", "a": "screenshot", "src": "gr"},
                {"t": "action", "a": "qam", "src": "c"},
            ])
        finally:
            gp.emit = orig_emit

    def test_switch_evdev_a_is_confirm_and_b_is_back(self):
        pad = gp.Pad({})
        # Physical A on Switch is BTN_EAST (305) -> confirm ("a")
        self.assertEqual(pad.feed(gp.ec.EV_KEY, gp.CODE_BTN_EAST, 1, "switch2_pro"), [("a", True)])
        # Physical B on Switch is BTN_SOUTH (304) -> back ("b")
        self.assertEqual(pad.feed(gp.ec.EV_KEY, gp.CODE_BTN_SOUTH, 1, "switch2_pro"), [("b", True)])
        # Xbox stays normal: BTN_SOUTH = "a", BTN_EAST = "b"
        self.assertEqual(pad.feed(gp.ec.EV_KEY, gp.CODE_BTN_SOUTH, 1, "xbox_series"), [("a", True)])
        self.assertEqual(pad.feed(gp.ec.EV_KEY, gp.CODE_BTN_EAST, 1, "xbox_series"), [("b", True)])

    def test_capture_button_mapping_and_dynamic_inspect(self):
        pad = gp.Pad({})
        self.assertEqual(pad.feed(gp.ec.EV_KEY, gp.CODE_BTN_Z, 1, "switch2_pro"), [("capture", True)])
        self.assertEqual(pad.feed(gp.ec.EV_KEY, gp.CODE_KEY_RECORD, 1, "xbox_series"), [("capture", True)])
        self.assertIn((15, "capture"), gp.SDL3_NAV_BUTTONS)
        self.assertIn((15, "capture"), gp.SDL3_NAV_BUTTONS_SWITCH)

        r = gp.Reader(allow_virtual=False, inspect=False)
        self.assertFalse(r.inspect_live)
        r.apply_word("inspect on")
        self.assertTrue(r.inspect_live)
        r.apply_word("inspect off")
        self.assertFalse(r.inspect_live)

        # pause must set paused=True BEFORE syncing SDL3 so usbfs is actually released
        closed = []
        class FakeSdl3:
            def close(self): closed.append(True)
            def pad_entries(self): return []
            def sync_uinput(self, forward): pass
        r.sdl3 = FakeSdl3()
        r.apply_word("pause")
        self.assertTrue(r.paused)
        self.assertIsNone(r.sdl3)
        self.assertEqual(closed, [True])

        # game mode ungrabs evdev without pausing, keeping Home & Capture + uinput bridge active
        r.apply_word("game")
        self.assertFalse(r.paused)
        self.assertTrue(r.game_mode)
        self.assertFalse(r.exclusive)
        # Ensure Home and Capture are NOT in SDL3_UINPUT_BUTTONS (sea-shell keeps ownership)
        uinput_indices = {idx for idx, _ in gp.SDL3_UINPUT_BUTTONS}
        self.assertNotIn(5, uinput_indices)   # Home
        self.assertNotIn(15, uinput_indices)  # Capture
        self.assertIn("replay", gp.PADDLE_ACTIONS)


if __name__ == "__main__":
    unittest.main()
