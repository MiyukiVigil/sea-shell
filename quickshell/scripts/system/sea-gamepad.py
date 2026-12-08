#!/usr/bin/env python3
"""sea-gamepad: reads controllers for the shell and prints what happens as JSON lines.

A controller is not input to Wayland, so nothing else tells the shell about one. Devices are read
without a grab until big picture is the thing on screen: then they are grabbed, so Steam's own
Big Picture does not move at the same time. A game still gets the pad, because the shell closes
the devices while one is running (while continuing to poll sysfs for battery & presence).
Nothing here acts on a press: the shell decides what each one means.

Output, one JSON object per line:
  {"t": "pads", "pads": [{"id", "name", "vendor", "product", "family", "bus", "uniq",
                           "battery": {"pct", "status"} or null, "rumble", "leds"}]}
  {"t": "press", "b": "a"}       a b x y l r menu view home up down left right
  {"t": "release", "b": "a"}
  {"t": "state", "id", "axes": {...}, "buttons": [...], "extra": [...]}   (--inspect mode)

Reads commands on stdin:
  pause | resume | grab | ungrab | relay
  rumble <id|*> <strong_pct> <weak_pct> <ms>
  led <id|*> <r> <g> <b>
  led_brightness <id|*> <pct>

Flags:
  --allow-virtual   also read virtual devices, for tests.
  --inspect         stream live button/stick/trigger telemetry for Settings -> Controllers.
"""
import ctypes
import json
import os
import select
import sys
import time

try:
    import evdev
    from evdev import ecodes as ec
    from evdev import ff
except ImportError:
    print(json.dumps({"t": "error", "why": "python-evdev is not installed"}), flush=True)
    sys.exit(0)

CODE_KEY_RECORD = 167
CODE_KEY_MICMUTE = 248
CODE_BTN_LEFT = 272
CODE_BTN_SOUTH = 304
CODE_BTN_EAST = 305
CODE_BTN_C = 306
CODE_BTN_NORTH = 307
CODE_BTN_WEST = 308
CODE_BTN_Z = 309
CODE_BTN_TL = 310
CODE_BTN_TR = 311
CODE_BTN_TL2 = 312
CODE_BTN_TR2 = 313
CODE_BTN_SELECT = 314
CODE_BTN_START = 315
CODE_BTN_MODE = 316
CODE_BTN_THUMBL = 317
CODE_BTN_THUMBR = 318
CODE_BTN_TOUCH = 330
CODE_BTN_DPAD_UP = 544
CODE_BTN_DPAD_DOWN = 545
CODE_BTN_DPAD_LEFT = 546
CODE_BTN_DPAD_RIGHT = 547
CODE_BTN_GRIPL = 548
CODE_BTN_GRIPR = 549
CODE_BTN_GRIPL2 = 550
CODE_BTN_GRIPR2 = 551
CODE_BTN_TRIGGER_HAPPY1 = 704
CODE_BTN_TRIGGER_HAPPY2 = 705
CODE_BTN_TRIGGER_HAPPY3 = 706
CODE_BTN_TRIGGER_HAPPY4 = 707

BUTTONS = {
    CODE_BTN_SOUTH: "a", CODE_BTN_EAST: "b",
    # Evdev names 307 and 308 the other way round from where the letters sit on a pad, which is
    # why these are plain numbers: 307 is the left face button on Xbox pads, triangle on PlayStation.
    CODE_BTN_NORTH: "x", CODE_BTN_WEST: "y",
    CODE_BTN_TL: "l", CODE_BTN_TR: "r",
    CODE_BTN_START: "menu", CODE_BTN_SELECT: "view", CODE_BTN_MODE: "home",
    CODE_BTN_DPAD_UP: "up", CODE_BTN_DPAD_DOWN: "down",
    CODE_BTN_DPAD_LEFT: "left", CODE_BTN_DPAD_RIGHT: "right",
    CODE_BTN_Z: "capture", CODE_KEY_RECORD: "capture",
    CODE_BTN_C: "c",
    CODE_BTN_GRIPL: "gl", CODE_BTN_TRIGGER_HAPPY1: "gl",
    CODE_BTN_GRIPR: "gr", CODE_BTN_TRIGGER_HAPPY2: "gr",
}
PADDLE_ACTIONS = {"qam", "screenshot", "record", "replay", "gamemode", "mic_mute", "vol_up", "vol_down", "bigpicture"}
DEFAULT_PADDLES = {"gl": "a", "gr": "b", "c": "qam"}
CTRL_CFG_PATH = os.path.expanduser("~/.config/sea-shell/controllers.json")
ACTIVE_PADDLES_PATH = os.path.expanduser("~/.config/sea-shell/active-paddles.json")
STICK_ON = 0.65
STICK_OFF = 0.45
REPEAT_FIRST = 0.38
REPEAT_NEXT = 0.11
SCAN_EVERY = 2.0
BATTERY_EVERY = 30.0
INSPECT_MIN_SEC = 0.016
WORD_BITS = ctypes.sizeof(ctypes.c_ulong) * 8


def emit(obj):
    print(json.dumps(obj), flush=True)


def detect_family(vendor, product, name):
    low = (name or "").lower()
    if (vendor == 0x057E and product == 0x2069) or "switch 2" in low or "pro controller 2" in low:
        return "switch2_pro"
    if vendor == 0x057E or any(k in low for k in ("pro controller", "nintendo", "joy-con", "switch")):
        return "switch_pro"
    if vendor == 0x054C or any(k in low for k in ("dualsense", "dualshock", "playstation", "ps5", "ps4")) or low == "wireless controller":
        return "dualsense"
    if vendor == 0x045E or "xbox" in low or "x-box" in low:
        return "xbox_series"
    if vendor == 0x28DE or "steam deck" in low or "valve" in low:
        return "steamdeck"
    return "generic"


def uses_positional_face(family):
    return family in ("dualsense", "switch_pro", "switch2_pro")


def inspect_button_name(code, family):
    if code == CODE_BTN_SOUTH:
        return "south"
    if code == CODE_BTN_EAST:
        return "east"
    if code == CODE_BTN_NORTH:
        return "north" if uses_positional_face(family) else "west"
    if code == CODE_BTN_WEST:
        return "west" if uses_positional_face(family) else "north"
    if code == CODE_BTN_C:
        return "c"
    if code in (CODE_BTN_Z, CODE_KEY_RECORD):
        return "share"
    if code == CODE_BTN_TL:
        return "l"
    if code == CODE_BTN_TR:
        return "r"
    if code == CODE_BTN_TL2:
        return "zl"
    if code == CODE_BTN_TR2:
        return "zr"
    if code == CODE_BTN_SELECT:
        return "view"
    if code == CODE_BTN_START:
        return "menu"
    if code == CODE_BTN_MODE:
        return "home"
    if code == CODE_BTN_THUMBL:
        return "l3"
    if code == CODE_BTN_THUMBR:
        return "r3"
    if code == CODE_BTN_DPAD_UP:
        return "up"
    if code == CODE_BTN_DPAD_DOWN:
        return "down"
    if code == CODE_BTN_DPAD_LEFT:
        return "left"
    if code == CODE_BTN_DPAD_RIGHT:
        return "right"
    if code in (CODE_BTN_GRIPL, CODE_BTN_TRIGGER_HAPPY1):
        return "gl"
    if code in (CODE_BTN_GRIPR, CODE_BTN_TRIGGER_HAPPY2):
        return "gr"
    if code in (CODE_BTN_GRIPL2, CODE_BTN_TRIGGER_HAPPY3):
        return "c" if (family == "switch2_pro" and code == CODE_BTN_TRIGGER_HAPPY3) else "gl2"
    if code in (CODE_BTN_GRIPR2, CODE_BTN_TRIGGER_HAPPY4):
        return "gr2"
    if code == CODE_KEY_MICMUTE:
        return "mute"
    if code in (CODE_BTN_LEFT, CODE_BTN_TOUCH):
        return "touchpad"
    return None


