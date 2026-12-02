#!/usr/bin/env bash
# ==============================================================================
# SOIA v2 - Installer First-Boot per Antigravity CLI (`agy`) e Desktop
# ==============================================================================
# La ISO open-source di SOIA non include binari proprietari di Antigravity.
# Questo script verifica la rete e lo spazio libero, installa:
#   1) Antigravity CLI (`agy`) in ~/.local/bin tramite installer ufficiale
#   2) Antigravity Desktop tramite repository ufficiale Debian APT (o ~/.local)
# e configura `--password-store=gnome-libsecret` + primo login OAuth Google.
# ==============================================================================

set -euo pipefail

LOCAL_BIN="$HOME/.local/bin"
LOCAL_SHARE="$HOME/.local/share/antigravity"
DESKTOP_DIR="$HOME/.local/share/applications"

# URL ufficiali (override via variabili d'ambiente)
ANTIGRAVITY_CLI_INSTALL_URL="${ANTIGRAVITY_CLI_INSTALL_URL:-https://antigravity.google/cli/install.sh}"
ANTIGRAVITY_APT_REPO="${ANTIGRAVITY_APT_REPO:-https://us-central1-apt.pkg.dev/projects/antigravity-auto-updater-dev/ antigravity-debian main}"
ANTIGRAVITY_APT_KEY_URL="${ANTIGRAVITY_APT_KEY_URL:-https://us-central1-apt.pkg.dev/doc/repo-signing-key.gpg}"
ANTIGRAVITY_CLI_URL="${ANTIGRAVITY_CLI_URL:-}"
ANTIGRAVITY_DESKTOP_URL="${ANTIGRAVITY_DESKTOP_URL:-}"

INSTALL_CLI=true
INSTALL_DESKTOP=true
CHECK_ONLY=false

show_help() {
  cat << 'EOF'
Uso: soia-install-antigravity [OPZIONI]

Installa Antigravity CLI (`agy`) e Antigravity Desktop in modalita pulita
al primo avvio, configurando il portachiavi gnome-keyring/libsecret e
guidando il primo login OAuth Google.

Opzioni:
  --cli-only       Installa solo Antigravity CLI (`agy`)
  --desktop-only   Installa solo Antigravity Desktop e il wrapper libsecret
  --check          Verifica lo stato attuale di installazione senza modificare nulla
  --help, -h       Mostra questo messaggio di aiuto
EOF
}

for arg in "$@"; do
  case "$arg" in
    --cli-only)
      INSTALL_DESKTOP=false
      ;;
    --desktop-only)
      INSTALL_CLI=false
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

find_desktop_bin() {
  if [ -x /usr/bin/antigravity ]; then
    echo "/usr/bin/antigravity"
  elif [ -x "$LOCAL_SHARE/usr/bin/antigravity" ]; then
    echo "$LOCAL_SHARE/usr/bin/antigravity"
  elif [ -x "$LOCAL_SHARE/usr/share/antigravity/antigravity" ]; then
    echo "$LOCAL_SHARE/usr/share/antigravity/antigravity"
  elif [ -x "$LOCAL_SHARE/antigravity" ]; then
    echo "$LOCAL_SHARE/antigravity"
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
    /usr/bin/agy \
    /usr/share/antigravity/bin/agy \
    /usr/share/antigravity/resources/app/bin/agy \
    "$LOCAL_SHARE/usr/bin/agy" \
    "$LOCAL_SHARE/usr/share/antigravity/bin/agy" \
    "$LOCAL_SHARE/agy"; do
    if [ -x "$candidate" ]; then
      [ "$candidate" != "$LOCAL_BIN/agy" ] && ln -sf "$candidate" "$LOCAL_BIN/agy"
      return 0
    fi
  done
}

