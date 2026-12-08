<p align="center"><img src="logo.svg" width="88" alt=""></p>

<h1 align="center">sea-shell</h1>

<p align="center">
A living multi-device desktop for Hyprland. Bar, Tide Pill, dock, dashboard, Big Picture gaming mode,
Navigator AI sidebar, launcher, lock screen, notifications, widgets, native Rust tools and a modular
control center in one fast-booting Quickshell process (<code>seashell</code>, ~245 MiB idle), coloured
by your wallpaper.<br>
<b>9.0.0</b> · <a href="https://seashell.miyukivigil.tech">website</a> · <a href="CHANGELOG.md">changelog</a>
</p>

![The sea-shell desktop: the bar along the top, system, weather and clock widgets on a seaside wallpaper](.github/readme/desktop.webp)

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/MiyukiVigil/sea-shell/main/bootstrap.sh)
```

Use `bash <(…)`, not `curl … | bash`: the pipe takes stdin, so sudo can't ask for your password.
Built for **CachyOS / Arch · Hyprland 0.55+ · Quickshell 0.3**.

## What's in it

| | |
|---|---|
| ![Big Picture](.github/readme/bigpicture.webp) **Big Picture & Game Mode** · dedicated `sea-shell Gaming` session, Steam/Heroic/Lutris/Twintail/Prism shelf, Smart Hibernate & Ultra Zero-Shell | ![Dashboard](.github/readme/dashboard.webp) **Dashboard** · live CPU/RAM/Disk/GPU gauges, RTX telemetry, active screen time, quick controls & tasks |
| ![Gaming Hub](.github/readme/gaming.webp) **Gaming Hub** · unified game library, shader & FPS telemetry, per-game launch options & fan profiles | ![DevHub](.github/readme/dev.webp) **DevHub** · GitHub contributions & commits, AI usage plans, live localhost ports, Docker containers & systemd services |
| ![Launcher](.github/readme/launcher.webp) **Launcher** · open windows with live previews, apps, files, math, base/unit/tz conversions, `:kill` & `#hex` | ![Clipboard](.github/readme/clipboard.webp) **Visual clipboard & quick overlays** · image/text history, pins, emoji, markdown notes, drop shelf QR share & Color Studio |
| ![Power menu](.github/readme/power.webp) **Power menu** · hold to confirm, lists apps that will close, UEFI setup, Big Picture & shutdown timers | ![Lock screen preview](.github/readme/lock.webp) **Lock screen & SilentSDDM** · built-in lock surface with live preview, weather/events/notifications & hyprlock safety net |
| ![Calendar & Timers](.github/readme/calendar.webp) **Calendar & Timers** · monthly view, upcoming events, Pomodoro focus timer & world clock | ![Overview](.github/readme/overview.webp) **Overview** · every workspace at once, drag-to-move, type-to-filter & live Alt+Tab thumbnails |
| ![Widgets](.github/readme/widgets.webp) **Widgets** · 10 widget kinds including AI usage, network, photo, quote & system with snap alignment guides | ![Color Studio](.github/readme/colors.webp) **Color Studio & Notes** · eyedropper history, HEX/RGB/HSL/OKLCH, WCAG contrast, Set Accent & markdown scratchpad |

![Control center](.github/readme/settings.webp)
**Control center** (`SUPER+S`) · 34 lazy-loaded pages with search, favourites, live previews, disk
cleaner, needs-attention health alerts, and changes that apply as you make them.

![Reworked tide-pool wallpaper picker](.github/readme/wallpaper.webp)
**Your wallpaper picks the colours.** Reworked tide-pool wallpaper picker (`SUPER+SHIFT+W`) with
animated water reflection, Stills/Motion/Recent filters, quick bottom wallpaper strip (`SUPER+N`),
day/night pairs, and VAAPI-optimized video wallpapers — while matugen recolours the bar, panels,
widgets, GTK/Qt apps, kitty and logo to match.

