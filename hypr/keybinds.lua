-- sea-shell — Hyprland keybinds (Lua config, Hyprland 0.55+)
-- Migrated from keybinds.conf. Uses tools you already have: kitty · fish · wpctl · brightnessctl.
-- For screenshots install: grim slurp  ·  for clipboard: cliphist wl-clipboard.
-- NB: every bind carries a `description` so the cheat-sheet (SUPER+K) shows real names
--     AND `hyprctl binds` / the rebinder can read them. Keep descriptions comma-free.
--
-- This file is dofile()'d from hyprland.lua; `hl` is the global Hyprland config API.

local mod       = "SUPER"
local term      = "kitty"
local menu      = "qs -c sea-shell ipc call launcher toggle"   -- resident launcher (instant)
local browser   = "xdg-open https://"
local settings  = "qs -c sea-shell ipc call shell toggleSettings"   -- resident in the bar process
local wallpick  = "~/.config/quickshell/sea-shell/sea-toggle.sh wallpaper"
local powermenu = "~/.config/quickshell/sea-shell/sea-toggle.sh power"
local keybinds  = "~/.config/quickshell/sea-shell/sea-toggle.sh keybinds"
local shotmenu  = "~/.config/quickshell/sea-shell/sea-toggle.sh screenshot"

-- ---------------- apps ----------------
hl.bind(mod .. " + Return",    hl.dsp.exec_cmd(term),                                          { description = "Terminal" })
hl.bind(mod .. " + T",         hl.dsp.exec_cmd(term),                                          { description = "Terminal" })
hl.bind(mod .. " + Q",         hl.dsp.window.close(),                                          { description = "Close window" })
hl.bind("CTRL + Space",        hl.dsp.exec_cmd(menu),                                          { description = "App launcher" })
hl.bind(mod .. " + Space",     hl.dsp.exec_cmd(menu),                                          { description = "App launcher" })
hl.bind(mod .. " + E",         hl.dsp.exec_cmd("sh -c '\"$HOME/.config/quickshell/sea-shell/sea-files-launch.sh\" --new-window \"$HOME\"'"), { description = "File manager (Files)" })
hl.bind(mod .. " + B",         hl.dsp.exec_cmd(browser),                                       { description = "Browser" })
hl.bind(mod .. " + A",         hl.dsp.exec_cmd(browser),                                       { description = "Browser" })
hl.bind(mod .. " + S",         hl.dsp.exec_cmd(settings),                                      { description = "Control center" })
hl.bind(mod .. " + SHIFT + W", hl.dsp.exec_cmd(wallpick),                                      { description = "Wallpaper picker" })
-- Routed through the shell rather than straight at the script so the switch gets a dip-to-black
-- transition. A video wallpaper has no backend transition — the shell draws the fade over the
-- swap instead. Falls back to the bare script if the bar isn't running.
hl.bind(mod .. " + N",         hl.dsp.exec_cmd("qs -c sea-shell ipc call wallpaper next 2>/dev/null || ~/.config/quickshell/sea-shell/sea-wallpaper-cycle.sh next"), { description = "Next wallpaper" })
hl.bind(mod .. " + SHIFT + N", hl.dsp.exec_cmd("qs -c sea-shell ipc call wallpaper prev 2>/dev/null || ~/.config/quickshell/sea-shell/sea-wallpaper-cycle.sh prev"), { description = "Previous wallpaper" })
hl.bind(mod .. " + SHIFT + D", hl.dsp.exec_cmd("~/.config/quickshell/sea-shell/sea-toggle-theme.sh"),        { description = "Toggle light/dark" })
hl.bind(mod .. " + K",         hl.dsp.exec_cmd(keybinds),                                      { description = "Keybind cheat-sheet" })
hl.bind(mod .. " + Escape",    hl.dsp.exec_cmd(powermenu),                                     { description = "Power menu" })
hl.bind(mod .. " + ALT + L",   hl.dsp.exec_cmd("~/.config/quickshell/sea-shell/sea-lock.sh"),  { description = "Lock screen" })
hl.bind(mod .. " + SHIFT + R", hl.dsp.exec_cmd("hyprctl reload"),                              { description = "Reload Hyprland" })
hl.bind(mod .. " + SHIFT + B", hl.dsp.exec_cmd("sh ~/.config/quickshell/sea-shell/sea-bar-supervisor.sh --restart"), { description = "Restart bar" })
hl.bind(mod .. " + SHIFT + C", hl.dsp.exec_cmd("sh ~/.config/quickshell/sea-shell/sea-colorpick.sh"), { description = "Pick a colour" })

