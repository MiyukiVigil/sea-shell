import base64
import importlib.util
import json
import os
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SYS = ROOT / "quickshell" / "scripts" / "system"
WALL = ROOT / "quickshell" / "scripts" / "wallpaper"


def load_mod(path: Path, name: str):
    spec = importlib.util.spec_from_file_location(name, str(path))
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class TestV9Features(unittest.TestCase):
    def test_sea_lens_detectors(self):
        lens = load_mod(SYS / "sea-lens.py", "sea_lens")

        c = lens.inspect_text("#63c7dd")
        self.assertEqual(c["kind"], "color")
        self.assertEqual(c["swatch"], "#63c7dd")

        ts = lens.inspect_text("1700000000")
        self.assertEqual(ts["kind"], "timestamp")
        self.assertIn("2023", ts["raw"])

        u = lens.inspect_text("https://example.com/page?utm_source=x&id=42&fbclid=abc")
        self.assertEqual(u["kind"], "url")
        self.assertEqual(lens.clean_url(u["raw"]), "https://example.com/page?id=42")

        j = lens.inspect_text('{"sea":"shell","v":9}')
        self.assertEqual(j["kind"], "json")

        b64 = base64.b64encode(b"hello seashell 9.0").decode()
        d = lens.inspect_text(b64)
        self.assertEqual(d["kind"], "base64")
        self.assertEqual(d["raw"], "hello seashell 9.0")

        p = lens.inspect_text(str(ROOT / "README.md"))
        self.assertEqual(p["kind"], "path")

    def test_tidemarks_record_and_timeline(self):
        tm = load_mod(SYS / "sea-tidemarks.py", "sea_tidemarks")
        with tempfile.TemporaryDirectory() as td:
            tm.DATA_DIR = Path(td)
            tm.LOG_FILE = Path(td) / "tidemarks.jsonl"
            r1 = tm.record("focus", "kitty", "cargo build", "1", "0xabc")
            self.assertTrue(r1["ok"])
            r2 = tm.record("focus", "kitty", "cargo build", "1", "0xabc")
            self.assertTrue(r2.get("deduped"))
            r3 = tm.record("focus", "firefox", "Docs", "2", "0xdef")
            self.assertTrue(r3["ok"])
            tl = tm.timeline(hours=4)
            self.assertEqual(tl["count"], 2)
            self.assertGreaterEqual(len(tl["groups"]), 1)

    def test_replay_trim_bitrate_math(self):
        rt = load_mod(SYS / "sea-replay-trim.py", "sea_replay_trim")
        b10 = rt.calc_bitrate_kbps(30.0, 9.5)
        b25 = rt.calc_bitrate_kbps(30.0, 23.5)
        self.assertGreater(b25, b10)
        self.assertGreaterEqual(b10, 250)

    def test_phone_deck_profile_resolution(self):
        dk = load_mod(SYS / "sea-phone-deck-sync.py", "sea_phone_deck_sync")
        self.assertEqual(dk.resolve_profile("kitty", False), "coding")
        self.assertEqual(dk.resolve_profile("kitty", True), "gaming")
        self.assertEqual(dk.resolve_profile("steam_app_12345", False), "gaming")
        self.assertEqual(dk.resolve_profile("firefox", False), "media")
        self.assertEqual(dk.resolve_profile("unknown-app", False), "default")

    def test_currents_rule_matching(self):
        cur = load_mod(SYS / "sea-currents.py", "sea_currents")
        rules = [
            {
                "id": "r1",
                "name": "Campus",
                "enabled": True,
                "when": {"ssid_contains": "eduroam", "ac": False},
                "then": {"privacy_guard": True, "fan": "quiet"},
            },
            {
                "id": "r2",
                "name": "Disabled",
                "enabled": False,
                "when": {"ssid_contains": "eduroam"},
                "then": {"fan": "max"},
            },
        ]
        res = cur.evaluate({"ssid": "eduroam-5G", "ac": False, "hour": 14}, rules)
        self.assertEqual(res["ids"], ["r1"])
        self.assertEqual(res["actions"], {"privacy_guard": True, "fan": "quiet"})
        res_ac = cur.evaluate({"ssid": "eduroam-5G", "ac": True, "hour": 14}, rules)
        self.assertEqual(res_ac["ids"], [])

    def test_coves_persistence(self):
        cv = load_mod(SYS / "sea-coves.py", "sea_coves")
        with tempfile.TemporaryDirectory() as td:
            cv.CFG = Path(td) / "coves.json"
            cv.save({"1": {"name": "Code", "icon": "terminal", "private": True}})
            loaded = cv.load()
            self.assertEqual(loaded["1"]["name"], "Code")
            self.assertTrue(loaded["1"]["private"])

    def test_projects_diff_on_self_repo(self):
        pj = load_mod(SYS / "sea-projects.py", "sea_projects")
        info = pj._probe_repo(ROOT)
        self.assertIsNotNone(info)
        self.assertEqual(info["name"], ROOT.name)
        d = pj.diff_stat(ROOT)
        self.assertTrue(d["ok"])

    def test_sea_ext_scaffold_list_toggle_run(self):
        ext = load_mod(SYS / "sea-ext.py", "sea_ext")
        with tempfile.TemporaryDirectory() as td:
            ext.EXT_ROOT = Path(td)
            sc = ext.scaffold("hello-tide", "bar-pill")
            self.assertTrue(sc["ok"])
            items = ext.list_extensions()
            self.assertEqual(len(items), 1)
            self.assertTrue(items[0]["valid"])
            run_res = ext.run_extension("hello-tide")
            self.assertTrue(run_res["ok"])
            self.assertEqual(run_res["output"]["text"], "Ready")
            ext.set_enabled("hello-tide", False)
            run_off = ext.run_extension("hello-tide")
            self.assertFalse(run_off["ok"])

    def test_tidechart_wave_shape(self):
        tc = load_mod(SYS / "sea-tidechart.py", "sea_tidechart")
        ch = tc.build_chart(busy_hours={10, 14}, now_hour=9.5)
        self.assertTrue(ch["ok"])
        self.assertEqual(len(ch["points"]), 24)
        self.assertGreater(ch["points"][10], ch["points"][3])
        self.assertEqual(ch["busy_count"], 2)

    def test_wallpaper_depth_sidecar(self):
        dp = load_mod(WALL / "sea-wallpaper-depth.py", "sea_wallpaper_depth")
        with tempfile.TemporaryDirectory() as td:
            w = Path(td) / "ocean.png"
            w.write_bytes(b"png")
            st0 = dp.status(w)
            self.assertFalse(st0["has_mask"])
            m = Path(td) / "ocean.mask.png"
            m.write_bytes(b"mask")
            st1 = dp.status(w)
            self.assertTrue(st1["has_mask"])
            self.assertEqual(st1["mask_path"], str(m))

    def test_snap_zones_geometry(self):
        sn = load_mod(SYS / "sea-snap.py", "sea_snap")
        r_left = sn.compute_rect("left", 1920, 1080, 0, 0, [0, 36, 0, 0], gap=10)
        r_right = sn.compute_rect("right", 1920, 1080, 0, 0, [0, 36, 0, 0], gap=10)
        self.assertIsNotNone(r_left)
        self.assertIsNotNone(r_right)
        self.assertLess(r_left[0], r_right[0])
        self.assertGreaterEqual(r_left[1], 46)
        self.assertEqual(r_left[2], r_right[2])

    def test_snippets_expand_and_convert(self):
        sn = load_mod(SYS / "sea-snippets.py", "sea_snippets")
        exp = sn.expand_body("today={date} user={user}")
        self.assertIn("today=20", exp)
        c1 = sn.convert_expr("100 km to mi")
        self.assertTrue(c1 and c1["ok"] and "62.1" in c1["result"])
        c2 = sn.convert_expr("100 usd to myr")
        self.assertTrue(c2 and c2["ok"] and "MYR" in c2["result"])
        c3 = sn.convert_expr("32 f to c")
        self.assertTrue(c3 and c3["ok"] and "0 °C" == c3["result"])

    def test_game_profiles_crud(self):
        gp = load_mod(SYS / "sea-game-profiles.py", "sea_game_profiles")
        with tempfile.TemporaryDirectory() as td:
            gp.CFG = Path(td) / "game-profiles.json"
            gp.save({"elden": {"tier": "ultra", "fan": "max", "fps_cap": 60, "vrr": True}})
            loaded = gp.load()
            self.assertEqual(loaded["elden"]["tier"], "ultra")
            self.assertEqual(loaded["elden"]["fps_cap"], 60)

    def test_focus_reef_state(self):
        fr = load_mod(SYS / "sea-focus-reef.py", "sea_focus_reef")
        with tempfile.TemporaryDirectory() as td:
            fr.CFG_DIR = Path(td)
            fr.STATE = Path(td) / "focus-reef.json"
            fr.SCRIPTS = Path(td)
            st = fr.start(25, "Coding")
            self.assertTrue(st["active"])
            self.assertEqual(st["minutes"], 25)
            st2 = fr.stop()
            self.assertFalse(st2["active"])

    def test_navigator_actions_and_history(self):
        nav = load_mod(SYS / "sea-navigator.py", "sea_navigator")
        with tempfile.TemporaryDirectory() as td:
            nav.CFG_DIR = Path(td)
            nav.HIST_FILE = Path(td) / "navigator-history.json"
            nav.NOTES_FILE = Path(td) / "scratch-notes.md"
            raw = (
                "Switched layout and soundscape.\n"
                '[[sea-action:{"action":"tiling","args":{"recipe":"focus70"}}]]\n'
                '[[sea-action:{"action":"soundscape","args":{"preset":"rainy_study"}}]]\n'
                '[[sea-action:{"action":"exec_arbitrary","args":{"cmd":"rm -rf /"}}]]'
            )
            clean, acts = nav.parse_actions(raw)
            self.assertEqual(clean, "Switched layout and soundscape.")
            self.assertEqual(len(acts), 2)
            self.assertEqual(acts[0]["action"], "tiling")
            self.assertEqual(acts[1]["action"], "soundscape")
            self.assertFalse(nav.run_action({"action": "exec_arbitrary", "args": {}})["ok"])
            res = nav.run_action({"action": "save_note", "args": {"text": "Ship 9.0"}})
            self.assertTrue(res["ok"])
            self.assertIn("Ship 9.0", nav.NOTES_FILE.read_text(encoding="utf-8"))
            nav.save_history([{"role": "user", "text": "hello"}, {"role": "assistant", "text": clean, "actions": acts}])
            loaded = nav.load_history()
            self.assertEqual(len(loaded), 2)
            self.assertEqual(loaded[1]["actions"][0]["action"], "tiling")

    def test_launcher_no_async_loop_and_scrollable_detail(self):
        src = (ROOT / "quickshell/ui/Launcher.qml").read_text(encoding="utf-8")
        # Detail pane must wrap hero + words + desktop actions inside a Flickable above pinned actionBar
        self.assertIn("id: detailFlick", src)
        self.assertIn("id: appActionsCol", src)
        self.assertIn("id: actionBar", src)
        # Async debouncers must be scheduled in _scheduleAsyncForQuery, not inside refresh()
        refresh_body = src.split("function refresh(preserveSel) {", 1)[1].split("onQueryChanged:", 1)[0]
        self.assertNotIn("killDebounce.restart()", refresh_body)
        self.assertNotIn("gameSearchDebounce.restart()", refresh_body)
        self.assertNotIn("ghSearchDebounce.restart()", refresh_body)
        self.assertNotIn("bottleListProc.running = true", refresh_body)


if __name__ == "__main__":
    unittest.main()
