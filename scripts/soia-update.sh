#!/usr/bin/env bash
# ==============================================================================
# SOIA - Aggiornamento Guidato di SOIA, Debian, Chrome e Antigravity 2.0 (soia-update)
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

if ! ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 && ! curl -fsSIL --max-time 5 http://deb.debian.org >/dev/null 2>&1; then
  echo "[ERRORE] Nessuna connessione Internet rilevata."
  echo "         Connettiti prima al Wi-Fi cliccando su 'Wi-Fi' nella barra in basso."
  echo ""
  read -r -p "Premi Invio per chiudere..." _
  exit 1
fi

# Sincronizza subito la data via HTTP (senza TLS) PRIMA di git/apt per evitare errori certificati SSL
quick_http_time_sync() {
  if command -v curl >/dev/null 2>&1; then
    local http_date="" remote_epoch="" local_epoch="" diff=0
    for url in "http://deb.debian.org" "http://www.google.com" "http://cloudflare.com"; do
      http_date="$(curl -fsSI --max-time 5 "$url" 2>/dev/null \
        | awk 'BEGIN{IGNORECASE=1} /^date:/ {sub(/^[^:]+:[[:space:]]*/, ""); sub(/\r$/, ""); print; exit}' || true)"
      [ -n "$http_date" ] && break
    done
    if [ -n "$http_date" ]; then
      remote_epoch="$(date -u -d "$http_date" +%s 2>/dev/null || true)"
      local_epoch="$(date -u +%s 2>/dev/null || true)"
      if [ -n "$remote_epoch" ] && [ -n "$local_epoch" ]; then
        diff=$(( remote_epoch - local_epoch ))
        [ "$diff" -lt 0 ] && diff=$(( -diff ))
        if [ "$diff" -gt 5 ]; then
          echo "[INFO] Orologio di sistema fuori sincrono (${diff}s), correzione immediata..."
          sudo date -u -s "@$remote_epoch" >/dev/null 2>&1 || true
          sudo hwclock --systohc >/dev/null 2>&1 || true
        fi
      fi
    fi
  fi
}

# Configura sudo senza password per gli utenti amministratori (%sudo) su PC personale
configure_nopasswd_sudo() {
  if [ ! -f /etc/sudoers.d/soia-nopasswd ]; then
    TMP_SUDOERS="$(mktemp)"
    printf '%%sudo ALL=(ALL:ALL) NOPASSWD: ALL\n' > "$TMP_SUDOERS"
    if sudo visudo -cf "$TMP_SUDOERS" >/dev/null 2>&1; then
      sudo install -m 0440 "$TMP_SUDOERS" /etc/sudoers.d/soia-nopasswd
      echo "[OK] Sudo senza password configurato per l'utente amministratore."
    fi
    rm -f "$TMP_SUDOERS"
  fi
}

