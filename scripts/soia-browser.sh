#!/usr/bin/env bash
# ==============================================================================
# SOIA v2 - Launcher Browser predefinito (Google Chrome con fallback Firefox ESR)
# ==============================================================================
set -euo pipefail

export MOZ_ENABLE_WAYLAND=1

if command -v google-chrome-stable >/dev/null 2>&1; then
  exec google-chrome-stable \
    --password-store=gnome-libsecret \
    --ozone-platform-hint=auto \
    "$@"
elif command -v google-chrome >/dev/null 2>&1; then
  exec google-chrome \
    --password-store=gnome-libsecret \
    --ozone-platform-hint=auto \
    "$@"
elif command -v firefox-esr >/dev/null 2>&1; then
  exec firefox-esr "$@"
elif command -v firefox >/dev/null 2>&1; then
  exec firefox "$@"
else
  echo "[SOIA] Nessun browser installato (Chrome o Firefox ESR)." >&2
  exit 1
fi
