#!/usr/bin/env bash
# ==============================================================================
# SOIA - Menu Rapido Spegnimento / Riavvio / Modalità Console (soia-power)
# ==============================================================================
set -euo pipefail

do_poweroff() {
  systemctl poweroff 2>/dev/null || sudo -n systemctl poweroff 2>/dev/null || sudo systemctl poweroff
}

do_reboot() {
  systemctl reboot 2>/dev/null || sudo -n systemctl reboot 2>/dev/null || sudo systemctl reboot
}

# In ambiente grafico Wayland usa un dialogo leggero senza aprire terminale
if [ -n "${WAYLAND_DISPLAY:-}" ] && command -v zenity >/dev/null 2>&1; then
  export GTK_THEME="${GTK_THEME:-Adwaita:light}"
  ACTION="$(zenity --list \
    --title="SOIA - Spegnimento" \
    --text="Scegli un'azione di sistema:" \
    --radiolist \
    --hide-header \
    --width=340 --height=240 \
    --column="" --column="Azione" \
    TRUE "Spegni il computer" \
    FALSE "Riavvia il computer" \
    FALSE "Torna alla Console CLI (Livello 0)" 2>/dev/null || true)"

  case "$ACTION" in
    "Spegni il computer")
      do_poweroff
      ;;
    "Riavvia il computer")
      do_reboot
      ;;
    "Torna alla Console CLI (Livello 0)")
      pkill -x labwc || true
      ;;
    *)
      exit 0
      ;;
  esac
  exit 0
fi

# Fallback testuale da console / terminale
clear
echo "=================================================="
echo "               SOIA - Menu Sistema                "
echo "=================================================="
echo ""
echo "  [1] Spegni il computer"
echo "  [2] Riavvia il computer"
echo "  [3] Torna alla Console CLI (Livello 0)"
echo "  [0] Annulla"
echo ""
read -r -p "Scelta [0-3]: " choice

case "${choice:-0}" in
  1)
    do_poweroff
    ;;
  2)
    do_reboot
    ;;
  3)
    pkill -x labwc || true
    ;;
  *)
    exit 0
    ;;
esac
