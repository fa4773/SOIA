#!/usr/bin/env bash
# ==============================================================================
# SOIA - Controllo Volume e Slider Rapido PipeWire/WirePlumber (soia-volume)
# ==============================================================================
set -euo pipefail

get_volume_pct() {
  local raw=""
  raw="$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || true)"
  if [ -z "$raw" ]; then
    echo "50"
    return
  fi
  awk '{printf "%d\n", ($2 * 100) + 0.5}' <<< "$raw"
}

is_muted() {
  wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null | grep -q '\[MUTED\]'
}

notify_waybar() {
  pkill -RTMIN+8 waybar >/dev/null 2>&1 || true
}

case "${1:-}" in
  --status)
    if ! command -v wpctl >/dev/null 2>&1; then
      echo "Vol --"
      exit 0
    fi
    if is_muted; then
      echo "Muto"
    else
      echo "Vol $(get_volume_pct)%"
    fi
    ;;
  --up)
    wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 >/dev/null 2>&1 || true
    wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+ >/dev/null 2>&1 || true
    notify_waybar
    ;;
  --down)
    wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%- >/dev/null 2>&1 || true
    notify_waybar
    ;;
  --mute)
    wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle >/dev/null 2>&1 || true
    notify_waybar
    ;;
  *)
    if ! command -v zenity >/dev/null 2>&1 || ! command -v wpctl >/dev/null 2>&1; then
      exit 0
    fi

    # Evita finestre slider duplicate
    pkill -f "zenity --scale --title=Volume SOIA" >/dev/null 2>&1 || true

    CUR="$(get_volume_pct)"
    [ "$CUR" -gt 100 ] && CUR=100
    [ "$CUR" -lt 0 ] && CUR=0

    zenity --scale \
      --title="Volume SOIA" \
      --text="Trascina per regolare il volume di sistema:" \
      --min-value=0 \
      --max-value=100 \
      --value="$CUR" \
      --step=1 \
      --print-partial \
      --width=320 2>/dev/null | while IFS= read -r val; do
        [[ "$val" =~ ^[0-9]+$ ]] || continue
        wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 >/dev/null 2>&1 || true
        wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ "${val}%" >/dev/null 2>&1 || true
        notify_waybar
      done || true
    ;;
esac
