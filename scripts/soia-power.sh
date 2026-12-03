#!/usr/bin/env bash
# ==============================================================================
# SOIA - Menu Rapido Spegnimento / Riavvio / Modalità Console (soia-power)
# ==============================================================================
set -euo pipefail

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
    sudo systemctl poweroff
    ;;
  2)
    sudo systemctl reboot
    ;;
  3)
    pkill -x labwc || true
    ;;
  *)
    exit 0
    ;;
esac
