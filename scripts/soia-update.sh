#!/usr/bin/env bash
# ==============================================================================
# SOIA - Aggiornamento Guidato di SOIA, Debian e Antigravity 2.0 (soia-update)
# ==============================================================================
set -euo pipefail

SOIA_REPO_URL="${SOIA_REPO_URL:-https://github.com/fa4773/SOIA.git}"
SOIA_REPO_BRANCH="${SOIA_REPO_BRANCH:-main}"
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

# ------------------------------------------------------------------------------
# 1. Self-update script e configurazioni SOIA dal repository GitHub
# ------------------------------------------------------------------------------
if [ "${SOIA_UPDATE_REEXEC:-0}" != "1" ] && command -v git >/dev/null 2>&1; then
  echo "[1/5] Controllo aggiornamenti SOIA (script e interfaccia da GitHub)..."
  TMP_REPO="$(mktemp -d)"
  trap 'rm -rf "$TMP_REPO"' EXIT

  if git clone --depth 1 --branch "$SOIA_REPO_BRANCH" "$SOIA_REPO_URL" "$TMP_REPO" >/dev/null 2>&1; then
    OLD_SELF_HASH="$(sha256sum /usr/local/bin/soia-update 2>/dev/null | awk '{print $1}' || true)"

    # Aggiorna tutti gli script SOIA in /usr/local/bin
    for script_path in "$TMP_REPO"/scripts/soia-*.sh; do
      [ -f "$script_path" ] || continue
      bin_name="$(basename "$script_path" .sh)"
      sed 's/\r$//' "$script_path" | sudo tee "/usr/local/bin/$bin_name" >/dev/null
      sudo chmod +x "/usr/local/bin/$bin_name"
    done

    # Aggiorna configurazioni Wayland (sistema + /etc/skel + utente corrente)
    sudo mkdir -p /etc/soia/wayland/labwc /etc/soia/wayland/waybar \
      /etc/skel/.config/labwc /etc/skel/.config/waybar
    mkdir -p "$HOME/.config/labwc" "$HOME/.config/waybar"

    for rel in \
      "wayland/labwc/rc.xml" \
      "wayland/labwc/autostart" \
      "wayland/waybar/config.jsonc" \
      "wayland/waybar/style.css"; do
      src="$TMP_REPO/config/$rel"
      [ -f "$src" ] || continue
      sub="${rel#wayland/}"
      sed 's/\r$//' "$src" | sudo tee "/etc/soia/$rel" >/dev/null
      sed 's/\r$//' "$src" | sudo tee "/etc/skel/.config/$sub" >/dev/null
      sed 's/\r$//' "$src" > "$HOME/.config/$sub"
    done
    sudo chmod +x /etc/soia/wayland/labwc/autostart /etc/skel/.config/labwc/autostart
    chmod +x "$HOME/.config/labwc/autostart"

    NEW_SELF_HASH="$(sha256sum /usr/local/bin/soia-update 2>/dev/null | awk '{print $1}' || true)"
    rm -rf "$TMP_REPO"
    trap - EXIT

    echo "[OK] Script e configurazioni SOIA sincronizzati."

    # Se soia-update è cambiato, riavvia subito la nuova versione
    if [ -n "$NEW_SELF_HASH" ] && [ "$OLD_SELF_HASH" != "$NEW_SELF_HASH" ]; then
      echo "[INFO] Avvio della nuova versione di soia-update..."
      export SOIA_UPDATE_REEXEC=1
      exec /usr/local/bin/soia-update
    fi
  else
    echo "[AVVISO] Impossibile raggiungere $SOIA_REPO_URL, continuo con gli aggiornamenti di sistema."
    rm -rf "$TMP_REPO"
    trap - EXIT
  fi
fi

# ------------------------------------------------------------------------------
# 2. Aggiornamento pacchetti Debian + dipendenze essenziali UI
# ------------------------------------------------------------------------------
echo ""
echo "[2/5] Controllo aggiornamenti di sistema Debian..."
sudo apt-get update
if ! command -v zenity >/dev/null 2>&1; then
  sudo apt-get install -y zenity
fi
sudo apt-get upgrade -y

# ------------------------------------------------------------------------------
# 3. Aggiornamento Antigravity 2.0 (App)
# ------------------------------------------------------------------------------
echo ""
echo "[3/5] Controllo aggiornamenti Antigravity 2.0 (App)..."
LATEST_URL="$(curl -fsSL --max-time 15 "$ANTIGRAVITY_DOCS_URL" 2>/dev/null \
  | grep -oE 'https://storage\.googleapis\.com/antigravity-public/antigravity-hub/[^)"[:space:]]+/linux-x64/Antigravity\.tar\.gz' \
  | head -n 1 || true)"
CURRENT_URL="$(cat "$SYSTEM_APP_DIR/.soia-version" 2>/dev/null || true)"

if [ ! -d "$SYSTEM_APP_DIR" ] || { [ -n "$LATEST_URL" ] && [ "$LATEST_URL" != "$CURRENT_URL" ]; }; then
  echo "[INFO] Nuova versione di Antigravity 2.0 trovata! Installazione/aggiornamento in corso..."
  soia-install-antigravity --desktop-only || echo "[AVVISO] Aggiornamento Antigravity 2.0 non riuscito."
else
  echo "[OK] Antigravity 2.0 è già all'ultima versione disponibile."
fi

# ------------------------------------------------------------------------------
# 4. Aggiornamento Antigravity CLI ('agy')
# ------------------------------------------------------------------------------
echo ""
echo "[4/5] Controllo aggiornamenti Antigravity CLI ('agy')..."
if command -v agy >/dev/null 2>&1; then
  agy update 2>/dev/null || true
fi

# ------------------------------------------------------------------------------
# 5. Pulizia finale
# ------------------------------------------------------------------------------
echo ""
echo "[5/5] Pulizia file temporanei..."
sudo apt-get autoremove -y >/dev/null 2>&1 || true
sudo apt-get clean >/dev/null 2>&1 || true

echo ""
echo "========================================================================"
echo " [OK] SOIA, Debian e Antigravity 2.0 sono aggiornati all'ultima versione!"
echo "      Se l'interfaccia è cambiata, riavvia la sessione per applicarla."
echo "========================================================================"
echo ""
read -r -p "Premi Invio per chiudere questa finestra..." _