class Pad:
    """Turns one device's raw events into presses. Knows nothing about reading the device."""

    def __init__(self, stick_range=None):
        self.stick_range = stick_range or {}
        self.hat = {"x": 0, "y": 0}
        self.stick = {"x": 0.0, "y": 0.0}
        self.stick_dir = None
        self.hat_dir = None

    def _norm(self, code, value):
        low, high = self.stick_range.get(code, (-32768, 32767))
        if high <= low:
            return 0.0
        v = (value - low) / (high - low) * 2 - 1
        return max(-1.0, min(1.0, v))

    def _norm_trigger(self, code, value):
        low, high = self.stick_range.get(code, (0, 255))
        if high <= low:
            return 0.0
        v = (value - low) / (high - low)
        return max(0.0, min(1.0, v))

    def _stick_direction(self):
        x, y = self.stick["x"], self.stick["y"]
        size = max(abs(x), abs(y))
        if size < (STICK_OFF if self.stick_dir else STICK_ON):
            return None
        if abs(x) >= abs(y):
            return "right" if x > 0 else "left"
        return "down" if y > 0 else "up"

    def _hat_direction(self):
        if self.hat["y"]:
            return "down" if self.hat["y"] > 0 else "up"
        if self.hat["x"]:
            return "right" if self.hat["x"] > 0 else "left"
        return None

    def feed(self, etype, code, value, family="generic"):
        out = []
        if etype == ec.EV_KEY and code in BUTTONS and value in (0, 1):
            bname = BUTTONS[code]
            if family in ("switch_pro", "switch2_pro"):
                # Nintendo: physical A (BTN_EAST) = confirm ("a"), physical B (BTN_SOUTH) = back ("b"),
                # physical X (BTN_NORTH/307) = "x", physical Y (BTN_WEST/308) = "y".
                bname = {"a": "b", "b": "a"}.get(bname, bname)
            out.append((bname, value == 1))
        elif etype == ec.EV_ABS:
            if code in (ec.ABS_HAT0X, ec.ABS_HAT0Y):
                self.hat["x" if code == ec.ABS_HAT0X else "y"] = value
                now = self._hat_direction()
                if now != self.hat_dir:
                    if self.hat_dir:
                        out.append((self.hat_dir, False))
                    if now:
                        out.append((now, True))
                    self.hat_dir = now
            elif code in (ec.ABS_X, ec.ABS_Y):
                self.stick["x" if code == ec.ABS_X else "y"] = self._norm(code, value)
                now = self._stick_direction()
                if now != self.stick_dir:
                    if self.stick_dir:
                        out.append((self.stick_dir, False))
                    if now:
                        out.append((now, True))
                    self.stick_dir = now
        return out


class InspectState:
    def __init__(self, family, has_rx_ry):
        self.family = family
        self.has_rx_ry = has_rx_ry
        self.lx = 0.0
        self.ly = 0.0
        self.rx = 0.0
        self.ry = 0.0
        self.lt = 0.0
        self.rt = 0.0
        self.hx = 0
        self.hy = 0
        self.lt_analog = False
        self.rt_analog = False
        self.buttons = set()
        self.dpad_keys = set()
        self.extra = set()
        self.dirty = True
        self.urgent = True
        self.last_emit = 0.0

    def feed(self, pad, etype, code, value):
        if etype == ec.EV_KEY and value in (0, 1):
            pressed = value == 1
            name = inspect_button_name(code, self.family)
            if name in ("up", "down", "left", "right"):
                (self.dpad_keys.add if pressed else self.dpad_keys.discard)(name)
            elif name:
                (self.buttons.add if pressed else self.buttons.discard)(name)
                if name == "zl" and not self.lt_analog:
                    self.lt = 1.0 if pressed else 0.0
                if name == "zr" and not self.rt_analog:
                    self.rt = 1.0 if pressed else 0.0
            else:
                label = f"BTN_{code}"
                (self.extra.add if pressed else self.extra.discard)(label)
            self.dirty = True
            self.urgent = True
        elif etype == ec.EV_ABS:
            if code == ec.ABS_X:
                self.lx = pad._norm(code, value)
                self.dirty = True
            elif code == ec.ABS_Y:
                self.ly = pad._norm(code, value)
                self.dirty = True
            elif code == ec.ABS_RX:
                self.rx = pad._norm(code, value)
                self.dirty = True
            elif code == ec.ABS_RY:
                self.ry = pad._norm(code, value)
                self.dirty = True
            elif code == ec.ABS_Z:
                if self.has_rx_ry:
                    self.lt_analog = True
                    self.lt = pad._norm_trigger(code, value)
                else:
                    self.rx = pad._norm(code, value)
                self.dirty = True
            elif code == ec.ABS_RZ:
                if self.has_rx_ry:
                    self.rt_analog = True
                    self.rt = pad._norm_trigger(code, value)
                else:
                    self.ry = pad._norm(code, value)
                self.dirty = True
            elif code == ec.ABS_BRAKE:
                self.lt_analog = True
                self.lt = pad._norm_trigger(code, value)
                self.dirty = True
            elif code == ec.ABS_GAS:
                self.rt_analog = True
                self.rt = pad._norm_trigger(code, value)
                self.dirty = True
            elif code == ec.ABS_HAT0X:
                self.hx = max(-1, min(1, value))
                self.dirty = True
                self.urgent = True
            elif code == ec.ABS_HAT0Y:
                self.hy = max(-1, min(1, value))
                self.dirty = True
                self.urgent = True

    def snapshot(self, pad_id):
        dpad = set(self.dpad_keys)
        if self.hy < 0:
            dpad.add("up")
        elif self.hy > 0:
            dpad.add("down")
        if self.hx < 0:
            dpad.add("left")
        elif self.hx > 0:
            dpad.add("right")
        btns = sorted(self.buttons) + sorted(dpad)
        return {
            "t": "state",
            "id": pad_id,
            "axes": {
                "lx": round(self.lx, 3),
                "ly": round(self.ly, 3),
                "rx": round(self.rx, 3),
                "ry": round(self.ry, 3),
                "lt": round(self.lt, 3),
                "rt": round(self.rt, 3),
                "hx": self.hx,
                "hy": self.hy,
            },
            "buttons": btns,
            "extra": sorted(self.extra),
        }