# ------------------------------------------------------------------------------
# 1. Self-update script e configurazioni SOIA dal repository GitHub
# ------------------------------------------------------------------------------
if command -v git >/dev/null 2>&1; then
  echo "[1/6] Controllo aggiornamenti SOIA (script, temi chiari e barra da GitHub)..."
  configure_nopasswd_sudo
  quick_http_time_sync

  TMP_REPO="$(mktemp -d)"
  trap 'rm -rf "$TMP_REPO"' EXIT

  if git clone --depth 1 --branch "$SOIA_REPO_BRANCH" "$SOIA_REPO_URL" "$TMP_REPO"; then
    OLD_SELF_HASH="$(sha256sum /usr/local/bin/soia-update 2>/dev/null | awk '{print $1}' || true)"

    # Aggiorna tutti gli script SOIA in /usr/local/bin
    for script_path in "$TMP_REPO"/scripts/soia-*.sh; do
      [ -f "$script_path" ] || continue
      bin_name="$(basename "$script_path" .sh)"
      sed 's/\r$//' "$script_path" | sudo tee "/usr/local/bin/$bin_name" >/dev/null
      sudo chmod +x "/usr/local/bin/$bin_name"
    done

    # Aggiorna configurazioni Wayland (sistema + /etc/skel + utente corrente)
    sudo mkdir -p \
      /etc/soia/wayland/labwc /etc/soia/wayland/waybar /etc/soia/wayland/foot \
      /etc/skel/.config/labwc /etc/skel/.config/waybar /etc/skel/.config/foot \
      /usr/share/themes/SOIA-Light/openbox-3
    mkdir -p "$HOME/.config/labwc" "$HOME/.config/waybar" "$HOME/.config/foot"

    for rel in \
      "wayland/labwc/rc.xml" \
      "wayland/labwc/autostart" \
      "wayland/labwc/themerc" \
      "wayland/waybar/config.jsonc" \
      "wayland/waybar/style.css" \
      "wayland/foot/foot.ini"; do
      src="$TMP_REPO/config/$rel"
      [ -f "$src" ] || continue
      sub="${rel#wayland/}"
      sed 's/\r$//' "$src" | sudo tee "/etc/soia/$rel" >/dev/null
      sed 's/\r$//' "$src" | sudo tee "/etc/skel/.config/$sub" >/dev/null
      sed 's/\r$//' "$src" > "$HOME/.config/$sub"
    done
    sudo chmod +x /etc/soia/wayland/labwc/autostart /etc/skel/.config/labwc/autostart
    chmod +x "$HOME/.config/labwc/autostart"

    if [ -f "$TMP_REPO/config/wayland/labwc/themerc" ]; then
      sed 's/\r$//' "$TMP_REPO/config/wayland/labwc/themerc" \
        | sudo tee /usr/share/themes/SOIA-Light/openbox-3/themerc >/dev/null
    fi

    # Installa sfondo desktop chiaro SOIA
    if [ -f "$TMP_REPO/config/wayland/wallpaper/soia-wallpaper.png" ]; then
      sudo mkdir -p /usr/share/backgrounds
      sudo install -m 0644 "$TMP_REPO/config/wayland/wallpaper/soia-wallpaper.png" \
        /usr/share/backgrounds/soia-wallpaper.png
    fi

    # Installa hook NetworkManager per sincronizzazione automatica della data online
    if [ -f "$TMP_REPO/config/networkmanager/90-soia-sync-time" ]; then
      sudo mkdir -p /etc/NetworkManager/dispatcher.d
      sed 's/\r$//' "$TMP_REPO/config/networkmanager/90-soia-sync-time" \
        | sudo tee /etc/NetworkManager/dispatcher.d/90-soia-sync-time >/dev/null
      sudo chmod 0755 /etc/NetworkManager/dispatcher.d/90-soia-sync-time
    fi

    # Applica subito la preferenza tema chiaro (Light Mode)
    if command -v gsettings >/dev/null 2>&1; then
      gsettings set org.gnome.desktop.interface color-scheme 'prefer-light' >/dev/null 2>&1 || true
      gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita' >/dev/null 2>&1 || true
    fi

    NEW_SELF_HASH="$(sha256sum /usr/local/bin/soia-update 2>/dev/null | awk '{print $1}' || true)"
    rm -rf "$TMP_REPO"
    trap - EXIT

    echo "[OK] Script, tema chiaro e configurazioni SOIA sincronizzati."

    # Se soia-update è cambiato (e non siamo già al re-exec), riavvia subito la nuova versione
    if [ "${SOIA_UPDATE_REEXEC:-0}" != "1" ] && [ -n "$NEW_SELF_HASH" ] && [ "$OLD_SELF_HASH" != "$NEW_SELF_HASH" ]; then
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

configure_nopasswd_sudo
if command -v soia-fix-keyring >/dev/null 2>&1; then
  soia-fix-keyring --reset-locked --system || true
fi

# ------------------------------------------------------------------------------
# 2. Sincronizzazione data/ora e aggiornamento pacchetti Debian
# ------------------------------------------------------------------------------
echo ""
echo "[2/6] Sincronizzazione orologio e aggiornamento sistema Debian..."
if command -v soia-sync-time >/dev/null 2>&1; then
  soia-sync-time || true
fi