Also in the box: **eight native Rust apps & daemons** (`sea-files` 9.0 Tok v2 GTK4 file manager with
Command Palette, embedded `F4` terminal, Git status chips, Smart Folders, Quick Look Diff & AppImage
installer; `sea-link` E2EE Cloudflare Durable Objects relay & screen cast; `sea-phone` + Android
companion with dynamic Control Deck & Scan-to-Notes; `sea-guard` cross-device focus blocker + browser
extension; `sea-appmenu` global menu; `sea-fand` fan curve daemon; `sea-gamepad`; `sea-panel`),
the **Tide Pill** unified Live Activities bar capsule & **Buoys**, **Navigator AI Sidebar**
(Ollama / Gemini / Claude with live desktop context & 1-click shell actions), **Sea Lens**,
**Portholes** live window peeks, **Tide Marks** activity breadcrumbs, **Screen-Share Privacy Guard**,
**Music Studio** (offline coastal soundscapes, 6-band PipeWire EQ & listening journal),
**Concert Mode**, **StandBy Mode**, **Vinyl & Cassette Deck**, **Floating Karaoke Lyrics**,
**Focus Reef**, **Sea Companion**, **Sea Arcade**, **Smart Tiling Recipes HUD**, **Snap Zones**,
**App Menu HUD**, **Named Coves**, **Currents** rules, **Instant Replay Clip Trimmer**,
**Game Radial Wheel**, **dock**, **Alt+Tab live-thumbnail window switcher**, **Workspaces Expose**,
**per-monitor desktop setups**, **Enterprise Wi-Fi (802.1X / eduroam)** & **Wi-Fi join QR**,
**Big Picture & dedicated `sea-shell Gaming` session**, **two-tier Game Mode**, **DevHub** with
local Git repo launchpad, **Totem 2FA**, **visual clipboard & emoji picker**, **scratchpad markdown
notes**, **drop shelf & instant LAN QR share**, **Color Studio**, **workspace app sessions**,
**screen ruler**, **OCR & instant translate**, screenshots with an editor, screen recorder,
**per-app audio mixer & Audio Scenes**, **hybrid dGPU wake monitor**, **declarative `sea-ext`
extensions**, over-the-air updates with rollback, a health check (`sea-check.sh`) and backups.
No waybar, rofi, mako or swaync needed.

## Keys

| | |
|---|---|
| `SUPER+Space` | Launcher (apps, windows, math, conversions, `:kill`, `#hex`, `g`, `gh`, `!note`, `,snippet`) |
| `SUPER+Shift+I` | Navigator AI Sidebar (Ollama · Gemini · Claude + live context & desktop actions) |
| `SUPER+Shift+Space` | Sea Lens contextual selection micro-bar |
| `SUPER+D` | Dashboard (Overview · Gaming · DevHub) |
| `SUPER+S` | Control center |
| `SUPER+E` | Files (`sea-files` 9.0 native Rust/GTK4 · `Ctrl+K` palette · `F4` terminal) |
| `SUPER+ESC` | Power menu (hold to confirm · UEFI · Big Picture) |
| `SUPER+W` | Workspaces overview (type to filter & jump) |
| `SUPER+V` / `SUPER+.` | Visual clipboard history & pins / Emoji & symbols picker |
| `SUPER+SHIFT+G` | Game mode (Smart Hibernate or Ultra Zero-Shell) |
| `SUPER+SHIFT+P` | Screen-Share Privacy Guard (`Share Safe`) |
| `SUPER+SHIFT+S` / `SUPER+SHIFT+T` | Screenshot editor / OCR & translate |
| `SUPER+ALT+O` / `SUPER+ALT+T` | Porthole live window peek / Tide Marks timeline |
| `SUPER+ALT+G` / `SUPER+ALT+Z` / `SUPER+/` | Smart Tiling HUD / Snap Zones / App Menu Search HUD |
| `SUPER+ALT+Q` / `SUPER+ALT+J` / `SUPER+ALT+B` | Music Studio / Concert Mode / StandBy Desk Clock |
| `SUPER+ALT+K` / `SUPER+ALT+A` | Desktop Sea Companion / Sea Arcade |
| `SUPER+ALT+N` / `SUPER+ALT+C` | Scratchpad markdown notes / Color Studio |
| `SUPER+ALT+S` / `SUPER+ALT+L` | File drop shelf & QR share / Workspace app sessions |
| `SUPER+ALT+P` / `SUPER+ALT+F` / `SUPER+ALT+R` | Picture-in-Picture snap / Focus float / Screen ruler |
| `SUPER+SHIFT+A` / `SUPER+SHIFT+W` | Arrange desktop widgets / Wallpaper picker |
| `SUPER+K` | Every other bind, and click one to rebind it |

## Install options

```bash
./install.sh               # packages, then configs
./install.sh --no-deps     # configs only, any distro
./install.sh --dev         # symlink to this repo while you tinker
./install.sh --uninstall   # remove it and restore what it replaced
```

Hyprland needs a Lua config (`~/.config/hypr/hyprland.lua`); see
[hypr/README-lua.md](hypr/README-lua.md) to move over from `hyprland.conf`. Every file the
installer touches is backed up first.

## Credits

Built by [MiyukiVigil](https://miyukivigil.tech), on top of:

- **[SilentSDDM](https://github.com/uiriansan/SilentSDDM)** by uiriansan, the login screen.
  Installed as `sea-silent` with sea-shell's own config; fetched from upstream at install time
  and kept under its GPL-3.0 licence.
- **[Quickshell](https://quickshell.org/)**, the toolkit the shell is written in.
- **[Hyprland](https://hypr.land/)**, the compositor.
- **[matugen](https://github.com/InioX/matugen)**, wallpaper to palette.

For EQ and DAC control, see [Hub Moon](https://hubmoon.miyukivigil.tech/).

## Licence

[MIT](LICENSE).
