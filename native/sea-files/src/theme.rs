//! Colours, font and corner size follow Settings → Appearance, live.
//! Tok v2 (Material You × sea-shell) formula-for-formula parity with quickshell/ui/Tok.qml.
use gtk::{gdk, gio, glib, prelude::*};
use std::rc::Rc;

fn config_path() -> std::path::PathBuf {
    glib::user_config_dir().join("sea-shell/appearance.json")
}

fn hex(c: (f64, f64, f64)) -> String {
    format!(
        "#{:02x}{:02x}{:02x}",
        (c.0 * 255.0).round() as u8,
        (c.1 * 255.0).round() as u8,
        (c.2 * 255.0).round() as u8
    )
}

fn rgba_of(c: (f64, f64, f64), a: f64) -> String {
    format!(
        "rgba({},{},{},{a:.3})",
        (c.0 * 255.0).round() as u8,
        (c.1 * 255.0).round() as u8,
        (c.2 * 255.0).round() as u8
    )
}

fn hsl(h: f64, s: f64, l: f64) -> (f64, f64, f64) {
    let f = |n: f64| {
        let k = (n + h * 12.0) % 12.0;
        l - s * l.min(1.0 - l) * (k - 3.0).min(9.0 - k).clamp(-1.0, 1.0)
    };
    (f(0.0), f(8.0), f(4.0))
}

fn hue_sat(rgb: gdk::RGBA) -> (f64, f64) {
    let (r, g, b) = (rgb.red() as f64, rgb.green() as f64, rgb.blue() as f64);
    let (max, min) = (r.max(g).max(b), r.min(g).min(b));
    let d = max - min;
    if d < 1e-6 {
        return (0.0, 0.0);
    }
    let l = (max + min) / 2.0;
    let s = d / (1.0 - (2.0 * l - 1.0).abs());
    let h = if max == r {
        ((g - b) / d).rem_euclid(6.0)
    } else if max == g {
        (b - r) / d + 2.0
    } else {
        (r - g) / d + 4.0
    };
    (h / 6.0, s)
}