sudo apt-get update
MISSING_PKGS=""
for pkg in zenity systemd-timesyncd swaybg grim wf-recorder; do
  if ! dpkg -s "$pkg" >/dev/null 2>&1; then
    MISSING_PKGS="$MISSING_PKGS $pkg"
  fi
done
if [ -n "$MISSING_PKGS" ]; then
  # shellcheck disable=SC2086
  sudo apt-get install -y $MISSING_PKGS
fi
if command -v soia-sync-time >/dev/null 2>&1; then
  soia-sync-time || true
fi
sudo apt-get upgrade -y

# ------------------------------------------------------------------------------
# 3. Installazione / aggiornamento Google Chrome (affiancato a Firefox ESR)
# ------------------------------------------------------------------------------
echo ""
echo "[3/6] Controllo Google Chrome..."
if ! command -v google-chrome-stable >/dev/null 2>&1 && ! command -v google-chrome >/dev/null 2>&1; then
  echo "[INFO] Scaricamento e installazione di Google Chrome (Firefox ESR resta disponibile)..."
  TMP_CHROME="$(mktemp -d)"
  chmod 755 "$TMP_CHROME"
  if curl -fL --progress-bar --max-time 300 "https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb" \
    -o "$TMP_CHROME/google-chrome-stable.deb"; then
    chmod 644 "$TMP_CHROME/google-chrome-stable.deb"
    if ! sudo apt-get install -y "$TMP_CHROME/google-chrome-stable.deb"; then
      sudo dpkg -i "$TMP_CHROME/google-chrome-stable.deb" || true
      sudo apt-get install -f -y || echo "[AVVISO] Installazione Google Chrome non riuscita, Firefox ESR rimane attivo."
    fi
  else
    echo "[AVVISO] Download Google Chrome non riuscito, Firefox ESR rimane attivo."
  fi
  rm -rf "$TMP_CHROME"
else
  echo "[OK] Google Chrome è già installato."
fi

# ------------------------------------------------------------------------------
# 4. Aggiornamento Antigravity 2.0 (App)
# ------------------------------------------------------------------------------
echo ""
echo "[4/6] Controllo aggiornamenti Antigravity 2.0 (App)..."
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
# 5. Aggiornamento Antigravity CLI ('agy')
# ------------------------------------------------------------------------------
echo ""
echo "[5/6] Controllo aggiornamenti Antigravity CLI ('agy')..."
if command -v agy >/dev/null 2>&1; then
  agy update 2>/dev/null || true
fi

# ------------------------------------------------------------------------------
# 6. Pulizia finale e ricarica barra/tema Wayland
# ------------------------------------------------------------------------------
echo ""
echo "[6/6] Pulizia file temporanei e applicazione tema/barra..."
sudo apt-get autoremove -y >/dev/null 2>&1 || true
sudo apt-get clean >/dev/null 2>&1 || true

# Ricarica subito sfondo, labwc e Waybar se siamo in sessione grafica
if [ -n "${WAYLAND_DISPLAY:-}" ]; then
  if command -v swaybg >/dev/null 2>&1 && [ -f /usr/share/backgrounds/soia-wallpaper.png ]; then
    pkill -x swaybg >/dev/null 2>&1 || true
    nohup swaybg -i /usr/share/backgrounds/soia-wallpaper.png -m fill >/dev/null 2>&1 &
  fi
  command -v labwc >/dev/null 2>&1 && labwc --reconfigure >/dev/null 2>&1 || true
  if command -v waybar >/dev/null 2>&1; then
    pkill -x waybar >/dev/null 2>&1 || true
    nohup waybar -c "$HOME/.config/waybar/config.jsonc" -s "$HOME/.config/waybar/style.css" >/tmp/soia-waybar.log 2>&1 &
  fi
fi

echo ""
echo "========================================================================"
echo " [OK] SOIA, Debian, Chrome e Antigravity 2.0 sono aggiornati!"
echo "      Barra in basso, tema chiaro, sync orario, keyring e sudo senza password attivi."
echo "========================================================================"
echo ""
read -r -p "Premi Invio per chiudere questa finestra..." _
