#!/usr/bin/env bash
# ==============================================================================
# SOIA v2 - Installer First-Boot per Antigravity 2.0 (App) e CLI (`agy`)
# ==============================================================================
# Installa di default:
#   1) Antigravity CLI (`agy`) in ~/.local/bin tramite installer ufficiale
#   2) Antigravity 2.0 App (archivio Linux x64 ufficiale da antigravity.google)
#      in /opt/antigravity (sistema) o ~/.local/share/antigravity (utente)
# Opzionale: `--ide` installa anche Antigravity IDE dal repository Debian APT.
# ==============================================================================

set -euo pipefail

LOCAL_BIN="$HOME/.local/bin"
LOCAL_SHARE="$HOME/.local/share/antigravity"
SYSTEM_APP_DIR="/opt/antigravity"
DESKTOP_DIR="$HOME/.local/share/applications"

# URL ufficiali (override via variabili d'ambiente)
ANTIGRAVITY_CLI_INSTALL_URL="${ANTIGRAVITY_CLI_INSTALL_URL:-https://antigravity.google/cli/install.sh}"
ANTIGRAVITY_DOCS_URL="${ANTIGRAVITY_DOCS_URL:-https://antigravity.google/docs/getting-started.md}"
ANTIGRAVITY_APP_FALLBACK_URL="https://storage.googleapis.com/antigravity-public/antigravity-hub/2.38.0-6251994718011392/linux-x64/Antigravity.tar.gz"
ANTIGRAVITY_APP_URL="${ANTIGRAVITY_APP_URL:-}"
ANTIGRAVITY_APT_REPO="${ANTIGRAVITY_APT_REPO:-https://us-central1-apt.pkg.dev/projects/antigravity-auto-updater-dev/ antigravity-debian main}"
ANTIGRAVITY_APT_KEY_URL="${ANTIGRAVITY_APT_KEY_URL:-https://us-central1-apt.pkg.dev/doc/repo-signing-key.gpg}"
ANTIGRAVITY_CLI_URL="${ANTIGRAVITY_CLI_URL:-}"

INSTALL_CLI=true
INSTALL_APP=true
INSTALL_IDE=false
CHECK_ONLY=false

show_help() {
  cat << 'EOF'
Uso: soia-install-antigravity [OPZIONI]

Installa Antigravity 2.0 (App desktop) e Antigravity CLI (`agy`), configurando
il portachiavi gnome-keyring/libsecret e guidando il primo login OAuth Google.

Opzioni:
  --cli-only       Installa solo Antigravity CLI (`agy`)
  --desktop-only   Installa solo Antigravity 2.0 App e il wrapper libsecret
  --ide            Installa Antigravity IDE (via APT) invece di Antigravity 2.0 App
  --check          Verifica lo stato attuale di installazione senza modificare nulla
  --help, -h       Mostra questo messaggio di aiuto
EOF
}

for arg in "$@"; do
  case "$arg" in
    --cli-only)
      INSTALL_APP=false
      ;;
    --desktop-only)
      INSTALL_CLI=false
      ;;
    --ide)
      INSTALL_APP=false
      INSTALL_IDE=true
      ;;
    --check)
      CHECK_ONLY=true
      ;;
    --help|-h)
      show_help
      exit 0
      ;;
    *)
      echo "[ERRORE] Opzione sconosciuta: $arg" >&2
      show_help >&2
      exit 1
      ;;
  esac
done

export PATH="$LOCAL_BIN:$PATH"