check_installed() {
  local desktop_bin
  desktop_bin="$(find_desktop_bin || true)"
  echo "=== Stato installazione Antigravity ==="
  if command -v agy >/dev/null 2>&1; then
    echo " [OK] Antigravity CLI     : $(command -v agy)"
  else
    echo " [--] Antigravity CLI     : non trovato"
  fi
  if [ -n "$desktop_bin" ]; then
    echo " [OK] Antigravity Desktop : $desktop_bin"
  else
    echo " [--] Antigravity Desktop : non trovato"
  fi
  if [ -x "$LOCAL_BIN/antigravity-desktop" ]; then
    echo " [OK] Wrapper libsecret   : $LOCAL_BIN/antigravity-desktop"
  else
    echo " [--] Wrapper libsecret   : non configurato"
  fi
}

if [ "$CHECK_ONLY" = true ]; then
  check_installed
  exit 0
fi

# ------------------------------------------------------------------------------
# 1. Verifica connessione di rete (con aiuto nmtui se offline)
# ------------------------------------------------------------------------------
check_network() {
  curl -fsSIL --max-time 5 https://deb.debian.org >/dev/null 2>&1 \
    || ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1
}

echo "========================================================================"
echo "        SOIA v2 - Installer First-Boot Antigravity CLI & Desktop        "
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
    echo "[ERRORE] Connessione Internet richiesta per scaricare Antigravity." >&2
    exit 1
  fi
fi

mkdir -p "$LOCAL_BIN" "$LOCAL_SHARE" "$DESKTOP_DIR"

# ------------------------------------------------------------------------------
# 2. Assicura ~/.local/bin nel PATH di shell di login e interattive
# ------------------------------------------------------------------------------
ensure_path_profile() {
  local line='export PATH="$HOME/.local/bin:$PATH"'
  for rc_file in "$HOME/.profile" "$HOME/.bashrc"; do
    touch "$rc_file"
    if ! grep -Fq '.local/bin' "$rc_file"; then
      printf '\n# Aggiunto da SOIA v2 per Antigravity in spazio utente\n%s\n' "$line" >> "$rc_file"
    fi
  done
}

# ------------------------------------------------------------------------------
# 3. Controllo spazio libero su / (importante in sessione Live in RAM)
# ------------------------------------------------------------------------------
prepare_disk_space() {
  sudo apt-get clean >/dev/null 2>&1 || true

  local free_mb
  free_mb=$(df -Pm / | awk 'NR==2 { print $4 }')
  echo "[SPAZIO] Spazio disponibile su /: ${free_mb} MB (richiesti almeno ~1000 MB per Desktop)"

  if [ "${free_mb:-0}" -lt 1000 ] && mountpoint -q /run/live/overlay 2>/dev/null; then
    echo "[AVVISO] Sessione Live in RAM con spazio scrivibile limitato (${free_mb} MB)."
    read -r -p "Vuoi espandere l'overlay Live al 75% della RAM disponibile? [S/n] " exp_ans
    case "${exp_ans,,}" in
      n|no) ;;
      *)
        sudo mount -o remount,size=75% /run/live/overlay 2>/dev/null || true
        free_mb=$(df -Pm / | awk 'NR==2 { print $4 }')
        echo "[SPAZIO] Nuovo spazio disponibile su /: ${free_mb} MB"
        ;;
    esac
  fi

  if [ "${free_mb:-0}" -lt 950 ]; then
    echo "[AVVISO] Spazio libero inferiore a 950 MB (${free_mb} MB)."
    echo "         Per installare il pacchetto Desktop completo (~730 MB estratti) in Live"
    echo "         servono almeno 4 GB di RAM oppure una partizione persistente."
    read -r -p "Vuoi continuare comunque con Desktop? [s/N] " cont_ans
    case "${cont_ans,,}" in
      s|si|sì|y|yes) ;;
      *) return 1 ;;
    esac
  fi
}

