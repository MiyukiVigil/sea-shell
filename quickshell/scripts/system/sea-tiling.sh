#!/bin/sh
# sea-shell 9.0 — Smart Tiling Recipes dispatcher for Hyprland (Super+Alt+G HUD)
# Applies clean layout presets to the active workspace's windows via hyprctl.
set -eu

recipe="${1:-split50}"
command -v hyprctl >/dev/null 2>&1 || exit 0

case "$recipe" in
    split50)
        hyprctl keyword dwindle:default_split_ratio 1.0 >/dev/null 2>&1 || true
        hyprctl dispatch layoutmsg "splitratio exact 1.0" >/dev/null 2>&1 || true
        ;;
    focus70)
        hyprctl keyword dwindle:default_split_ratio 1.35 >/dev/null 2>&1 || true
        hyprctl dispatch layoutmsg "splitratio exact 1.35" >/dev/null 2>&1 || true
        ;;
    docs30)
        hyprctl keyword dwindle:default_split_ratio 0.65 >/dev/null 2>&1 || true
        hyprctl dispatch layoutmsg "splitratio exact 0.65" >/dev/null 2>&1 || true
        ;;
    master)
        hyprctl keyword general:layout master >/dev/null 2>&1 || true
        hyprctl dispatch layoutmsg "mfact exact 0.62" >/dev/null 2>&1 || true
        ;;
    dwindle)
        hyprctl keyword general:layout dwindle >/dev/null 2>&1 || true
        ;;
    center75)
        sh "$(dirname "$0")/sea-win-layout.sh" focus >/dev/null 2>&1 || true
        ;;
    pip)
        sh "$(dirname "$0")/sea-win-layout.sh" pip >/dev/null 2>&1 || true
        ;;
    *)
        exit 1
        ;;
esac