resolve_app_url() {
  if [ -n "$ANTIGRAVITY_APP_URL" ]; then
    echo "$ANTIGRAVITY_APP_URL"
    return 0
  fi

  local arch_slug="linux-x64"
  case "$(uname -m)" in
    aarch64|arm64) arch_slug="linux-arm" ;;
  esac

  local detected=""
  detected="$(curl -fsSL --max-time 15 "$ANTIGRAVITY_DOCS_URL" 2>/dev/null \
    | grep -oE "https://storage\.googleapis\.com/antigravity-public/antigravity-hub/[^)\"[:space:]]+/${arch_slug}/Antigravity\.tar\.gz" \
    | head -n 1 || true)"

  if [ -n "$detected" ]; then
    echo "$detected"
  else
    echo "$ANTIGRAVITY_APP_FALLBACK_URL"
  fi
}

find_app_bin() {
  local base candidate
  for base in "$SYSTEM_APP_DIR" "$LOCAL_SHARE"; do
    for candidate in \
      "$base/Antigravity" \
      "$base/antigravity" \
      "$base/Antigravity/Antigravity" \
      "$base/antigravity/antigravity"; do
      if [ -x "$candidate" ]; then
        echo "$candidate"
        return 0
      fi
    done
    if [ -d "$base" ]; then
      candidate="$(find "$base" -maxdepth 3 -type f \( -name "Antigravity" -o -name "antigravity" \) -perm -u+x 2>/dev/null | head -n 1 || true)"
      if [ -n "$candidate" ]; then
        echo "$candidate"
        return 0
      fi
    fi
  done

  if [ -x /usr/bin/antigravity ]; then
    echo "/usr/bin/antigravity"
  elif command -v antigravity >/dev/null 2>&1; then
    command -v antigravity
  fi
}

link_agy_if_found() {
  if command -v agy >/dev/null 2>&1; then
    return 0
  fi
  local candidate
  for candidate in \
    "$LOCAL_BIN/agy" \
    /usr/local/bin/agy \
    /usr/bin/agy \
    "$SYSTEM_APP_DIR/bin/agy" \
    "$LOCAL_SHARE/bin/agy"; do
    if [ -x "$candidate" ]; then
      [ "$candidate" != "$LOCAL_BIN/agy" ] && ln -sf "$candidate" "$LOCAL_BIN/agy"
      return 0
    fi
  done
}

check_installed() {
  local desktop_bin
  desktop_bin="$(find_app_bin || true)"
  echo "=== Stato installazione Antigravity ==="
  if command -v agy >/dev/null 2>&1; then
    echo " [OK] Antigravity CLI     : $(command -v agy)"
  else
    echo " [--] Antigravity CLI     : non trovato"
  fi
  if [ -n "$desktop_bin" ]; then
    echo " [OK] Antigravity 2.0 App : $desktop_bin"
  else
    echo " [--] Antigravity 2.0 App : non trovato"
  fi
  if [ -x /usr/local/bin/antigravity-desktop ] || [ -x "$LOCAL_BIN/antigravity-desktop" ]; then
    echo " [OK] Wrapper libsecret   : $(command -v antigravity-desktop || echo "$LOCAL_BIN/antigravity-desktop")"
  else
    echo " [--] Wrapper libsecret   : non configurato"
  fi
}

if [ "$CHECK_ONLY" = true ]; then
  check_installed
  exit 0
fi

# ------------------------------------------------------------------------------
# 1. Verifica connessione di rete
# ------------------------------------------------------------------------------
check_network() {
  curl -fsSIL --max-time 5 https://antigravity.google >/dev/null 2>&1 \
    || ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1
}

echo "========================================================================"
echo "       SOIA v2 - Installer Antigravity 2.0 (App) & CLI ('agy')          "
echo "========================================================================"

if ! check_network; then
  echo "[RETE] Nessuna connessione Internet rilevata."
  if command -v nmtui >/dev/null 2>&1; then
    read -r -p "Vuoi aprire 'nmtui' per connetterti al Wi-Fi/rete? [S/n] " net_ans
    case "${net_ans,,}" in
      n|no) ;;
      *) nmtui || true ;;
    esac
  fi
  if ! check_network; then
    echo "[ERRORE] Connessione Internet richiesta per scaricare Antigravity 2.0." >&2
    exit 1
  fi