def _read_text(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return ""


def _read_int(path, default=0):
    t = _read_text(path)
    return int(t) if t.isdigit() else default


def _is_writable(path):
    return os.access(path, os.W_OK)


def sysfs_has_bit(cap_text, bit):
    words = cap_text.split()
    idx = bit // WORD_BITS
    if idx >= len(words):
        return False
    try:
        word = int(words[len(words) - 1 - idx], 16)
    except ValueError:
        return False
    return bool((word >> (bit % WORD_BITS)) & 1)


def is_pad(dev, allow_virtual):
    caps = dev.capabilities()
    keys = caps.get(ec.EV_KEY, [])
    axes = [a[0] if isinstance(a, tuple) else a for a in caps.get(ec.EV_ABS, [])]
    if ec.BTN_SOUTH not in keys or not (ec.ABS_X in axes or ec.ABS_HAT0X in axes):
        return False
    if allow_virtual:
        return True
    return "/devices/virtual/" not in sysfs_path(dev.path)


def sysfs_path(dev_path):
    return os.path.realpath("/sys/class/input/" + os.path.basename(dev_path))


def battery_dir(sysfs):
    here = sysfs
    for _ in range(6):
        ps = os.path.join(here, "power_supply")
        if os.path.isdir(ps):
            try:
                for name in sorted(os.listdir(ps)):
                    return os.path.join(ps, name)
            except OSError:
                return None
        here = os.path.dirname(here)
    return None


def discover_leds(sysfs):
    here = sysfs
    led_dirs = []
    for _ in range(6):
        ld = os.path.join(here, "leds")
        if os.path.isdir(ld):
            try:
                led_dirs = [os.path.join(ld, n) for n in sorted(os.listdir(ld))]
            except OSError:
                led_dirs = []
            break
        parent = os.path.dirname(here)
        if parent == here:
            break
        here = parent

    out = []
    rgb_groups = {}
    for d in led_dirs:
        fname = os.path.basename(d)
        mi = os.path.join(d, "multi_intensity")
        br = os.path.join(d, "brightness")
        if os.path.isfile(mi):
            out.append({
                "name": "lightbar",
                "kind": "rgb_multi",
                "dir": d,
                "writable": _is_writable(mi) and _is_writable(br),
            })
            continue
        if fname.endswith(":red"):
            rgb_groups.setdefault(fname[:-4], {})["r"] = d
            continue
        if fname.endswith(":green"):
            rgb_groups.setdefault(fname[:-6], {})["g"] = d
            continue
        if fname.endswith(":blue"):
            rgb_groups.setdefault(fname[:-5], {})["b"] = d
            continue
        if os.path.isfile(br):
            short = fname.rsplit(":", 1)[-1]
            if short.startswith("player") and short != "player1":
                continue
            out.append({
                "name": short,
                "kind": "mono",
                "dir": d,
                "writable": _is_writable(br),
            })

    for prefix in sorted(rgb_groups):
        g = rgb_groups[prefix]
        if "r" in g and "g" in g and "b" in g:
            out.append({
                "name": "lightbar",
                "kind": "rgb_split",
                "r": g["r"], "g": g["g"], "b": g["b"],
                "writable": all(_is_writable(os.path.join(g[k], "brightness")) for k in ("r", "g", "b")),
            })
    return out


def led_to_json(led):
    if led["kind"] == "rgb_multi":
        d = led["dir"]
        mx = max(1, _read_int(os.path.join(d, "max_brightness"), 255))
        br = _read_int(os.path.join(d, "brightness"), 0)
        parts = [int(x) for x in _read_text(os.path.join(d, "multi_intensity")).split() if x.isdigit()]
        rgb = parts[:3] if len(parts) >= 3 else [0, 0, 255]
        return {"name": led["name"], "kind": "rgb", "writable": led["writable"],
                "brightness": min(100, (br * 100) // mx), "color": rgb}
    if led["kind"] == "rgb_split":
        vals = []
        for k in ("r", "g", "b"):
            d = led[k]
            mx = max(1, _read_int(os.path.join(d, "max_brightness"), 255))
            br = _read_int(os.path.join(d, "brightness"), 0)
            vals.append(min(255, (br * 255) // mx))
        return {"name": led["name"], "kind": "rgb", "writable": led["writable"],
                "brightness": min(100, (max(vals) * 100) // 255), "color": vals}
    d = led["dir"]
    mx = max(1, _read_int(os.path.join(d, "max_brightness"), 255))
    br = _read_int(os.path.join(d, "brightness"), 0)
    return {"name": led["name"], "kind": "mono", "writable": led["writable"],
            "brightness": min(100, (br * 100) // mx)}


def set_led_rgb(led, r, g, b):
    try:
        if led["kind"] == "rgb_multi":
            d = led["dir"]
            mx = max(1, _read_int(os.path.join(d, "max_brightness"), 255))
            with open(os.path.join(d, "multi_intensity"), "w") as f:
                f.write(f"{r} {g} {b}\n")
            with open(os.path.join(d, "brightness"), "w") as f:
                f.write(f"{0 if (r == 0 and g == 0 and b == 0) else mx}\n")
            return True
        if led["kind"] == "rgb_split":
            for k, val in (("r", r), ("g", g), ("b", b)):
                d = led[k]
                mx = max(1, _read_int(os.path.join(d, "max_brightness"), 255))
                with open(os.path.join(d, "brightness"), "w") as f:
                    f.write(f"{(val * mx) // 255}\n")
            return True
    except OSError:
        return False
    return False


def set_led_brightness(led, pct):
    pct = max(0, min(100, int(pct)))
    try:
        if led["kind"] in ("rgb_multi", "mono"):
            d = led["dir"]
            mx = max(1, _read_int(os.path.join(d, "max_brightness"), 255))
            with open(os.path.join(d, "brightness"), "w") as f:
                f.write(f"{(pct * mx) // 100}\n")
            return True
        if led["kind"] == "rgb_split":
            for k in ("r", "g", "b"):
                d = led[k]
                mx = max(1, _read_int(os.path.join(d, "max_brightness"), 255))
                with open(os.path.join(d, "brightness"), "w") as f:
                    f.write(f"{(pct * mx) // 100}\n")
            return True
    except OSError:
        return False
    return False


LEVELS = {"Full": 100, "High": 75, "Normal": 50, "Low": 20, "Critical": 5}


def read_battery(path):
    if not path:
        return None
    pct = _read_text(os.path.join(path, "capacity"))
    value = int(pct) if pct.isdigit() else LEVELS.get(_read_text(os.path.join(path, "capacity_level")))
    if value is None:
        return None
    return {"pct": value, "status": _read_text(os.path.join(path, "status")) or "Unknown"}


KNOWN_USB_CONTROLLERS = {
    (0x057E, 0x2069),  # Switch 2 Pro Controller
    (0x057E, 0x2066),  # Joy-Con 2 R
    (0x057E, 0x2067),  # Joy-Con 2 L
    (0x057E, 0x2073),  # Switch 2 GameCube Controller
    (0x057E, 0x2009),  # Switch Pro Controller
    (0x054C, 0x0CE6),  # DualSense
    (0x054C, 0x0DF2),  # DualSense Edge
    (0x045E, 0x0B12),  # Xbox Series USB
    (0x045E, 0x0B20),  # Xbox Elite 2 USB
}

SDL3_NAV_BUTTONS = [
    (0, "a"), (1, "b"), (2, "x"), (3, "y"),
    (4, "view"), (5, "home"), (6, "menu"),
    (9, "l"), (10, "r"),
    (11, "up"), (12, "down"), (13, "left"), (14, "right"),
    (15, "capture"), (16, "gr"), (17, "gl"), (21, "c"),
]

# Nintendo Switch Pro / Switch 2 Pro: A (east/right) = confirm ("a"), B (south/bottom) = back ("b"),
# X (north/top) = "x", Y (west/left) = "y".
SDL3_NAV_BUTTONS_SWITCH = [
    (1, "a"), (0, "b"), (3, "x"), (2, "y"),
    (4, "view"), (5, "home"), (6, "menu"),
    (9, "l"), (10, "r"),
    (11, "up"), (12, "down"), (13, "left"), (14, "right"),
    (15, "capture"), (16, "gr"), (17, "gl"), (21, "c"),
]

SDL3_BUTTON_MAP = [
    (0, "south"), (1, "east"), (2, "west"), (3, "north"),
    (4, "view"), (5, "home"), (6, "menu"),
    (7, "l3"), (8, "r3"), (9, "l"), (10, "r"),
    (11, "up"), (12, "down"), (13, "left"), (14, "right"),
    (15, "share"), (16, "gr"), (17, "gl"), (18, "gr2"), (19, "gl2"),
    (20, "touchpad"), (21, "c"),
]

# Standard Linux evdev mapping mirrored to uinput so Steam, Proton, and native games
# receive full Switch 2 Pro gameplay inputs while sea-shell keeps Home & Capture.
SDL3_UINPUT_BUTTONS = [
    (0, ec.BTN_SOUTH), (1, ec.BTN_EAST), (2, ec.BTN_NORTH), (3, ec.BTN_WEST),
    (4, ec.BTN_SELECT), (6, ec.BTN_START),
    (7, ec.BTN_THUMBL), (8, ec.BTN_THUMBR),
    (9, ec.BTN_TL), (10, ec.BTN_TR),
]


def _make_uinput_pad(name):
    """Create a standard USB XInput-compatible virtual evdev gamepad via /dev/uinput.
    Using 045e:028e (X-Box 360 evdev layout) guarantees Steam, Proton, SDL2/3, Wine,
    and emulators accept it natively without HIDAPI blacklisting."""
    try:
        cap = {
            ec.EV_KEY: [code for _, code in SDL3_UINPUT_BUTTONS],
            ec.EV_ABS: [
                (ec.ABS_X, evdev.AbsInfo(0, -32768, 32767, 16, 128, 0)),
                (ec.ABS_Y, evdev.AbsInfo(0, -32768, 32767, 16, 128, 0)),
                (ec.ABS_RX, evdev.AbsInfo(0, -32768, 32767, 16, 128, 0)),
                (ec.ABS_RY, evdev.AbsInfo(0, -32768, 32767, 16, 128, 0)),
                (ec.ABS_Z, evdev.AbsInfo(0, 0, 255, 0, 0, 0)),
                (ec.ABS_RZ, evdev.AbsInfo(0, 0, 255, 0, 0, 0)),
                (ec.ABS_HAT0X, evdev.AbsInfo(0, -1, 1, 0, 0, 0)),
                (ec.ABS_HAT0Y, evdev.AbsInfo(0, -1, 1, 0, 0, 0)),
            ],
        }
        return evdev.UInput(
            cap,
            name=f"{name} (sea-shell)",
            vendor=0x045E,
            product=0x028E,
            version=0x0110,
            bustype=ec.BUS_USB,
        )
    except OSError:
        return None


class Sdl3Bridge:
    """Optional ctypes bridge to libSDL3.so.0 for HIDAPI controllers without an evdev node
    (such as Nintendo Switch 2 Pro 057e:2069 over USB). Mirrors gameplay input to a virtual
    uinput gamepad so Steam and games work simultaneously without fighting over usbfs."""

    def __init__(self, enable_uinput=True):
        self.lib = None
        self.enable_uinput = enable_uinput
        self.pads = {}  # id -> dict
        try:
            lib = ctypes.CDLL("libSDL3.so.0")
            lib.SDL_SetHint.argtypes = [ctypes.c_char_p, ctypes.c_char_p]
            lib.SDL_SetHint.restype = ctypes.c_bool
            lib.SDL_Init.argtypes = [ctypes.c_uint32]
            lib.SDL_Init.restype = ctypes.c_bool
            lib.SDL_Quit.argtypes = []
            lib.SDL_UpdateGamepads.argtypes = []
            lib.SDL_GetGamepads.argtypes = [ctypes.POINTER(ctypes.c_int)]
            lib.SDL_GetGamepads.restype = ctypes.POINTER(ctypes.c_uint32)
            lib.SDL_free.argtypes = [ctypes.c_void_p]
            lib.SDL_GetGamepadNameForID.argtypes = [ctypes.c_uint32]
            lib.SDL_GetGamepadNameForID.restype = ctypes.c_char_p
            lib.SDL_GetGamepadVendorForID.argtypes = [ctypes.c_uint32]
            lib.SDL_GetGamepadVendorForID.restype = ctypes.c_uint16
            lib.SDL_GetGamepadProductForID.argtypes = [ctypes.c_uint32]
            lib.SDL_GetGamepadProductForID.restype = ctypes.c_uint16
            lib.SDL_OpenGamepad.argtypes = [ctypes.c_uint32]
            lib.SDL_OpenGamepad.restype = ctypes.c_void_p
            lib.SDL_CloseGamepad.argtypes = [ctypes.c_void_p]
            lib.SDL_GetGamepadButton.argtypes = [ctypes.c_void_p, ctypes.c_int]
            lib.SDL_GetGamepadButton.restype = ctypes.c_bool
            lib.SDL_GetGamepadAxis.argtypes = [ctypes.c_void_p, ctypes.c_int]
            lib.SDL_GetGamepadAxis.restype = ctypes.c_int16
            lib.SDL_GetGamepadPowerInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int)]
            lib.SDL_GetGamepadPowerInfo.restype = ctypes.c_int
            lib.SDL_RumbleGamepad.argtypes = [ctypes.c_void_p, ctypes.c_uint16, ctypes.c_uint16, ctypes.c_uint32]
            lib.SDL_RumbleGamepad.restype = ctypes.c_bool
            lib.SDL_SetGamepadLED.argtypes = [ctypes.c_void_p, ctypes.c_uint8, ctypes.c_uint8, ctypes.c_uint8]
            lib.SDL_SetGamepadLED.restype = ctypes.c_bool
            lib.SDL_GetGamepadProperties.argtypes = [ctypes.c_void_p]
            lib.SDL_GetGamepadProperties.restype = ctypes.c_uint32
            lib.SDL_GetBooleanProperty.argtypes = [ctypes.c_uint32, ctypes.c_char_p, ctypes.c_bool]
            lib.SDL_GetBooleanProperty.restype = ctypes.c_bool

            lib.SDL_SetHint(b"SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS", b"1")
            lib.SDL_SetHint(b"SDL_JOYSTICK_HIDAPI", b"1")
            lib.SDL_SetHint(b"SDL_JOYSTICK_HIDAPI_SWITCH2", b"1")
            # SDL_INIT_GAMEPAD (0x2000) | SDL_INIT_JOYSTICK (0x0200)
            if lib.SDL_Init(0x00002200):
                self.lib = lib
        except OSError:
            self.lib = None

    def close(self):
        if not self.lib:
            return
        for p in self.pads.values():
            ui = p.get("uinput")
            if ui is not None:
                try:
                    ui.close()
                except Exception:
                    pass
            try:
                self.lib.SDL_CloseGamepad(p["handle"])
            except Exception:
                pass
        self.pads.clear()
        try:
            self.lib.SDL_Quit()
        except Exception:
            pass
        self.lib = None

    def scan(self, evdev_vid_pids):
        if not self.lib:
            return
        self.lib.SDL_UpdateGamepads()
        cnt = ctypes.c_int(0)
        ptr = self.lib.SDL_GetGamepads(ctypes.byref(cnt))
        live_gids = set()
        if ptr:
            for i in range(cnt.value):
                live_gids.add(int(ptr[i]))
            self.lib.SDL_free(ptr)

        # Drop disconnected SDL3 pads
        for pid in list(self.pads):
            if self.pads[pid]["gid"] not in live_gids:
                ui = self.pads[pid].get("uinput")
                if ui is not None:
                    try:
                        ui.close()
                    except Exception:
                        pass
                self.lib.SDL_CloseGamepad(self.pads[pid]["handle"])
                del self.pads[pid]

        opened_gids = {p["gid"] for p in self.pads.values()}
        for gid in sorted(live_gids):
            if gid in opened_gids:
                continue
            v = int(self.lib.SDL_GetGamepadVendorForID(gid))
            pr = int(self.lib.SDL_GetGamepadProductForID(gid))
            if (v, pr) in evdev_vid_pids:
                continue
            handle = self.lib.SDL_OpenGamepad(gid)
            if not handle:
                continue
            raw_name = self.lib.SDL_GetGamepadNameForID(gid)
            name = raw_name.decode("utf-8", "replace") if raw_name else "Controller"
            family = detect_family(v, pr, name)
            if family == "switch2_pro" and "2" not in name:
                name = "Nintendo Switch 2 Pro Controller"
            pid = f"sdl-{gid}"
            props = self.lib.SDL_GetGamepadProperties(handle)
            has_rumble = bool(props and self.lib.SDL_GetBooleanProperty(props, b"SDL.joystick.cap.rumble", False))
            ui = _make_uinput_pad(name) if self.enable_uinput else None
            self.pads[pid] = {
                "id": pid,
                "gid": gid,
                "handle": handle,
                "name": name,
                "vendor": v,
                "product": pr,
                "family": family,
                "rumble": has_rumble,
                "uinput": ui,
                "ui_btns": {},
                "ui_axes": {},
                "last_state": None,
                "nav_buttons": set(),
                "nav_stick_dir": None,
            }

    def read_battery(self, handle):
        pct = ctypes.c_int(-1)
        st = int(self.lib.SDL_GetGamepadPowerInfo(handle, ctypes.byref(pct)))
        # 1=ON_BATTERY, 2=NO_BATTERY, 3=CHARGING, 4=CHARGED
        if st == 2 or pct.value < 0:
            return None
        status = {1: "Discharging", 3: "Charging", 4: "Full"}.get(st, "Unknown")
        return {"pct": max(0, min(100, int(pct.value))), "status": status}

    def pad_entries(self):
        out = []
        for pid in sorted(self.pads):
            p = self.pads[pid]
            out.append({
                "id": p["id"],
                "name": p["name"],
                "vendor": f"{p['vendor']:04x}",
                "product": f"{p['product']:04x}",
                "family": p["family"],
                "bus": "usb",
                "uniq": "",
                "battery": self.read_battery(p["handle"]),
                "rumble": bool(p.get("rumble", False)),
                "leds": [],
                "busy": "",
            })
        return out

    def poll_states(self):
        if not self.lib or not self.pads:
            return
        self.lib.SDL_UpdateGamepads()
        for pid in sorted(self.pads):
            p = self.pads[pid]
            h = p["handle"]
            lx = round(max(-1.0, min(1.0, self.lib.SDL_GetGamepadAxis(h, 0) / 32767.0)), 3)
            ly = round(max(-1.0, min(1.0, self.lib.SDL_GetGamepadAxis(h, 1) / 32767.0)), 3)
            rx = round(max(-1.0, min(1.0, self.lib.SDL_GetGamepadAxis(h, 2) / 32767.0)), 3)
            ry = round(max(-1.0, min(1.0, self.lib.SDL_GetGamepadAxis(h, 3) / 32767.0)), 3)
            lt = round(max(0.0, min(1.0, self.lib.SDL_GetGamepadAxis(h, 4) / 32767.0)), 3)
            rt = round(max(0.0, min(1.0, self.lib.SDL_GetGamepadAxis(h, 5) / 32767.0)), 3)
            btns = []
            for idx, bname in SDL3_BUTTON_MAP:
                if self.lib.SDL_GetGamepadButton(h, idx):
                    if bname == "share" and p["family"] == "dualsense":
                        btns.append("mute")
                    else:
                        btns.append(bname)
            if lt > 0.5:
                btns.append("zl")
            if rt > 0.5:
                btns.append("zr")
            hx = (-1 if "left" in btns else 0) + (1 if "right" in btns else 0)
            hy = (-1 if "up" in btns else 0) + (1 if "down" in btns else 0)
            snap = {
                "t": "state",
                "id": pid,
                "axes": {"lx": lx, "ly": ly, "rx": rx, "ry": ry, "lt": lt, "rt": rt, "hx": hx, "hy": hy},
                "buttons": sorted(set(btns)),
                "extra": [],
            }
            if snap != p["last_state"]:
                p["last_state"] = snap
                emit(snap)

    def poll_nav(self):
        """Returns list of (button_name, pressed) transitions for Big Picture navigation."""
        if not self.lib or not self.pads:
            return []
        self.lib.SDL_UpdateGamepads()
        events = []
        for pid in sorted(self.pads):
            p = self.pads[pid]
            h = p["handle"]
            now_btns = set()
            nav_map = SDL3_NAV_BUTTONS_SWITCH if p["family"] in ("switch_pro", "switch2_pro") else SDL3_NAV_BUTTONS
            for idx, bname in nav_map:
                if self.lib.SDL_GetGamepadButton(h, idx):
                    now_btns.add(bname)
            prev_btns = p["nav_buttons"]
            for b in sorted(prev_btns - now_btns):
                events.append((b, False))
            for b in sorted(now_btns - prev_btns):
                events.append((b, True))
            p["nav_buttons"] = now_btns

            lx = max(-1.0, min(1.0, self.lib.SDL_GetGamepadAxis(h, 0) / 32767.0))
            ly = max(-1.0, min(1.0, self.lib.SDL_GetGamepadAxis(h, 1) / 32767.0))
            size = max(abs(lx), abs(ly))
            prev_dir = p["nav_stick_dir"]
            thr = STICK_OFF if prev_dir else STICK_ON
            if size < thr:
                now_dir = None
            elif abs(lx) >= abs(ly):
                now_dir = "right" if lx > 0 else "left"
            else:
                now_dir = "down" if ly > 0 else "up"
            if now_dir != prev_dir:
                if prev_dir:
                    events.append((prev_dir, False))
                if now_dir:
                    events.append((now_dir, True))
                p["nav_stick_dir"] = now_dir
        return events

    def sync_uinput(self, forward, paddles=None):
        """Mirror SDL3 gameplay inputs to the virtual uinput pad (when forward=True),
        or cleanly release/zero all virtual inputs (when forward=False, e.g. inside BPM/QAM)."""
        if not self.lib or not self.pads:
            return
        btn_name_to_code = {
            "a": ec.BTN_SOUTH, "b": ec.BTN_EAST, "x": ec.BTN_NORTH, "y": ec.BTN_WEST,
            "l": ec.BTN_TL, "r": ec.BTN_TR, "view": ec.BTN_SELECT, "menu": ec.BTN_START,
            "l3": ec.BTN_THUMBL, "r3": ec.BTN_THUMBR,
        }
        paddle_extra = {}
        if isinstance(paddles, dict):
            for pname, sdl_idx in (("gl", 17), ("gr", 16), ("c", 21)):
                tgt = paddles.get(pname, "")
                if tgt in btn_name_to_code:
                    paddle_extra.setdefault(btn_name_to_code[tgt], []).append(sdl_idx)
        for p in self.pads.values():
            ui = p.get("uinput")
            if ui is None:
                continue
            dirty = False
            if not forward:
                for code, prev in list(p["ui_btns"].items()):
                    if prev:
                        ui.write(ec.EV_KEY, code, 0)
                        p["ui_btns"][code] = 0
                        dirty = True
                for code, prev in list(p["ui_axes"].items()):
                    if prev:
                        ui.write(ec.EV_ABS, code, 0)
                        p["ui_axes"][code] = 0
                        dirty = True
                if dirty:
                    try:
                        ui.syn()
                    except OSError:
                        pass
                continue
            h = p["handle"]
            for idx, code in SDL3_UINPUT_BUTTONS:
                val = 1 if self.lib.SDL_GetGamepadButton(h, idx) else 0
                if not val and code in paddle_extra:
                    for pidx in paddle_extra[code]:
                        if self.lib.SDL_GetGamepadButton(h, pidx):
                            val = 1
                            break
                if p["ui_btns"].get(code) != val:
                    ui.write(ec.EV_KEY, code, val)
                    p["ui_btns"][code] = val
                    dirty = True
            hx = (-1 if self.lib.SDL_GetGamepadButton(h, 13) else 0) + (1 if self.lib.SDL_GetGamepadButton(h, 14) else 0)
            hy = (-1 if self.lib.SDL_GetGamepadButton(h, 11) else 0) + (1 if self.lib.SDL_GetGamepadButton(h, 12) else 0)
            axes = (
                (ec.ABS_X, int(self.lib.SDL_GetGamepadAxis(h, 0))),
                (ec.ABS_Y, int(self.lib.SDL_GetGamepadAxis(h, 1))),
                (ec.ABS_RX, int(self.lib.SDL_GetGamepadAxis(h, 2))),
                (ec.ABS_RY, int(self.lib.SDL_GetGamepadAxis(h, 3))),
                (ec.ABS_Z, max(0, min(255, int(self.lib.SDL_GetGamepadAxis(h, 4) * 255 // 32767)))),
                (ec.ABS_RZ, max(0, min(255, int(self.lib.SDL_GetGamepadAxis(h, 5) * 255 // 32767)))),
                (ec.ABS_HAT0X, hx),
                (ec.ABS_HAT0Y, hy),
            )
            for code, val in axes:
                if p["ui_axes"].get(code) != val:
                    ui.write(ec.EV_ABS, code, val)
                    p["ui_axes"][code] = val
                    dirty = True
            if dirty:
                try:
                    ui.syn()
                except OSError:
                    pass

    def rumble(self, target_id, strong_pct, weak_pct, ms):
        if not self.lib:
            return
        low = int(max(0, min(100, strong_pct)) * 0xFFFF / 100)
        high = int(max(0, min(100, weak_pct)) * 0xFFFF / 100)
        dur = max(40, min(1500, int(ms)))
        fired = False
        for pid, p in self.pads.items():
            if target_id != "*" and pid != target_id:
                continue
            if self.lib.SDL_RumbleGamepad(p["handle"], low, high, dur):
                fired = True
        if fired:
            self.lib.SDL_UpdateGamepads()

    def set_led(self, target_id, r, g, b):
        if not self.lib:
            return
        for pid, p in self.pads.items():
            if target_id != "*" and pid != target_id:
                continue
            self.lib.SDL_SetGamepadLED(p["handle"], r, g, b)


def scan_usb_only_pads(existing_vid_pids):
    usb_root = "/sys/bus/usb/devices"
    try:
        entries = sorted(n for n in os.listdir(usb_root) if ":" not in n and not n.startswith("usb"))
    except OSError:
        return []
    out = []
    for dev_id in entries:
        d = os.path.join(usb_root, dev_id)
        try:
            v = int(_read_text(os.path.join(d, "idVendor")) or "0", 16)
            pr = int(_read_text(os.path.join(d, "idProduct")) or "0", 16)
        except ValueError:
            continue
        if (v, pr) not in KNOWN_USB_CONTROLLERS or (v, pr) in existing_vid_pids:
            continue
        name = _read_text(os.path.join(d, "product")) or "USB Controller"
        serial = _read_text(os.path.join(d, "serial"))
        family = detect_family(v, pr, name)
        busy = ""
        try:
            for sub in os.listdir(d):
                if not sub.startswith(dev_id + ":"):
                    continue
                drv_link = os.path.join(d, sub, "driver")
                if os.path.islink(drv_link) and os.path.basename(os.readlink(drv_link)) == "usbfs":
                    busy = "usbfs"
                    break
        except OSError:
            pass
        out.append({
            "id": f"usb-{dev_id}",
            "name": name,
            "vendor": f"{v:04x}",
            "product": f"{pr:04x}",
            "family": family,
            "bus": "usb",
            "uniq": serial,
            "battery": None,
            "rumble": False,
            "leds": [],
            "busy": busy,
        })
    return out


def _steam_running():
    """Fast /proc check for a running Steam client (no subprocess fork on 2s scans)."""
    try:
        for entry in os.listdir("/proc"):
            if not entry.isdigit():
                continue
            try:
                with open(f"/proc/{entry}/comm") as f:
                    if f.read().strip() == "steam":
                        return True
            except OSError:
                continue
    except OSError:
        pass
    return False


def scan_sysfs_pads(allow_virtual):
    try:
        names = sorted(n for n in os.listdir("/sys/class/input") if n.startswith("event"))
    except OSError:
        return []
    pads = []
    for pad_id in names:
        sysfs = os.path.realpath("/sys/class/input/" + pad_id)
        if not allow_virtual and "/devices/virtual/" in sysfs:
            continue
        dev_dir = os.path.join(sysfs, "device")
        keys = _read_text(os.path.join(dev_dir, "capabilities/key"))
        if not sysfs_has_bit(keys, CODE_BTN_SOUTH):
            continue
        axes = _read_text(os.path.join(dev_dir, "capabilities/abs"))
        if not (sysfs_has_bit(axes, ec.ABS_X) or sysfs_has_bit(axes, ec.ABS_HAT0X)):
            continue
        name = _read_text(os.path.join(dev_dir, "name"))
        try:
            vendor = int(_read_text(os.path.join(dev_dir, "id/vendor")) or "0", 16)
            product = int(_read_text(os.path.join(dev_dir, "id/product")) or "0", 16)
            bustype = int(_read_text(os.path.join(dev_dir, "id/bustype")) or "0", 16)
        except ValueError:
            vendor = product = bustype = 0
        uniq = _read_text(os.path.join(dev_dir, "uniq"))
        bus = {3: "usb", 5: "bluetooth"}.get(bustype, "other")
        family = detect_family(vendor, product, name)
        bat = battery_dir(sysfs)
        leds = discover_leds(sysfs)
        ff_cap = _read_text(os.path.join(dev_dir, "capabilities/ff"))
        rumble = sysfs_has_bit(ff_cap, ec.FF_RUMBLE)
        pads.append({
            "id": pad_id,
            "name": name,
            "vendor": f"{vendor:04x}",
            "product": f"{product:04x}",
            "family": family,
            "bus": bus,
            "uniq": uniq,
            "battery": read_battery(bat),
            "rumble": rumble,
            "leds": [led_to_json(l) for l in leds],
        })
    return pads


class Reader:
    def __init__(self, allow_virtual, inspect=False):
        self.allow_virtual = allow_virtual
        self.inspect = inspect           # true when launched with --inspect (standalone tester)
        self.inspect_live = inspect      # true during --inspect OR dynamic 'inspect on' inside BPM
        self.devices = {}       # fd -> dict
        self.seen = set()
        self.paused = False
        self.exclusive = False
        self.game_mode = False
        self.relay = False
        self.virtual = {}
        self.held = None
        self.last_pads = None
        self.sdl3 = Sdl3Bridge(enable_uinput=False) if inspect else None
        self.paddles = dict(DEFAULT_PADDLES)
        self._paddles_mtime = -1.0
        self._reload_paddles()

    def _reload_paddles(self):
        try:
            mt1 = os.path.getmtime(CTRL_CFG_PATH) if os.path.exists(CTRL_CFG_PATH) else -1.0
            mt2 = os.path.getmtime(ACTIVE_PADDLES_PATH) if os.path.exists(ACTIVE_PADDLES_PATH) else -1.0
            key = (mt1, mt2)
            if key == self._paddles_mtime:
                return
            self._paddles_mtime = key
            merged = dict(DEFAULT_PADDLES)
            if mt1 >= 0:
                try:
                    with open(CTRL_CFG_PATH) as f:
                        data = json.load(f)
                    p = data.get("paddles")
                    if isinstance(p, dict):
                        for k in ("gl", "gr", "c"):
                            if isinstance(p.get(k), str) and p[k]:
                                merged[k] = p[k]
                except (OSError, ValueError):
                    pass
            if mt2 >= 0:
                try:
                    with open(ACTIVE_PADDLES_PATH) as f:
                        ap = json.load(f)
                    if isinstance(ap, dict):
                        for k in ("gl", "gr", "c"):
                            if isinstance(ap.get(k), str) and ap[k] and ap[k] != "inherit":
                                merged[k] = ap[k]
                except (OSError, ValueError):
                    pass
            self.paddles = merged
        except OSError:
            pass

    def scan(self):
        self._reload_paddles()
        if self.paused:
            self.report()
            return
        try:
            paths = {"/dev/input/" + n for n in os.listdir("/dev/input") if n.startswith("event")}
        except OSError:
            return
        self.seen &= paths
        for path in sorted(paths - self.seen):
            self.seen.add(path)
            try:
                dev = evdev.InputDevice(path)
            except OSError:
                continue
            try:
                ok = is_pad(dev, self.allow_virtual)
            except OSError:
                ok = False
            if not ok:
                dev.close()
                continue
            caps = dev.capabilities()
            ranges = {}
            has_rx_ry = False
            for code, info in caps.get(ec.EV_ABS, []):
                if code in (ec.ABS_RX, ec.ABS_RY):
                    has_rx_ry = True
                ranges[code] = (info.min, info.max)
            sysfs = sysfs_path(path)
            pad_id = os.path.basename(path)
            vendor = dev.info.vendor
            product = dev.info.product
            family = detect_family(vendor, product, dev.name)
            bus = {3: "usb", 5: "bluetooth"}.get(dev.info.bustype, "other")
            uniq = getattr(dev, "uniq", "") or _read_text(os.path.join(sysfs, "device/uniq"))
            ff_codes = caps.get(ec.EV_FF, [])
            rumble = (ec.FF_RUMBLE in ff_codes) and _is_writable(path)
            pad = Pad(ranges)
            insp = InspectState(family, has_rx_ry)
            if self.inspect:
                for code, _info in caps.get(ec.EV_ABS, []):
                    try:
                        insp.feed(pad, ec.EV_ABS, code, dev.absinfo(code).value)
                    except OSError:
                        pass
                try:
                    for code in dev.active_keys():
                        insp.feed(pad, ec.EV_KEY, code, 1)
                except OSError:
                    pass
                insp.dirty = True
                insp.urgent = True

            self.devices[dev.fd] = {
                "dev": dev,
                "id": pad_id,
                "name": dev.name,
                "vendor": vendor,
                "product": product,
                "family": family,
                "bus": bus,
                "uniq": uniq,
                "pad": pad,
                "bat": battery_dir(sysfs),
                "leds": discover_leds(sysfs),
                "rumble": rumble,
                "inspect": insp,
                "ff_active": [],
            }
            if not self.inspect and self.exclusive:
                self._grab(dev, True)
            if not self.inspect and self.relay:
                self._open_virtual(dev)
        if not self.inspect and self.exclusive:
            for slot in self.devices.values():
                self._grab(slot["dev"], True)
        self._sync_sdl3()
        if self.sdl3:
            ev_vp = {(s["vendor"], s["product"]) for s in self.devices.values()}
            self.sdl3.scan(ev_vp)
        self.report()
        if self.inspect:
            self.flush_inspect(True)
            if self.sdl3:
                self.sdl3.poll_states()

    def report(self):
        if self.paused:
            pads = scan_sysfs_pads(self.allow_virtual)
        else:
            pads = []
            for slot in sorted(self.devices.values(), key=lambda s: s["id"]):
                pads.append({
                    "id": slot["id"],
                    "name": slot["name"],
                    "vendor": f"{slot['vendor']:04x}",
                    "product": f"{slot['product']:04x}",
                    "family": slot["family"],
                    "bus": slot["bus"],
                    "uniq": slot["uniq"],
                    "battery": read_battery(slot["bat"]),
                    "rumble": slot["rumble"],
                    "leds": [led_to_json(l) for l in slot["leds"]],
                    "busy": "",
                })
        if self.sdl3:
            pads.extend(self.sdl3.pad_entries())
        seen_vp = set()
        for p in pads:
            try:
                seen_vp.add((int(p["vendor"], 16), int(p["product"], 16)))
            except (KeyError, ValueError):
                pass
        pads.extend(scan_usb_only_pads(seen_vp))
        pads.sort(key=lambda p: p["id"])
        if pads != self.last_pads:
            self.last_pads = pads
            emit({"t": "pads", "pads": pads})

    def drop(self, fd):
        slot = self.devices.pop(fd, None)
        if slot:
            self.seen.discard(slot["dev"].path)
            try:
                slot["dev"].close()
            except OSError:
                pass
        self.release_held()
        self.report()

    def release_held(self):
        if self.held:
            emit({"t": "release", "b": self.held[0]})
            self.held = None

    def _grab(self, dev, on):
        try:
            dev.grab() if on else dev.ungrab()
        except OSError:
            pass

    def set_exclusive(self, on):
        if self.inspect or on == self.exclusive:
            return
        self.exclusive = on
        for slot in self.devices.values():
            self._grab(slot["dev"], on)

    def _open_virtual(self, dev):
        if dev.fd in self.virtual:
            return
        try:
            self.virtual[dev.fd] = evdev.UInput.from_device(dev, name=dev.name)
        except OSError:
            pass

    def _close_virtual(self):
        for ui in self.virtual.values():
            try:
                ui.close()
            except OSError:
                pass
        self.virtual.clear()

    def rumble_pad(self, target_id, strong_pct, weak_pct, ms):
        strong = int(max(0, min(100, strong_pct)) * 0xFFFF / 100)
        weak = int(max(0, min(100, weak_pct)) * 0xFFFF / 100)
        length = max(40, min(1500, int(ms)))
        rumble = ff.Rumble(strong_magnitude=strong, weak_magnitude=weak)
        effect = ff.Effect(
            ec.FF_RUMBLE, -1, 0,
            ff.Trigger(0, 0),
            ff.Replay(length, 0),
            ff.EffectType(ff_rumble_effect=rumble),
        )
        expires = time.monotonic() + (length + 120) / 1000.0
        for slot in self.devices.values():
            if target_id != "*" and slot["id"] != target_id:
                continue
            if not slot["rumble"]:
                continue
            try:
                eid = slot["dev"].upload_effect(effect)
                slot["dev"].write(ec.EV_FF, eid, 1)
                slot["ff_active"].append((expires, eid))
            except OSError:
                pass

    def prune_ff(self, now):
        for slot in self.devices.values():
            keep = []
            for exp, eid in slot["ff_active"]:
                if exp <= now:
                    try:
                        slot["dev"].erase_effect(eid)
                    except OSError:
                        pass
                else:
                    keep.append((exp, eid))
            slot["ff_active"] = keep

    def apply_word(self, line):
        parts = line.split()
        if not parts:
            return
        cmd = parts[0]
        if cmd == "pause":
            self.relay = False
            self.game_mode = False
            self._close_virtual()
            self.exclusive = False
            self.set_paused(True)
            self._sync_sdl3()
            return
        if cmd in ("resume", "grab", "ungrab", "relay", "game"):
            self.set_paused(False)
            self.game_mode = (cmd == "game")
            if cmd != "relay":
                self.relay = False
                self._close_virtual()
            self.set_exclusive(cmd in ("grab", "relay"))
            if cmd == "relay" and not self.inspect:
                self.relay = True
                for slot in self.devices.values():
                    self._grab(slot["dev"], True)
                    self._open_virtual(slot["dev"])
            self._sync_sdl3()
            if self.sdl3:
                self.sdl3.sync_uinput(not self.exclusive and not self.inspect_live, self.paddles)
            return
        if cmd == "inspect":
            on = len(parts) > 1 and parts[1] in ("on", "1", "true")
            self.inspect_live = on or self.inspect
            if self.inspect_live:
                self.release_held()
                for slot in self.devices.values():
                    slot["inspect"].dirty = True
                    slot["inspect"].urgent = True
                self.flush_inspect(True)
                if self.sdl3:
                    for p in self.sdl3.pads.values():
                        p["last_state"] = None
                    self.sdl3.poll_states()
            return
        if cmd == "rumble":
            target = parts[1] if len(parts) > 1 else "*"
            strong = int(parts[2]) if len(parts) > 2 and parts[2].isdigit() else 65
            weak = int(parts[3]) if len(parts) > 3 and parts[3].isdigit() else 65
            ms = int(parts[4]) if len(parts) > 4 and parts[4].isdigit() else 240
            self.rumble_pad(target, strong, weak, ms)
            if self.sdl3:
                self.sdl3.rumble(target, strong, weak, ms)
            return
        if cmd == "led" and len(parts) >= 5:
            target = parts[1]
            try:
                r, g, b = [max(0, min(255, int(x))) for x in parts[2:5]]
            except ValueError:
                return
            changed = False
            for slot in self.devices.values():
                if target != "*" and slot["id"] != target:
                    continue
                for led in slot["leds"]:
                    if set_led_rgb(led, r, g, b):
                        changed = True
            if self.sdl3:
                self.sdl3.set_led(target, r, g, b)
            if changed:
                self.last_pads = None
                self.report()
            return
        if cmd == "led_brightness" and len(parts) >= 3:
            target = parts[1]
            try:
                pct = int(parts[2])
            except ValueError:
                return
            changed = False
            for slot in self.devices.values():
                if target != "*" and slot["id"] != target:
                    continue
                for led in slot["leds"]:
                    if set_led_brightness(led, pct):
                        changed = True
            if changed:
                self.last_pads = None
                self.report()

    def _sync_sdl3(self):
        """Keep SDL3 HIDAPI open whenever not paused (ungrab/grab/game/relay) so USB-only
        controllers like Switch 2 Pro stay owned by sea-shell AND bridge gameplay to Steam/games
        via a virtual uinput gamepad without Steam ever stealing usbfs."""
        if self.inspect:
            return
        want = not self.paused
        if want and self.sdl3 is None:
            self.sdl3 = Sdl3Bridge(enable_uinput=True)
            ev_vp = {(s["vendor"], s["product"]) for s in self.devices.values()}
            self.sdl3.scan(ev_vp)
            self.last_pads = None
            self.report()
        elif not want and self.sdl3 is not None:
            self.sdl3.close()
            self.sdl3 = None
            self.release_held()
            self.last_pads = None
            self.report()

    def set_paused(self, paused):
        if self.inspect or paused == self.paused:
            return
        self.paused = paused
        if paused:
            self.release_held()
            if self.sdl3 is not None:
                self.sdl3.close()
                self.sdl3 = None
            for slot in self.devices.values():
                try:
                    slot["dev"].close()
                except OSError:
                    pass
            self.devices.clear()
            self.seen.clear()
            self.last_pads = None
            self.report()
        else:
            self.scan()

    def handle(self, name, pressed):
        if name in ("gl", "gr", "c"):
            target = self.paddles.get(name, DEFAULT_PADDLES.get(name, "none"))
            if not target or target == "none":
                return
            if target in PADDLE_ACTIONS:
                if pressed:
                    emit({"t": "action", "a": target, "src": name})
                return
            name = target
        emit({"t": "press" if pressed else "release", "b": name})
        if name in ("up", "down", "left", "right"):
            if pressed:
                self.held = (name, time.monotonic() + REPEAT_FIRST)
            elif self.held and self.held[0] == name:
                self.held = None

    def flush_inspect(self, force=False):
        now = time.monotonic()
        for slot in self.devices.values():
            insp = slot["inspect"]
            if not insp.dirty:
                continue
            if force or insp.urgent or (now - insp.last_emit) >= INSPECT_MIN_SEC:
                emit(insp.snapshot(slot["id"]))
                insp.dirty = False
                insp.urgent = False
                insp.last_emit = now

    def read_fd(self, fd):
        slot = self.devices[fd]
        dev = slot["dev"]
        try:
            for event in dev.read():
                if self.inspect_live:
                    slot["inspect"].feed(slot["pad"], event.type, event.code, event.value)
                    if not self.inspect:
                        # In BPM native tester, still forward 'b' press/release so "Hold B to exit" works.
                        for name, pressed in slot["pad"].feed(event.type, event.code, event.value, slot["family"]):
                            if name == "b":
                                emit({"t": "press" if pressed else "release", "b": "b"})
                    continue
                if self.relay:
                    if event.type == ec.EV_KEY and event.code == ec.BTN_MODE and event.value in (0, 1):
                        self.handle("home", event.value == 1)
                        continue
                    ui = self.virtual.get(fd)
                    if ui:
                        ui.write_event(event)
                    continue
                for name, pressed in slot["pad"].feed(event.type, event.code, event.value, slot["family"]):
                    if self.game_mode and name not in ("home", "capture", "gl", "gr", "c"):
                        continue
                    self.handle(name, pressed)
            if self.inspect_live:
                self.flush_inspect(False)
        except BlockingIOError:
            pass
        except OSError:
            ui = self.virtual.pop(fd, None)
            if ui:
                try:
                    ui.close()
                except OSError:
                    pass
            self.drop(fd)

    def run(self):
        self.scan()
        next_scan = time.monotonic() + SCAN_EVERY
        next_battery = time.monotonic() + BATTERY_EVERY
        while True:
            now = time.monotonic()
            wait = next_scan - now
            if self.held:
                wait = min(wait, self.held[1] - now)
            if (self.inspect_live and any(s["inspect"].dirty for s in self.devices.values())) or (self.sdl3 and self.sdl3.pads):
                wait = min(wait, 0.008 if (self.sdl3 and self.sdl3.pads and not self.exclusive and not self.inspect_live) else INSPECT_MIN_SEC)
            if any(s["ff_active"] for s in self.devices.values()):
                wait = min(wait, 0.1)
            watch = list(self.devices) + [sys.stdin.fileno()]
            ready, _, _ = select.select(watch, [], [], max(0, wait))
            for fd in ready:
                if fd == sys.stdin.fileno():
                    line = sys.stdin.readline()
                    if not line:
                        if self.sdl3:
                            self.sdl3.close()
                        return
                    self.apply_word(line.strip())
                elif fd in self.devices:
                    self.read_fd(fd)
            now = time.monotonic()
            self.prune_ff(now)
            if self.inspect_live:
                self.flush_inspect(False)
                if self.sdl3:
                    self.sdl3.sync_uinput(False)
                    self.sdl3.poll_states()
                    if not self.inspect:
                        for bname, pressed in self.sdl3.poll_nav():
                            if bname == "b":
                                emit({"t": "press" if pressed else "release", "b": "b"})
            elif self.sdl3:
                nav_events = self.sdl3.poll_nav()
                self.sdl3.sync_uinput(not self.exclusive, self.paddles)
                for bname, pressed in nav_events:
                    if self.game_mode and bname not in ("home", "capture", "gl", "gr", "c"):
                        continue
                    self.handle(bname, pressed)
            if not self.inspect_live and self.held and now >= self.held[1]:
                emit({"t": "press", "b": self.held[0]})
                self.held = (self.held[0], now + REPEAT_NEXT)
            if now >= next_scan:
                next_scan = now + SCAN_EVERY
                self.scan()
            if now >= next_battery:
                next_battery = now + BATTERY_EVERY
                self.report()


def main():
    try:
        Reader("--allow-virtual" in sys.argv, "--inspect" in sys.argv).run()
    except (BrokenPipeError, KeyboardInterrupt):
        pass


if __name__ == "__main__":
    main()