# ------------------------------------------------------------------------------
# 4. Installazione ufficiale Antigravity CLI (`agy`) in spazio utente
# ------------------------------------------------------------------------------
install_cli_official() {
  echo "[CLI] Installazione Antigravity CLI ('agy') in spazio utente..."
  if [ -n "$ANTIGRAVITY_CLI_URL" ]; then
    local tmp_dir
    tmp_dir=$(mktemp -d)
    trap 'rm -rf "$tmp_dir"' RETURN
    curl -fsSL "$ANTIGRAVITY_CLI_URL" -o "$tmp_dir/agy.pkg"
    if file "$tmp_dir/agy.pkg" 2>/dev/null | grep -qiE "gzip|tar|xz"; then
      tar -xf "$tmp_dir/agy.pkg" -C "$LOCAL_SHARE"
      local found_agy
      found_agy=$(find "$LOCAL_SHARE" -type f -name "agy" -perm -u+x | head -n 1 || true)
      [ -n "$found_agy" ] && ln -sf "$found_agy" "$LOCAL_BIN/agy"
    else
      install -m 0755 "$tmp_dir/agy.pkg" "$LOCAL_BIN/agy"
    fi
  else
    if curl -fsSL "$ANTIGRAVITY_CLI_INSTALL_URL" | bash; then
      echo "[CLI] Installer ufficiale 'agy' completato."
    else
      echo "[AVVISO] Download installer CLI da $ANTIGRAVITY_CLI_INSTALL_URL non riuscito." >&2
      return 1
    fi
  fi
}

# ------------------------------------------------------------------------------
# 5. Configurazione repository APT ufficiale e installazione Antigravity Desktop
# ------------------------------------------------------------------------------
configure_apt_repo() {
  echo "[APT] Configurazione repository ufficiale Debian per Antigravity..."
  sudo mkdir -p /etc/apt/keyrings
  curl -fsSL "$ANTIGRAVITY_APT_KEY_URL" \
    | sudo gpg --dearmor --yes -o /etc/apt/keyrings/antigravity-repo-key.gpg
  echo "deb [signed-by=/etc/apt/keyrings/antigravity-repo-key.gpg] $ANTIGRAVITY_APT_REPO" \
    | sudo tee /etc/apt/sources.list.d/antigravity.list >/dev/null
  sudo apt-get update -y
}

install_desktop_apt() {
  prepare_disk_space || return 1
  configure_apt_repo
  sudo apt-get install -y antigravity
  # Libera subito i ~160 MB del file .deb dalla cache APT
  sudo apt-get clean >/dev/null 2>&1 || true
}

install_desktop_user_space() {
  local tmp_dir
  tmp_dir=$(mktemp -d)
  trap 'rm -rf "$tmp_dir"' RETURN

  if [ -n "$ANTIGRAVITY_DESKTOP_URL" ]; then
    echo "[USER] Download Antigravity Desktop..."
    curl -fsSL "$ANTIGRAVITY_DESKTOP_URL" -o "$tmp_dir/desktop.pkg"
    if file "$tmp_dir/desktop.pkg" 2>/dev/null | grep -qiE "gzip|tar|xz"; then
      tar -xf "$tmp_dir/desktop.pkg" -C "$LOCAL_SHARE"
    else
      install -m 0755 "$tmp_dir/desktop.pkg" "$LOCAL_SHARE/antigravity"
    fi
  else
    prepare_disk_space || return 1
    configure_apt_repo
    echo "[USER] Download pacchetto .deb ufficiale ed estrazione in $LOCAL_SHARE..."
    (
      cd "$tmp_dir"
      apt-get download antigravity
      dpkg-deb -x antigravity_*.deb "$LOCAL_SHARE"
    )
    if [ -x "$LOCAL_SHARE/usr/bin/antigravity" ]; then
      ln -sf "$LOCAL_SHARE/usr/bin/antigravity" "$LOCAL_BIN/antigravity"
    fi
  fi
}

# ------------------------------------------------------------------------------
# 6. Esecuzione installazione (CLI prima, poi Desktop su scelta)
# ------------------------------------------------------------------------------
if [ "$INSTALL_CLI" = true ]; then
  install_cli_official || true
fi

