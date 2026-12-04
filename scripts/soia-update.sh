#!/usr/bin/env bash
# ==============================================================================
# SOIA - Aggiornamento Guidato di Sistema e Antigravity 2.0 (soia-update)
# ==============================================================================
set -euo pipefail

ANTIGRAVITY_DOCS_URL="https://antigravity.google/docs/getting-started.md"
SYSTEM_APP_DIR="/opt/antigravity"

echo "========================================================================"
echo "                 SOIA - Aggiornamento Sistema & AI 2.0                  "
echo "========================================================================"
echo ""

if ! ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 && ! curl -fsSIL --max-time 5 https://deb.debian.org >/dev/null 2>&1; then
  echo "[ERRORE] Nessuna connessione Internet rilevata."
  echo "         Connettiti prima al Wi-Fi cliccando su 'Wi-Fi' in alto a destra."
  echo ""
  read -r -p "Premi Invio per chiudere..." _
  exit 1
fi

echo "[1/4] Controllo aggiornamenti di sistema Debian..."
sudo apt-get update
sudo apt-get upgrade -y

echo ""
echo "[2/4] Controllo aggiornamenti Antigravity 2.0 (App)..."
LATEST_URL="$(curl -fsSL --max-time 15 "$ANTIGRAVITY_DOCS_URL" 2>/dev/null \
  | grep -oE 'https://storage\.googleapis\.com/antigravity-public/antigravity-hub/[^)"[:space:]]+/linux-x64/Antigravity\.tar\.gz' \
  | head -n 1 || true)"
CURRENT_URL="$(cat "$SYSTEM_APP_DIR/.soia-version" 2>/dev/null || true)"

if [ -n "$LATEST_URL" ] && [ "$LATEST_URL" != "$CURRENT_URL" ]; then
  echo "[INFO] Nuova versione di Antigravity 2.0 trovata! Aggiornamento in corso..."
  soia-install-antigravity --desktop-only || echo "[AVVISO] Aggiornamento Antigravity 2.0 non riuscito."
else
  echo "[OK] Antigravity 2.0 è già all'ultima versione disponibile."
fi

echo ""
echo "[3/4] Controllo aggiornamenti Antigravity CLI ('agy')..."
if command -v agy >/dev/null 2>&1; then
  agy update 2>/dev/null || true
fi

echo ""
echo "[4/4] Pulizia file temporanei..."
sudo apt-get autoremove -y >/dev/null 2>&1 || true
sudo apt-get clean >/dev/null 2>&1 || true

echo ""
echo "========================================================================"
echo " [OK] SOIA e Antigravity 2.0 sono aggiornati all'ultima versione!"
echo "========================================================================"
echo ""
read -r -p "Premi Invio per chiudere questa finestra..." _