fi

mkdir -p "$LOCAL_BIN" "$LOCAL_SHARE" "$DESKTOP_DIR"

ensure_path_profile() {
  local line='export PATH="$HOME/.local/bin:$PATH"'
  for rc_file in "$HOME/.profile" "$HOME/.bashrc"; do
    touch "$rc_file"
    if ! grep -Fq '.local/bin' "$rc_file"; then
      printf '\n# Aggiunto da SOIA v2 per Antigravity in spazio utente\n%s\n' "$line" >> "$rc_file"
    fi
  done
}

prepare_disk_space() {
  sudo apt-get clean >/dev/null 2>&1 || true

  local free_mb
  free_mb=$(df -Pm / | awk 'NR==2 { print $4 }')
  echo "[SPAZIO] Spazio disponibile su /: ${free_mb} MB (richiesti almeno ~900 MB per Antigravity 2.0)"

  if [ "${free_mb:-0}" -lt 950 ] && mountpoint -q /run/live/overlay 2>/dev/null; then
    sudo mount -o remount,size=75% /run/live/overlay 2>/dev/null || true
    free_mb=$(df -Pm / | awk 'NR==2 { print $4 }')
    echo "[SPAZIO] Nuovo spazio disponibile su /: ${free_mb} MB"
  fi
}

install_cli_official() {
  echo "[CLI] Installazione Antigravity CLI ('agy')..."
  if [ -n "$ANTIGRAVITY_CLI_URL" ]; then
    local tmp_dir
    tmp_dir=$(mktemp -d)
    trap 'rm -rf "$tmp_dir"' RETURN
    curl -fsSL "$ANTIGRAVITY_CLI_URL" -o "$tmp_dir/agy.pkg"
    install -m 0755 "$tmp_dir/agy.pkg" "$LOCAL_BIN/agy"
  else
    if curl -fsSL "$ANTIGRAVITY_CLI_INSTALL_URL" | bash; then
      echo "[CLI] Installer ufficiale 'agy' completato."
    else
      echo "[AVVISO] Download installer CLI da $ANTIGRAVITY_CLI_INSTALL_URL non riuscito." >&2
      return 1
    fi
  fi
}

install_antigravity_app() {
  local target_mode="${1:-system}"
  prepare_disk_space || true

  local app_url
  app_url="$(resolve_app_url)"
  echo "[APP] Download Antigravity 2.0 da:"
  echo "      $app_url"

  local tmp_dir
  tmp_dir=$(mktemp -d)
  trap 'rm -rf "$tmp_dir"' RETURN

  curl -fL --progress-bar "$app_url" -o "$tmp_dir/Antigravity.tar.gz"
  mkdir -p "$tmp_dir/extracted"
  tar -xzf "$tmp_dir/Antigravity.tar.gz" -C "$tmp_dir/extracted"

  # Determina se l'archivio ha una singola directory radice o file diretti
  local src_dir="$tmp_dir/extracted"
  local top_entries
  top_entries=$(find "$tmp_dir/extracted" -mindepth 1 -maxdepth 1 | wc -l)
  if [ "$top_entries" -eq 1 ]; then
    local only_entry
    only_entry=$(find "$tmp_dir/extracted" -mindepth 1 -maxdepth 1 -type d | head -n 1 || true)
    [ -n "$only_entry" ] && src_dir="$only_entry"
  fi

  if [ "$target_mode" = "system" ]; then
    echo "[APP] Installazione in $SYSTEM_APP_DIR..."
    sudo rm -rf "$SYSTEM_APP_DIR"
    sudo mkdir -p "$SYSTEM_APP_DIR"
    sudo cp -a "$src_dir/." "$SYSTEM_APP_DIR/"
    echo "$app_url" | sudo tee "$SYSTEM_APP_DIR/.soia-version" >/dev/null

    # Imposta SUID su chrome-sandbox se presente per sandbox Electron nativo
    local sandbox_bin
    sandbox_bin=$(sudo find "$SYSTEM_APP_DIR" -maxdepth 2 -type f -name "chrome-sandbox" 2>/dev/null | head -n 1 || true)
    if [ -n "$sandbox_bin" ]; then
      sudo chown root:root "$sandbox_bin"
      sudo chmod 4755 "$sandbox_bin"
    fi
  else
    echo "[APP] Installazione in spazio utente ($LOCAL_SHARE)..."
    rm -rf "$LOCAL_SHARE"
    mkdir -p "$LOCAL_SHARE"
    cp -a "$src_dir/." "$LOCAL_SHARE/"
    echo "$app_url" > "$LOCAL_SHARE/.soia-version"
  fi
}