/// Tok v2 palette and concentric geometry scale, formula for formula with Tok.qml.
pub fn css(json: &serde_json::Value) -> (String, bool) {
    let light = json["mode"].as_str() == Some("light");
    let accent = gdk::RGBA::parse(json["accent"].as_str().unwrap_or("#63c7dd"))
        .unwrap_or(gdk::RGBA::BLUE);
    let font = json["font"]
        .as_str()
        .filter(|f| !f.is_empty())
        .unwrap_or("Inter Variable");
    let cfg = json["radius"].as_f64().unwrap_or(14.0);
    let (h, s) = hue_sat(accent);
    let achromatic = s < 0.06;
    let sm = if achromatic { 0.0 } else { 1.0 };

    let pick = |l: (f64, f64), d: (f64, f64)| {
        let (sat, lum) = if light { l } else { d };
        hsl(h, sat * sm, lum)
    };

    // Core accent + coastal harmony companion (Tok.qml _seaH)
    let sat = if achromatic {
        0.0
    } else if light {
        s.clamp(0.35, 0.95)
    } else {
        s.clamp(0.42, 0.95)
    };
    let acc_rgb = hsl(h, sat, if light { 0.34 } else { 0.62 });
    let acc = hex(acc_rgb);
    let acc_ink = if light {
        "#ffffff".to_string()
    } else {
        hex(hsl(h, 0.55 * sm, 0.07))
    };

    let sea_h = if h > 0.44 && h < 0.62 {
        (h + 0.09) % 1.0
    } else {
        (h + 0.075) % 1.0
    };
    let sea_tone_rgb = if light {
        hsl(sea_h, 0.48 * sm, 0.38)
    } else {
        hsl(sea_h, 0.52 * sm, 0.66)
    };
    let sea_tone = hex(sea_tone_rgb);
    let sea_wash = hex(if light {
        hsl(sea_h, 0.40 * sm, 0.88)
    } else {
        hsl(sea_h, 0.34 * sm, 0.215)
    });

    // Tok v2 tonal surface hierarchy
    let bg = hex(pick((0.07, 0.940), (0.14, 0.072)));
    let surface = hex(pick((0.09, 0.972), (0.13, 0.104)));
    let raised = hex(pick((0.10, 1.000), (0.12, 0.136)));
    let sunken = hex(pick((0.08, 0.898), (0.16, 0.046)));
    let surf_low = hex(pick((0.14, 0.916), (0.16, 0.080)));
    let surf_high_rgb = pick((0.12, 0.992), (0.14, 0.156));
    let surf_high = hex(surf_high_rgb);
    let primary_container = hex(pick((0.42, 0.895), (0.36, 0.195)));
    let container_ink = hex(pick((0.48, 0.160), (0.35, 0.930)));
    let wash = hex(pick((0.34, 0.915), (0.40, 0.155)));

    let ink_rgb = pick((0.16, 0.090), (0.08, 0.912));
    let ink = hex(ink_rgb);
    let ink2 = hex(pick((0.12, 0.310), (0.08, 0.680)));
    let ink3 = hex(pick((0.10, 0.520), (0.08, 0.492)));

    // Translucent tonal fills matching Tok.qml
    let pill_bg = rgba_of(acc_rgb, if light { 0.13 } else { 0.19 });
    let well_fill = rgba_of(ink_rgb, if light { 0.055 } else { 0.065 });
    let pod_fill = rgba_of(surf_high_rgb, if light { 0.82 } else { 0.72 });
    let hover = rgba_of(ink_rgb, if light { 0.065 } else { 0.080 });
    let hairline = rgba_of(ink_rgb, if light { 0.075 } else { 0.095 });
    let track = rgba_of(ink_rgb, if light { 0.11 } else { 0.15 });
    let acc_soft = rgba_of(acc_rgb, 0.17);

    // Semantic tokens (Tok.qml)
    let ok = if light { "#1b7a4b" } else { "#4fbf85" };
    let ok_wash = if light { "#def0e5" } else { "#12301f" };
    let warn = if light { "#8f6300" } else { "#d9a440" };
    let warn_wash = if light { "#f6ebd3" } else { "#33270d" };
    let crit = if light { "#ad2020" } else { "#f0706a" };
    let crit_wash = if light { "#f8e1e1" } else { "#3a1717" };

    // Tok v2 concentric geometry
    let r_drop = (cfg + 8.0).clamp(12.0, 28.0);
    let r_pod = (cfg + 2.0).clamp(8.0, 22.0);
    let r_row = (cfg * 0.85).clamp(6.0, 16.0);
    let r_small = (cfg * 0.35).clamp(3.0, 10.0);
    let pill = 99.0_f64;

    // Sidebar icon badge accents (coastal triad)
    let tile = |turn: f64| {
        hex(hsl(
            (h + turn).rem_euclid(1.0),
            if achromatic { 0.0 } else { 0.48 },
            if light { 0.48 } else { 0.52 },
        ))
    };
    let (t0, t1, t2) = (acc.clone(), sea_tone.clone(), tile(-0.085));

    (
        format!(
            r#"
window.sea {{
  background: {surf_low};
  color: {ink};
  font-family: "{font}", "Inter Variable", "Adwaita Sans", sans-serif;
  font-size: 13px;
}}
.sym {{
  font-family: "Material Symbols Outlined";
  font-size: 18px;
  font-weight: normal;
  line-height: 1;
}}
.mono {{
  font-family: "JetBrains Mono", monospace;
  font-variant-numeric: tabular-nums;
}}

/* ---- Tok v2 Sidebar (floating tonal pod) ---- */
.sidebar {{
  background: {surface};
  border: 1px solid {hairline};
  border-radius: {r_drop}px;
  padding: 12px 0;
  margin: 10px 0 10px 10px;
}}
.sidebar .search {{
  margin: 0 12px 8px 12px;
  background: {well_fill};
  border: 1px solid {hairline};
  border-radius: {pill}px;
  min-height: 36px;
  padding: 0 10px;
  box-shadow: none;
  outline: none;
  color: {ink};
}}
.sidebar .search:focus-within {{
  border-color: {acc};
  background: {surf_high};
}}
.sidebar list {{ background: transparent; }}
.sidebar row {{
  border-radius: {r_row}px;
  margin: 2px 10px;
  padding: 6px 9px;
  color: {ink};
  min-height: 28px;
  background: transparent;
  outline: none;
  transition: background-color 120ms ease-out;
}}
.sidebar row:hover {{ background: {hover}; }}
.sidebar row.active {{
  background: {primary_container};
  color: {container_ink};
  font-weight: 600;
}}
.side-title {{
  color: {ink3};
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.4px;
  margin: 14px 20px 4px 20px;
}}
.tile {{
  border-radius: 8px;
  min-width: 26px;
  min-height: 26px;
  padding: 0;
  color: #ffffff;
}}
.tile .sym {{
  font-size: 16px;
  line-height: 1;
  padding: 0;
  margin: 0;
}}
.tile-0 {{ background: {t0}; }}
.tile-1 {{ background: {t1}; }}
.tile-2 {{ background: {t2}; }}
row.active .tile {{ box-shadow: inset 0 0 0 1px rgba(255,255,255,.45); }}

/* Drive capacity bar in sidebar */
.cap-trough {{
  background: {track};
  border-radius: 99px;
  min-height: 4px;
  margin-top: 3px;
}}
.cap-bar trough {{
  background: {track};
  border-radius: 99px;
  min-height: 3px;
  border: none;
}}
.cap-bar progress {{
  background: {acc};
  border-radius: 99px;
  min-height: 3px;
  border: none;
}}
.cap-bar.warn progress {{ background: {warn}; }}
.cap-bar.crit progress {{ background: {crit}; }}
.cap-label {{
  font-size: 11px;
  color: {ink3};
  font-variant-numeric: tabular-nums;
}}

/* ---- Tok v2 Toolbar & Breadcrumb Pill ---- */
.toolbar {{ padding: 10px 12px 6px 12px; }}
.toolbar button, .chip {{
  background: transparent;
  border: none;
  box-shadow: none;
  outline: none;
  border-radius: {pill}px;
  min-height: 36px;
  min-width: 36px;
  padding: 0;
  color: {ink};
  transition: background-color 120ms ease-out;
}}
.toolbar button:hover {{ background: {hover}; }}
.toolbar button:disabled {{ color: {ink3}; opacity: .45; }}
.toolbar button.on {{
  background: {primary_container};
  color: {container_ink};
}}
.address {{
  background: {surface};
  border: 1px solid {hairline};
  border-radius: {pill}px;
  min-height: 36px;
  padding: 0 6px;
}}
.address button {{
  min-height: 26px;
  min-width: 0;
  padding: 0 10px;
  margin: 4px 0;
  font-weight: 500;
  border-radius: {pill}px;
  background: transparent;
  transition: background-color 120ms ease-out;
}}
.address button:hover {{ background: {hover}; }}
.crumb-sep {{ color: {ink3}; font-size: 14px; }}
.path-entry {{
  background: {surf_high};
  border: 1px solid {acc};
  border-radius: {pill}px;
  min-height: 36px;
  padding: 0 12px;
  box-shadow: none;
  outline: none;
  color: {ink};
  font-family: "JetBrains Mono", monospace;
  font-size: 12px;
}}

/* Git branch chip inside toolbar */
.git-pill {{
  background: {sea_wash};
  color: {sea_tone};
  border-radius: {pill}px;
  padding: 3px 10px;
  font-family: "JetBrains Mono", monospace;
  font-size: 11px;
  font-weight: 600;
}}
.git-pill.dirty {{
  background: {warn_wash};
  color: {warn};
}}
.git-badge {{
  font-family: "JetBrains Mono", monospace;
  font-size: 10px;
  font-weight: 700;
  padding: 1px 6px;
  border-radius: 99px;
  margin-left: 4px;
}}
.git-badge.mod {{ background: {warn_wash}; color: {warn}; }}
.git-badge.add {{ background: {ok_wash}; color: {ok}; }}
.git-badge.new {{ background: {pill_bg}; color: {acc}; }}

/* ---- Command Row (Tok v2 tonal chips) ---- */
.commandbar {{ padding: 2px 12px 8px 12px; }}
.chip {{
  background: {surface};
  border: 1px solid {hairline};
  padding: 0 14px;
  min-height: 32px;
  font-weight: 500;
  font-size: 12px;
}}
.chip:hover {{ background: {primary_container}; color: {container_ink}; border-color: transparent; }}
.chip:active {{ background: {acc}; color: {acc_ink}; }}
.chip:disabled {{ color: {ink3}; opacity: .45; }}
.chip .sym {{ font-size: 16px; }}
.chip.accent-chip {{
  background: {primary_container};
  color: {container_ink};
  border-color: transparent;
  font-weight: 600;
}}
.chip.accent-chip:hover {{ background: {acc}; color: {acc_ink}; }}

/* ---- Floating Tok v2 Panels ---- */
.panel {{
  background: {surface};
  border: 1px solid {hairline};
  border-radius: {r_drop}px;
}}
.files {{ margin: 0 10px 0 10px; }}
.preview {{ margin: 0 10px 0 0; }}
.pane-active .files {{ border-color: {acc_soft}; }}
paned > separator {{ background: transparent; min-width: 1px; border: none; box-shadow: none; }}
columnview, gridview, columnview > listview {{ background: transparent; color: {ink}; }}
columnview > header {{ background: transparent; border: none; box-shadow: none; }}
columnview > header button {{
  background: transparent;
  border: none;
  box-shadow: none;
  outline: none;
  color: {ink3};
  font-size: 11px;
  font-weight: 700;
  padding: 10px 10px 6px 10px;
  min-height: 0;
}}
columnview > header button:hover {{ color: {ink}; }}
columnview > listview > row {{
  border-radius: {r_row}px;
  margin: 1px 4px;
  min-height: 36px;
  background: transparent;
  outline: none;
  transition: background-color 90ms ease-out;
}}
columnview > listview > row > cell {{ padding: 0 10px; }}
columnview > listview > row:hover {{ background: {hover}; }}
columnview > listview > row:selected, gridview > child:selected {{
  background: {primary_container};
  color: {container_ink};
}}
columnview > listview:focus-within > row:selected, gridview:focus-within > child:selected {{
  background: {acc};
  color: {acc_ink};
}}
gridview {{ padding: 10px; }}
gridview > child {{
  border-radius: {r_row}px;
  padding: 0;
  margin: 4px;
  background: transparent;
  outline: none;
  transition: background-color 90ms ease-out;
}}
gridview > child:hover {{ background: {hover}; }}
gridview > child image.thumb {{ border-radius: {r_small}px; }}
.dim {{ color: {ink2}; }}
row:selected .dim, child:selected .dim {{ color: inherit; opacity: .82; }}

/* ---- Quick Filter Bar (Ctrl+I, Dolphin style) ---- */
.filterbar {{
  background: {surf_high};
  border-top: 1px solid {hairline};
  padding: 6px 10px;
}}
.filterbar entry {{
  background: {well_fill};
  border: 1px solid {hairline};
  border-radius: {pill}px;
  min-height: 30px;
  padding: 0 10px;
  color: {ink};
  font-size: 12px;
  box-shadow: none;
  outline: none;
}}
.filterbar entry:focus-within {{ border-color: {acc}; }}
.filter-chip {{
  background: {well_fill};
  color: {ink2};
  border: none;
  border-radius: {pill}px;
  min-height: 26px;
  padding: 0 10px;
  font-size: 11px;
  font-weight: 600;
}}
.filter-chip:hover {{ background: {hover}; color: {ink}; }}
.filter-chip.on {{ background: {primary_container}; color: {container_ink}; }}

/* ---- Embedded Synced Terminal Drawer (F4) ---- */
.term-drawer {{
  background: {sunken};
  border: 1px solid {hairline};
  border-radius: {r_pod}px;
  margin: 8px 10px 0 10px;
  padding: 8px 10px;
}}
.term-header {{ padding-bottom: 6px; }}
.term-cwd {{
  font-family: "JetBrains Mono", monospace;
  font-size: 11px;
  color: {sea_tone};
  font-weight: 600;
}}
.term-out {{
  font-family: "JetBrains Mono", monospace;
  font-size: 11.5px;
  color: {ink2};
  background: transparent;
}}
.term-in {{
  background: {surface};
  border: 1px solid {hairline};
  border-radius: {r_row}px;
  min-height: 32px;
  padding: 0 10px;
  font-family: "JetBrains Mono", monospace;
  font-size: 12px;
  color: {ink};
  box-shadow: none;
  outline: none;
}}
.term-in:focus-within {{ border-color: {acc}; }}

/* ---- Command Palette (Ctrl+K) ---- */
.palette {{
  background: {surface};
}}
.palette-search {{
  background: {surf_high};
  border: 1px solid {acc};
  border-radius: {pill}px;
  min-height: 42px;
  padding: 0 14px;
  font-size: 14px;
  color: {ink};
  box-shadow: none;
  outline: none;
}}
.palette-list {{ background: transparent; }}
.palette-list row {{
  border-radius: {r_row}px;
  padding: 8px 12px;
  margin: 2px 0;
  color: {ink};
}}
.palette-list row:hover {{ background: {hover}; }}
.palette-list row:selected {{ background: {primary_container}; color: {container_ink}; }}
.palette-kind {{
  font-size: 10px;
  font-weight: 700;
  padding: 2px 8px;
  border-radius: 99px;
  background: {well_fill};
  color: {ink3};
}}

/* ---- 2-File Quick Look Diff & Image Wipe Compare ---- */
.diff-hdr {{
  background: {surf_high};
  border: 1px solid {hairline};
  border-radius: {r_pod}px;
  padding: 10px 14px;
}}
.diff-line {{ font-family: "JetBrains Mono", monospace; font-size: 12px; padding: 1px 10px; }}
.diff-add {{ background: {ok_wash}; color: {ok}; }}
.diff-del {{ background: {crit_wash}; color: {crit}; }}
.diff-ctx {{ color: {ink2}; }}
.diff-stat-add {{ color: {ok}; font-weight: 700; font-family: "JetBrains Mono", monospace; }}
.diff-stat-del {{ color: {crit}; font-weight: 700; font-family: "JetBrains Mono", monospace; }}

/* ---- Inspector / Preview / Quick Look ---- */
.preview-title {{ font-size: 15px; font-weight: 700; }}
.preview-text {{ font-family: "JetBrains Mono", monospace; font-size: 11.5px; color: {ink2}; }}
.preview-picture {{ border-radius: {r_pod}px; }}
.statusbar {{ padding: 7px 18px 10px 18px; color: {ink3}; font-size: 11px; font-family: "JetBrains Mono", monospace; }}
.dialog {{ background: {surface}; }}
.dialog entry {{
  background: {well_fill};
  border: 1px solid {hairline};
  border-radius: {pill}px;
  min-height: 36px;
  padding: 0 12px;
  box-shadow: none;
  outline: none;
  color: {ink};
}}
.dialog entry:focus-within {{ border-color: {acc}; background: {surf_high}; }}
.hash-ok {{ background: {ok_wash}; color: {ok}; border-radius: 99px; padding: 3px 10px; font-weight: 700; font-size: 11px; }}
.hash-bad {{ background: {crit_wash}; color: {crit}; border-radius: 99px; padding: 3px 10px; font-weight: 700; font-size: 11px; }}

scrollbar {{ background: transparent; border: none; }}
scrollbar slider {{ background: {hover}; border-radius: 99px; min-width: 6px; min-height: 6px; margin: 2px; border: none; }}
scrollbar slider:hover {{ background: {ink3}; }}
tooltip, tooltip.background {{ background: {raised}; color: {ink}; border-radius: {r_row}px; border: 1px solid {hairline}; }}
rubberband {{ background: {acc_soft}; border: 1px solid {acc}; border-radius: {r_small}px; }}

/* ---- Popovers & Context Menus ---- */
popover.menu > contents, popover > contents {{
  background: {raised};
  border: 1px solid {hairline};
  border-radius: {r_drop}px;
  padding: 4px 0;
  box-shadow: 0 10px 32px rgba(0,0,0,.28);
  color: {ink};
}}
popover.menu box.inline-buttons, popover.menu stack {{ padding: 0; }}
popover.menu modelbutton {{
  border-radius: {r_row}px;
  min-height: 30px;
  padding: 0 14px;
  margin: 1px 8px;
  color: {ink};
  outline: none;
}}
popover.menu modelbutton:hover, popover.menu modelbutton:focus-visible {{ background: {primary_container}; color: {container_ink}; }}
popover.menu modelbutton:disabled {{ color: {ink3}; }}
popover.menu modelbutton accelerator {{ color: {ink3}; margin-left: 24px; font-family: "JetBrains Mono", monospace; font-size: 11px; }}
popover.menu modelbutton:hover accelerator {{ color: {container_ink}; }}
popover.menu separator {{ background: {hairline}; margin: 5px 12px; min-height: 1px; }}

/* ---- Round Controls & Media Player ---- */
button.round {{ background: transparent; border: none; box-shadow: none; outline: none; border-radius: 99px; min-width: 34px; min-height: 34px; padding: 0; color: {ink}; }}
button.round:hover {{ background: {hover}; }}
button.play-big {{ background: {acc}; color: {acc_ink}; border: none; box-shadow: 0 4px 16px rgba(0,0,0,.3); border-radius: 99px; min-width: 60px; min-height: 60px; padding: 0; }}
button.play-big .sym {{ font-size: 32px; }}
.player {{ background: {pod_fill}; border: 1px solid {hairline}; border-radius: {pill}px; padding: 3px 12px 3px 4px; }}
scale trough {{ background: {track}; border-radius: 99px; min-height: 6px; border: none; }}
scale highlight {{ background: {acc}; border-radius: 99px; border: none; }}
scale slider {{ background: {raised}; border: 2px solid {acc}; border-radius: 99px; min-width: 16px; min-height: 16px; margin: -6px; box-shadow: none; }}
.quicklook {{ background: {bg}; }}
.quicklook .preview-text {{ font-size: 13.5px; color: {ink}; }}
.quicklook .pdf-page {{ border-radius: {r_small}px; box-shadow: 0 2px 10px rgba(0,0,0,.22); background: #ffffff; }}

/* ---- Tabs (Tok v2 pills) ---- */
.tabstrip {{ padding: 10px 12px 0 12px; }}
.tab {{
  background: {surface};
  border: 1px solid {hairline};
  border-radius: {pill}px;
  min-height: 32px;
  padding: 0 4px 0 14px;
}}
.tab:hover {{ background: {hover}; }}
.tab.current {{
  background: {primary_container};
  color: {container_ink};
  border-color: transparent;
  font-weight: 600;
}}
.tab button.round {{ min-width: 24px; min-height: 24px; color: inherit; }}
.tab button.round .sym {{ font-size: 14px; }}
.tabstrip > button.round {{ min-width: 32px; min-height: 32px; }}
.pane-dim .toolbar, .pane-dim .commandbar {{ opacity: .55; }}
button.round.drive-eject {{ min-width: 20px; min-height: 20px; padding: 0; }}
button.round.drive-eject .sym {{ font-size: 14px; }}

/* ---- Transfer Jobs ---- */
.jobs {{ margin: 8px 10px 0 10px; }}
.job {{ background: {surf_high}; border: 1px solid {hairline}; border-radius: {r_pod}px; padding: 10px 12px 10px 16px; }}
.job-title {{ font-weight: 600; }}
progressbar trough {{ background: {track}; border-radius: 99px; min-height: 6px; border: none; }}
progressbar progress {{ background: {acc}; border-radius: 99px; min-height: 6px; border: none; }}

/* ---- Banners ---- */
.banner {{ background: {wash}; border: 1px solid {hairline}; border-radius: {pill}px; margin: 0 10px 8px 10px; padding: 4px 4px 4px 16px; }}
.banner.admin {{ background: {warn_wash}; }}
.banner button {{ background: {acc}; color: {acc_ink}; border: none; box-shadow: none; border-radius: {pill}px; min-height: 30px; padding: 0 16px; font-weight: 600; }}

/* ---- Preferences & Dialogs ---- */
.pref-page {{ padding: 8px 18px 22px 18px; }}
.pref-head {{ font-weight: 700; margin: 14px 8px 2px 8px; }}
.pref-panel {{ padding: 4px 0; }}
.pref-row {{ padding: 10px 16px; min-height: 34px; }}
.small {{ font-size: 11px; }}
switch {{ background: {track}; border: none; border-radius: 99px; min-width: 44px; min-height: 24px; box-shadow: none; outline: none; }}
switch:checked {{ background: {acc}; }}
switch slider {{ background: {raised}; border-radius: 99px; min-width: 18px; min-height: 18px; margin: 3px; border: none; box-shadow: 0 1px 3px rgba(0,0,0,.25); }}
button.pill-choice {{ background: {well_fill}; border: 1px solid {hairline}; box-shadow: none; outline: none; border-radius: {pill}px; min-height: 30px; padding: 0 14px; color: {ink}; font-weight: 500; }}
button.pill-choice:hover {{ background: {acc_soft}; }}
button.pill-choice:checked {{ background: {primary_container}; color: {container_ink}; border-color: transparent; font-weight: 600; }}
button.swatch {{ border: 1px solid {hairline}; box-shadow: none; outline: none; border-radius: 99px; min-width: 24px; min-height: 24px; padding: 0; }}
dropdown > button {{ background: {well_fill}; border: 1px solid {hairline}; box-shadow: none; outline: none; border-radius: {pill}px; min-height: 30px; padding: 0 14px; color: {ink}; }}
.dialog-body {{ padding: 20px; }}
.dialog-title {{ font-size: 15px; font-weight: 700; }}
button.danger {{ background: {crit}; color: #ffffff; border: none; box-shadow: none; outline: none; border-radius: {pill}px; min-height: 34px; padding: 0 18px; font-weight: 600; }}
button.accent {{ background: {acc}; color: {acc_ink}; border: none; box-shadow: none; outline: none; border-radius: {pill}px; min-height: 34px; padding: 0 18px; font-weight: 600; }}
.dialog passwordentry {{ background: {well_fill}; border: 1px solid {hairline}; border-radius: {pill}px; min-height: 36px; padding: 0 12px; box-shadow: none; outline: none; color: {ink}; }}
.dialog passwordentry:focus-within {{ border-color: {acc}; }}
button.plain {{ background: {well_fill}; border: 1px solid {hairline}; box-shadow: none; outline: none; border-radius: {pill}px; min-height: 34px; padding: 0 18px; color: {ink}; }}
.folder-dot {{
  min-width: 8px;
  min-height: 8px;
  border-radius: 99px;
}}
.tint-accent {{ background: {acc}; }}
.tint-ocean {{ background: #2b7fff; }}
.tint-emerald {{ background: #22c55e; }}
.tint-amber {{ background: #f59e0b; }}
.tint-rose {{ background: #f43f5e; }}
.tint-violet {{ background: #8b5cf6; }}
.drop-hover {{
  background: {primary_container};
  color: {container_ink};
  box-shadow: inset 0 0 0 1.5px {acc};
  border-radius: {r_row}px;
}}
.tab.drop-hover {{
  background: {primary_container};
  color: {container_ink};
  box-shadow: inset 0 0 0 1.5px {acc};
  border-radius: {pill}px;
}}
"#
        ),
        light,
    )
}

thread_local! {
    static REAPPLY: std::cell::RefCell<Option<Rc<dyn Fn()>>> = const { std::cell::RefCell::new(None) };
}

/// Preferences changed. Files can have its own colours, set in Preferences as the old Files could.
pub fn reapply() {
    if let Some(f) = REAPPLY.with(|r| r.borrow().clone()) {
        f();
    }
}

pub fn install() {
    let Some(display) = gdk::Display::default() else { return };
    let provider = gtk::CssProvider::new();
    gtk::style_context_add_provider_for_display(
        &display,
        &provider,
        gtk::STYLE_PROVIDER_PRIORITY_USER,
    );
    let apply: Rc<dyn Fn()> = Rc::new(move || {
        let mut json: serde_json::Value = std::fs::read_to_string(config_path())
            .ok()
            .and_then(|t| serde_json::from_str(&t).ok())
            .unwrap_or(serde_json::Value::Null);
        if crate::prefs::str_of("themeSource", "shell") == "own" {
            json["mode"] = crate::prefs::str_of("ownMode", "light").into();
            json["accent"] = crate::prefs::str_of("ownAccent", "#535a92").into();
            json["radius"] = crate::prefs::int_of("ownRadius", 24).into();
        }
        let (text, light) = css(&json);
        provider.load_from_string(&text);
        if let Some(settings) = gtk::Settings::default() {
            settings.set_gtk_interface_color_scheme(if light {
                gtk::InterfaceColorScheme::Light
            } else {
                gtk::InterfaceColorScheme::Dark
            });
            let own = crate::prefs::str_of("iconTheme", "");
            let icons = if own.is_empty() {
                json["iconTheme"].as_str().unwrap_or("").to_string()
            } else {
                own
            };
            if !icons.is_empty() {
                settings.set_gtk_icon_theme_name(Some(&icons));
            }
        }
    });
    apply();
    REAPPLY.with(|r| *r.borrow_mut() = Some(apply.clone()));
    let file = gio::File::for_path(config_path());
    if let Ok(monitor) =
        file.monitor_file(gio::FileMonitorFlags::WATCH_MOVES, gio::Cancellable::NONE)
    {
        monitor.connect_changed(move |_, _, _, _| apply());
        std::mem::forget(monitor);
    }
}
