#!/usr/bin/env bash
# ==============================================================================
# SOIA - Aggiornamento Guidato di Sistema e Antigravity (soia-update)
# ==============================================================================
set -euo pipefail

echo "========================================================================"
echo "                   SOIA - Aggiornamento Sistema & AI                    "
echo "========================================================================"
echo ""

if ! ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 && ! curl -fsSIL --max-time 5 https://deb.debian.org >/dev/null 2>&1; then
  echo "[ERRORE] Nessuna connessione Internet rilevata."
  echo "         Connettiti prima al Wi-Fi dall'icona in alto a destra."
  echo ""
  read -r -p "Premi Invio per chiudere..." _
  exit 1
fi

echo "[1/3] Controllo aggiornamenti disponibili (Debian + Antigravity)..."
sudo apt-get update

echo ""
echo "[2/3] Installazione aggiornamenti..."
sudo apt-get upgrade -y

echo ""
echo "[3/3] Pulizia file temporanei..."
sudo apt-get autoremove -y >/dev/null 2>&1 || true
sudo apt-get clean >/dev/null 2>&1 || true

echo ""
echo "========================================================================"
echo " [OK] SOIA e Antigravity sono aggiornati all'ultima versione!"
echo "========================================================================"
echo ""
read -r -p "Premi Invio per chiudere questa finestra..." _