install_ide_apt() {
  echo "[IDE] Configurazione repository Debian APT per Antigravity IDE..."
  sudo mkdir -p /etc/apt/keyrings
  curl -fsSL "$ANTIGRAVITY_APT_KEY_URL" \
    | sudo gpg --dearmor --yes -o /etc/apt/keyrings/antigravity-repo-key.gpg
  echo "deb [signed-by=/etc/apt/keyrings/antigravity-repo-key.gpg] $ANTIGRAVITY_APT_REPO" \
    | sudo tee /etc/apt/sources.list.d/antigravity.list >/dev/null
  sudo apt-get update -y
  sudo apt-get install -y antigravity
  sudo apt-get clean >/dev/null 2>&1 || true
}

if [ "$INSTALL_CLI" = true ]; then
  install_cli_official || true
fi

if [ "$INSTALL_APP" = true ]; then
  if sudo -n true 2>/dev/null || [ "$EUID" -eq 0 ]; then
    install_antigravity_app "system"
  else
    install_antigravity_app "user"
  fi
elif [ "$INSTALL_IDE" = true ]; then
  install_ide_apt
fi

ensure_path_profile
link_agy_if_found

# Wrapper sicuro con gnome-libsecret per Antigravity 2.0
APP_BIN="$(find_app_bin || true)"
if [ -n "$APP_BIN" ]; then
  cat << 'EOF' > "$LOCAL_BIN/antigravity-desktop"
#!/usr/bin/env bash
# Wrapper SOIA v2: avvia Antigravity 2.0 App con portachiavi di sistema
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"

EXTRA_FLAGS="--password-store=gnome-libsecret --ozone-platform-hint=auto"
if grep -q "nomodeset" /proc/cmdline 2>/dev/null; then
  EXTRA_FLAGS="$EXTRA_FLAGS --disable-gpu"
fi

for candidate in \
  /opt/antigravity/Antigravity \
  /opt/antigravity/antigravity \
  "$HOME/.local/share/antigravity/Antigravity" \
  "$HOME/.local/share/antigravity/antigravity" \
  /usr/bin/antigravity; do
  if [ -x "$candidate" ]; then
    exec "$candidate" $EXTRA_FLAGS "$@"
  fi
done

echo "[ERRORE] Binario Antigravity 2.0 non trovato." >&2
exit 1
EOF
  chmod +x "$LOCAL_BIN/antigravity-desktop"
  if sudo -n true 2>/dev/null || [ "$EUID" -eq 0 ]; then
    sudo cp "$LOCAL_BIN/antigravity-desktop" /usr/local/bin/antigravity-desktop
    sudo chmod +x /usr/local/bin/antigravity-desktop
  fi

  cat << EOF > "$DESKTOP_DIR/antigravity.desktop"
[Desktop Entry]
Name=Antigravity 2.0
Comment=Ambiente agentico Google Antigravity 2.0
Exec=$LOCAL_BIN/antigravity-desktop %F
Icon=/usr/share/icons/hicolor/scalable/apps/soia.svg
Terminal=false
Type=Application
Categories=Development;Utility;
EOF
fi

echo ""
check_installed
echo ""
