#!/usr/bin/env bash
# ==============================================================================
# SOIA - Avvio Installer Grafico su Disco (Calamares - Dual Boot / Wipe)
# ==============================================================================
set -euo pipefail

if ! command -v calamares >/dev/null 2>&1; then
  echo "[ERRORE] Calamares non trovato. Avvio il wizard testuale di fallback..."
  exec soia-setup-persistence
fi

# Consente a Calamares (eseguito come root) di connettersi a XWayland
if command -v xhost >/dev/null 2>&1 && [ -n "${DISPLAY:-}" ]; then
  xhost +SI:localuser:root >/dev/null 2>&1 || true
fi

# Avvia Calamares in modo affidabile sotto Wayland/XWayland
if [ -n "${DISPLAY:-}" ]; then
  exec sudo -E env \
    DISPLAY="$DISPLAY" \
    XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}" \
    QT_QPA_PLATFORM=xcb \
    LANG="${LANG:-it_IT.UTF-8}" \
    calamares
else
  exec sudo -E env \
    LANG="${LANG:-it_IT.UTF-8}" \
    calamares
fi