if [ "$INSTALL_DESKTOP" = true ]; then
  echo ""
  echo "Scegli il metodo di installazione di Antigravity Desktop (Livello 2):"
  echo "  [1] Repository ufficiale Debian (APT di sistema - consigliato, usa sudo)"
  echo "  [2] Estrazione in spazio utente (~/.local - senza installazione di sistema)"
  echo "  [3] Salta Antigravity Desktop (mantieni solo CLI 'agy' su Livello 0)"
  read -r -p "Scelta [1-3, Invio=1]: " method_choice
  method_choice="${method_choice:-1}"

  case "$method_choice" in
    2)
      install_desktop_user_space || true
      ;;
    3)
      echo "[INFO] Installazione Antigravity Desktop saltata."
      ;;
    *)
      install_desktop_apt || true
      ;;
  esac
fi

ensure_path_profile
link_agy_if_found

# ------------------------------------------------------------------------------
# 7. Wrapper sicuro con gnome-libsecret per Antigravity Desktop
# ------------------------------------------------------------------------------
if [ "$INSTALL_DESKTOP" = true ] && [ -n "$(find_desktop_bin || true)" ]; then
  cat << 'EOF' > "$LOCAL_BIN/antigravity-desktop"
#!/usr/bin/env bash
# Wrapper SOIA v2: avvia Antigravity Desktop usando il portachiavi di sistema
export PATH="$HOME/.local/bin:$PATH"

EXTRA_FLAGS="--password-store=gnome-libsecret --ozone-platform-hint=auto"
if grep -q "nomodeset" /proc/cmdline 2>/dev/null; then
  EXTRA_FLAGS="$EXTRA_FLAGS --disable-gpu"
fi

if command -v antigravity >/dev/null 2>&1; then
  exec antigravity $EXTRA_FLAGS "$@"
elif [ -x "$HOME/.local/share/antigravity/usr/bin/antigravity" ]; then
  exec "$HOME/.local/share/antigravity/usr/bin/antigravity" $EXTRA_FLAGS "$@"
elif [ -x "$HOME/.local/share/antigravity/antigravity" ]; then
  exec "$HOME/.local/share/antigravity/antigravity" $EXTRA_FLAGS "$@"
else
  echo "[ERRORE] Binario Antigravity Desktop non trovato." >&2
  exit 1
fi
EOF
  chmod +x "$LOCAL_BIN/antigravity-desktop"

  cat << EOF > "$DESKTOP_DIR/antigravity.desktop"
[Desktop Entry]
Name=Antigravity Desktop
Comment=Ambiente agentico multi-agente Google Antigravity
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

# ------------------------------------------------------------------------------
# 8. Guida al primo login OAuth Google
# ------------------------------------------------------------------------------
echo "------------------------------------------------------------------------"
echo " Configurazione OAuth Google & Portachiavi (gnome-keyring)"
echo "------------------------------------------------------------------------"
echo " Grazie a PAM + libsecret, le credenziali salvate resteranno sbloccate"
echo " automaticamente tra un riavvio e l'altro dopo il login di sistema."
echo ""

if command -v agy >/dev/null 2>&1; then
  read -r -p "Vuoi avviare ora il primo login Google OAuth con 'agy'? [S/n] " oauth_ans
  case "${oauth_ans,,}" in
    n|no)
      echo "Potrai autenticarti in qualsiasi momento eseguendo 'agy'."
      ;;
    *)
      if agy auth login 2>/dev/null; then
        echo "[OK] Autenticazione completata."
      else
        echo "[INFO] Avvio di 'agy' per completare il login interattivo..."
        agy || true
      fi
      ;;
  esac
elif [ -x "$LOCAL_BIN/antigravity-desktop" ]; then
  echo "[INFO] Antigravity Desktop installato."
  echo "       Avvia il Livello 2 con 'soia-gui' per completare il login OAuth Google."
else
  echo "[AVVISO] Antigravity non risulta ancora nel PATH corrente. Controlla l'output sopra"
  echo "         o apri una nuova shell di login con: source ~/.profile"
fi