-- ---------------- window switcher (alt-tab) ----------------
-- hold ALT, press Tab to cycle a visual switcher, or ` among this app; release ALT to focus. Escape cancels.
-- The release binds must stay transparent: Hyprland otherwise drops a release bind when another
-- key (Tab) went down in between, so it never fires. Left Alt goes by keycode because its name
-- does not match on release. The SHIFT forms cover Shift having gone down before Alt.
hl.bind("ALT + Tab",         hl.dsp.global("sea-shell:switcher-next"), { description = "Window switcher" })
hl.bind("ALT + SHIFT + Tab", hl.dsp.global("sea-shell:switcher-prev"), { description = "Window switcher (back)" })
hl.bind("ALT + grave",       hl.dsp.global("sea-shell:switcher-app"),  { description = "Window switcher (this app)" })
hl.bind("ALT + Escape",      hl.dsp.global("sea-shell:switcher-cancel"))
for _, key in ipairs({ "ALT + code:64", "ALT + SHIFT + Alt_L", "ALT + Alt_R", "ALT + SHIFT + Alt_R" }) do
    hl.bind(key, hl.dsp.global("sea-shell:switcher-commit"), { release = true, transparent = true, non_consuming = true })
end

-- ---------------- app menu ----------------
-- Super+/ is the default path: command-search HUD (one-shot menu read, no bar takeover).
-- Super+M / Super+Shift+M only matter when "Show global menu in the bar" is enabled —
-- most apps (Electron, terminals, games) export no menu strip.
hl.bind(mod .. " + M",         hl.dsp.exec_cmd("qs -c sea-shell ipc call menu open"),   { description = "Global menu (bar strip, if enabled)" })
hl.bind(mod .. " + SHIFT + M", hl.dsp.exec_cmd("qs -c sea-shell ipc call menu search"), { description = "Search bar global menu (if enabled)" })

-- ---------------- window management ----------------
hl.bind(mod .. " + F",         hl.dsp.window.fullscreen({ mode = "maximized",  action = "toggle" }), { description = "Maximize" })
hl.bind(mod .. " + SHIFT + F", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }), { description = "True fullscreen" })
hl.bind(mod .. " + P",         hl.dsp.window.float({ action = "toggle" }),                            { description = "Toggle floating" })
hl.bind(mod .. " + C",         hl.dsp.window.center(),                                                { description = "Center window" })

-- focus (vim keys + arrows). No SUPER+K here: that is the cheat-sheet, and Hyprland fires
-- EVERY bind on a combo, so focus-up and the cheat-sheet both ran. Use SUPER+Up instead.
hl.bind(mod .. " + H",     hl.dsp.focus({ direction = "l" }), { description = "Focus left" })
hl.bind(mod .. " + L",     hl.dsp.focus({ direction = "r" }), { description = "Focus right" })
hl.bind(mod .. " + J",     hl.dsp.focus({ direction = "d" }), { description = "Focus down" })
hl.bind(mod .. " + left",  hl.dsp.focus({ direction = "l" }), { description = "Focus left" })
hl.bind(mod .. " + right", hl.dsp.focus({ direction = "r" }), { description = "Focus right" })
hl.bind(mod .. " + up",    hl.dsp.focus({ direction = "u" }), { description = "Focus up" })
hl.bind(mod .. " + down",  hl.dsp.focus({ direction = "d" }), { description = "Focus down" })

-- move windows
hl.bind(mod .. " + SHIFT + H", hl.dsp.window.move({ direction = "l" }), { description = "Move window left" })
hl.bind(mod .. " + SHIFT + L", hl.dsp.window.move({ direction = "r" }), { description = "Move window right" })
hl.bind(mod .. " + SHIFT + K", hl.dsp.window.move({ direction = "u" }), { description = "Move window up" })
hl.bind(mod .. " + SHIFT + J", hl.dsp.window.move({ direction = "d" }), { description = "Move window down" })

-- resize (repeatable)
hl.bind(mod .. " + CTRL + H", hl.dsp.window.resize({ x = -40, y = 0, relative = true }), { repeating = true, description = "Shrink width" })
hl.bind(mod .. " + CTRL + L", hl.dsp.window.resize({ x = 40,  y = 0, relative = true }), { repeating = true, description = "Grow width" })
hl.bind(mod .. " + CTRL + K", hl.dsp.window.resize({ x = 0, y = -40, relative = true }), { repeating = true, description = "Shrink height" })
hl.bind(mod .. " + CTRL + J", hl.dsp.window.resize({ x = 0, y = 40,  relative = true }), { repeating = true, description = "Grow height" })

-- ---------------- workspaces (1–10) ----------------
for i = 1, 10 do
    local key = tostring(i % 10)   -- 10 -> "0"
    hl.bind(mod .. " + " .. key,           hl.dsp.focus({ workspace = i }),       { description = "Workspace " .. i })
    hl.bind(mod .. " + SHIFT + " .. key,   hl.dsp.window.move({ workspace = i }), { description = "Send to workspace " .. i })
end

-- cycle workspaces with the scroll wheel over the desktop
hl.bind(mod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }), { description = "Next workspace" })
hl.bind(mod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }), { description = "Previous workspace" })

-- special / scratchpad
hl.bind(mod .. " + grave",         hl.dsp.workspace.toggle_special("scratch"),                 { description = "Scratchpad" })
hl.bind(mod .. " + SHIFT + grave", hl.dsp.window.move({ workspace = "special:scratch" }),      { description = "Send to scratchpad" })

-- ---------------- move/resize with the mouse ----------------
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true, description = "Move window (mouse)" })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "Resize window (mouse)" })

-- ---------------- media & hardware keys ----------------
hl.bind("XF86AudioRaiseVolume",   hl.dsp.exec_cmd("wpctl set-volume -l 1.4 @DEFAULT_AUDIO_SINK@ 5%+"), { repeating = true, locked = true, description = "Volume up" })
hl.bind("XF86AudioLowerVolume",   hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),        { repeating = true, locked = true, description = "Volume down" })
hl.bind("XF86AudioMute",          hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),       { locked = true, description = "Mute" })
hl.bind("XF86AudioMicMute",       hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),     { locked = true, description = "Mic mute" })
hl.bind("XF86MonBrightnessUp",    hl.dsp.exec_cmd("brightnessctl set 5%+"),                            { repeating = true, locked = true, description = "Brightness up" })
hl.bind("XF86MonBrightnessDown",  hl.dsp.exec_cmd("brightnessctl set 5%-"),                            { repeating = true, locked = true, description = "Brightness down" })
hl.bind("XF86AudioPlay",          hl.dsp.exec_cmd("playerctl play-pause"),                             { locked = true, description = "Play / pause" })
hl.bind("XF86AudioPause",         hl.dsp.exec_cmd("playerctl play-pause"),                             { locked = true, description = "Play / pause" })
hl.bind("XF86AudioNext",          hl.dsp.exec_cmd("playerctl next"),                                   { locked = true, description = "Next track" })
hl.bind("XF86AudioPrev",          hl.dsp.exec_cmd("playerctl previous"),                               { locked = true, description = "Previous track" })

-- ---------------- laptop lid switch ----------------
-- lid CLOSE is intentionally not bound (clamshell — logind is set to ignore the lid).
-- hl.bind("switch:on:Lid Switch", hl.dsp.exec_cmd("loginctl lock-session && systemctl suspend"), { locked = true })
hl.bind("switch:off:Lid Switch", hl.dsp.dpms({ action = "on" }), { locked = true })

-- ---------------- screenshots (needs grim + slurp + wl-clipboard) ----------------
hl.bind("Print",              hl.dsp.exec_cmd(shotmenu), { description = "Screenshot menu" })
hl.bind(mod .. " + Print",    hl.dsp.exec_cmd([[pgrep -x slurp >/dev/null || { quickshell -c sea-shell ipc call shell pin; grim -g "$(slurp)" /tmp/sea-capture.png && quickshell -p ~/.config/quickshell/sea-shell/screenshot-editor.qml; }]]), { description = "Screenshot region" })
hl.bind(mod .. " + SHIFT + S", hl.dsp.exec_cmd([[pgrep -x slurp >/dev/null || { quickshell -c sea-shell ipc call shell pin; grim -g "$(slurp)" /tmp/sea-capture.png && quickshell -p ~/.config/quickshell/sea-shell/screenshot-editor.qml; }]]), { description = "Screenshot region" })
-- OCR a region straight to the clipboard (needs tesseract). The slurp guard matches the
-- screenshot binds above: a second selection while one is already open just cancels both.
hl.bind(mod .. " + SHIFT + O", hl.dsp.exec_cmd([[pgrep -x slurp >/dev/null || ~/.config/quickshell/sea-shell/sea-ocr.sh eng]]), { description = "OCR region to clipboard" })

-- ---------------- clipboard history & emoji picker (needs cliphist + wl-clipboard) ----------------
hl.bind(mod .. " + V", hl.dsp.exec_cmd("qs -c sea-shell ipc call clipboard toggle"), { description = "Clipboard history" })
hl.bind(mod .. " + period", hl.dsp.exec_cmd("qs -c sea-shell ipc call clipboard emoji"), { description = "Emoji & symbols picker" })

-- ---------------- quick overlays & window layout helpers ----------------
hl.bind(mod .. " + ALT + N", hl.dsp.exec_cmd("qs -c sea-shell ipc call notes toggle"), { description = "Scratchpad notes" })
hl.bind(mod .. " + ALT + C", hl.dsp.exec_cmd("qs -c sea-shell ipc call colors toggle"), { description = "Color studio" })
hl.bind(mod .. " + ALT + S", hl.dsp.exec_cmd("qs -c sea-shell ipc call dropzone toggle"), { description = "Drop shelf & QR share" })
hl.bind(mod .. " + ALT + U", hl.dsp.exec_cmd("qs -c sea-shell ipc call sessions toggle"), { description = "Workspace sessions" })
hl.bind(mod .. " + ALT + R", hl.dsp.exec_cmd("qs -c sea-shell ipc call ruler toggle"), { description = "Screen ruler" })
hl.bind(mod .. " + SHIFT + T", hl.dsp.exec_cmd("qs -c sea-shell ipc call translate ocr"), { description = "OCR & translate region" })
hl.bind(mod .. " + ALT + P", hl.dsp.exec_cmd("sh ~/.config/quickshell/sea-shell/sea-win-layout.sh pip"), { description = "Toggle Picture-in-Picture" })
hl.bind(mod .. " + ALT + F", hl.dsp.exec_cmd("sh ~/.config/quickshell/sea-shell/sea-win-layout.sh focus"), { description = "Toggle centered 75% focus window" })

-- ---------------- sea-shell 2.0 ----------------
hl.bind(mod .. " + W", hl.dsp.exec_cmd("qs -c sea-shell ipc call shell toggleExpose"),           { description = "Mission Control" })
hl.bind(mod .. " + D", hl.dsp.exec_cmd("~/.config/quickshell/sea-shell/sea-toggle.sh Dashboard"), { description = "Dashboard" })
hl.bind(mod .. " + SHIFT + A", hl.dsp.exec_cmd("qs -c sea-shell ipc call desktop arrange"), { description = "Arrange the desktop" })

-- Game mode: strips blur/shadows/animations, kills the video wallpaper, performance profile,
-- silences notifications — and restores every one of them to its previous value on the way out.
hl.bind(mod .. " + SHIFT + G", hl.dsp.exec_cmd("~/.config/quickshell/sea-shell/sea-gamemode.sh toggle"), { description = "Game mode" })
hl.bind(mod .. " + R", hl.dsp.exec_cmd("qs -c sea-shell ipc call recorder toggle"),              { description = "Screen Recording" })

-- ---------------- screen magnifier (Hyprland cursor:zoom_factor) ----------------
-- SUPER +/- steps the zoom (hold to repeat), SUPER CTRL 0 resets. The level flashes in the OSD.
-- (Not plain SUPER 0 — that is workspace 10, and both fired.)
hl.bind(mod .. " + equal",       hl.dsp.exec_cmd("qs -c sea-shell ipc call zoom inc"),   { repeating = true, description = "Magnifier zoom in" })
hl.bind(mod .. " + minus",       hl.dsp.exec_cmd("qs -c sea-shell ipc call zoom dec"),   { repeating = true, description = "Magnifier zoom out" })
hl.bind(mod .. " + KP_Add",      hl.dsp.exec_cmd("qs -c sea-shell ipc call zoom inc"),   { repeating = true, description = "Magnifier zoom in" })
hl.bind(mod .. " + KP_Subtract", hl.dsp.exec_cmd("qs -c sea-shell ipc call zoom dec"),   { repeating = true, description = "Magnifier zoom out" })
hl.bind(mod .. " + CTRL + 0",    hl.dsp.exec_cmd("qs -c sea-shell ipc call zoom reset"), { description = "Magnifier reset" })

-- SUPER+C is "Center window" (see the README); Code moved to SUPER+SHIFT+C. The old note here
-- said the last-registered bind wins — it doesn't, Hyprland runs both, so SUPER+C centred the
-- window AND opened VS Code.


hl.bind("SUPER + ALT + W", hl.dsp.exec_cmd("qs -c sea-shell ipc call widgets toggle"), { description = "Widget drawer" })
hl.bind("SUPER + ALT + M", hl.dsp.exec_cmd("sh ~/.config/quickshell/sea-shell/sea-phone.sh --mirror"), { description = "Mirror phone screen (sea-phone)" })

-- ---------------- sea-shell 9.0 ----------------
hl.bind(mod .. " + SHIFT + Space", hl.dsp.exec_cmd("qs -c sea-shell ipc call lens toggle"),       { description = "Sea Lens selection actions" })
hl.bind(mod .. " + ALT + O",       hl.dsp.exec_cmd("qs -c sea-shell ipc call porthole pin"),      { description = "Pin live window Porthole" })
hl.bind(mod .. " + ALT + T",       hl.dsp.exec_cmd("qs -c sea-shell ipc call tidemarks toggle"),  { description = "Tide Marks activity timeline" })
hl.bind(mod .. " + ALT + G",       hl.dsp.exec_cmd("qs -c sea-shell ipc call tiling toggle"),     { description = "Smart tiling recipes HUD" })
hl.bind(mod .. " + ALT + X",       hl.dsp.exec_cmd("qs -c sea-shell ipc call radial toggle"),     { description = "Game radial wheel" })
hl.bind(mod .. " + ALT + V",       hl.dsp.exec_cmd("qs -c sea-shell ipc call replaytrim open"),   { description = "Instant replay clip trimmer" })
hl.bind(mod .. " + ALT + Z",       hl.dsp.exec_cmd("qs -c sea-shell ipc call snap toggle"),       { description = "Interactive Snap Zones" })
hl.bind(mod .. " + slash",         hl.dsp.exec_cmd("qs -c sea-shell ipc call appmenuhud toggle"), { description = "App Menu Command Search" })
hl.bind(mod .. " + ALT + H",       hl.dsp.exec_cmd("qs -c sea-shell ipc call gamehud toggle"),    { description = "In-Game Mini HUD" })
hl.bind(mod .. " + ALT + D",       hl.dsp.exec_cmd("qs -c sea-shell ipc call focusreef toggle"),  { description = "Focus Reef Pomodoro timer" })
hl.bind(mod .. " + SHIFT + P",     hl.dsp.exec_cmd("qs -c sea-shell ipc call privacy toggle"),    { description = "Toggle Screen-Share Privacy Guard" })
hl.bind(mod .. " + ALT + Y",       hl.dsp.exec_cmd("qs -c sea-shell ipc call vinyl toggle"),      { description = "Spinning Vinyl Deck" })
hl.bind(mod .. " + ALT + B",       hl.dsp.exec_cmd("qs -c sea-shell ipc call standby toggle"),    { description = "StandBy Desk-Clock Mode" })
hl.bind(mod .. " + ALT + A",       hl.dsp.exec_cmd("qs -c sea-shell ipc call arcade toggle"),     { description = "Sea Micro-Arcade" })
hl.bind(mod .. " + ALT + K",       hl.dsp.exec_cmd("qs -c sea-shell ipc call companion toggle"),    { description = "Toggle Desktop Sea Companion" })
hl.bind(mod .. " + ALT + E",       hl.dsp.exec_cmd("qs -c sea-shell ipc call weatherlayer toggle"), { description = "Toggle Live Weather Layer" })
hl.bind(mod .. " + ALT + I",       hl.dsp.exec_cmd("qs -c sea-shell ipc call lyricspill toggle"),   { description = "Toggle Floating Desktop Lyrics" })
hl.bind(mod .. " + ALT + J",       hl.dsp.exec_cmd("qs -c sea-shell ipc call concert toggle"),      { description = "Concert Immersion Visualizer" })
hl.bind(mod .. " + ALT + Q",       hl.dsp.exec_cmd("qs -c sea-shell ipc call musicstudio toggle"),  { description = "Music Studio (Soundscapes · EQ · Journal)" })
hl.bind(mod .. " + SHIFT + I",     hl.dsp.exec_cmd("qs -c sea-shell ipc call navigator toggle"),    { description = "Navigator AI Sidebar" })




