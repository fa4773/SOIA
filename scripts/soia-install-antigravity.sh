#!/usr/bin/env bash
# ==============================================================================
# SOIA v2 - Installer First-Boot per Antigravity CLI (`agy`) e Desktop
# ==============================================================================
# La ISO open-source di SOIA non include binari proprietari di Antigravity.
# Questo script verifica la rete, scarica e installa Antigravity CLI e Desktop
# in spazio utente (~/.local) oppure tramite repository ufficiale Debian APT,
# configura `--password-store=gnome-libsecret` e guida il login OAuth Google.
# ==============================================================================

set -euo pipefail

LOCAL_BIN="$HOME/.local/bin"
LOCAL_SHARE="$HOME/.local/share/antigravity"
DESKTOP_DIR="$HOME/.local/share/applications"

# URL ufficiali / override tramite variabili d'ambiente
ANTIGRAVITY_INSTALL_URL="${ANTIGRAVITY_INSTALL_URL:-https://antigravity.google/install.sh}"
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

Installa Antigravity CLI (`agy`) e Antigravity Desktop in modalità pulita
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

check_installed() {
  echo "=== Stato installazione Antigravity ==="
  if command -v agy >/dev/null 2>&1; then
    echo " [OK] Antigravity CLI     : $(command -v agy)"
  else
    echo " [--] Antigravity CLI     : non trovato"
  fi
  if command -v antigravity >/dev/null 2>&1 || [ -x "$LOCAL_SHARE/antigravity" ]; then
    echo " [OK] Antigravity Desktop : presente"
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
echo "        SOIA v2 — Installer First-Boot Antigravity CLI & Desktop        "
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
# 3. Installazione via spazio utente (~/.local) o repository ufficiale APT
# ------------------------------------------------------------------------------
install_via_apt_repo() {
  echo "[APT] Configurazione repository ufficiale Debian per Antigravity..."
  sudo mkdir -p /etc/apt/keyrings
  curl -fsSL "$ANTIGRAVITY_APT_KEY_URL" \
    | sudo gpg --dearmor --yes -o /etc/apt/keyrings/antigravity-repo-key.gpg
  echo "deb [signed-by=/etc/apt/keyrings/antigravity-repo-key.gpg] $ANTIGRAVITY_APT_REPO" \
    | sudo tee /etc/apt/sources.list.d/antigravity.list >/dev/null
  sudo apt-get update -y
  sudo apt-get install -y antigravity
}

install_via_user_space() {
  echo "[USER] Installazione in spazio utente ($LOCAL_BIN / $LOCAL_SHARE)..."
  local tmp_dir
  tmp_dir=$(mktemp -d)
  trap 'rm -rf "$tmp_dir"' RETURN

  if [ -n "$ANTIGRAVITY_CLI_URL" ] && [ "$INSTALL_CLI" = true ]; then
    echo "[USER] Download Antigravity CLI..."
    curl -fsSL "$ANTIGRAVITY_CLI_URL" -o "$tmp_dir/agy.pkg"
    if file "$tmp_dir/agy.pkg" 2>/dev/null | grep -qiE "gzip|tar|xz"; then
      tar -xf "$tmp_dir/agy.pkg" -C "$LOCAL_SHARE"
      local found_agy
      found_agy=$(find "$LOCAL_SHARE" -type f -name "agy" -perm -u+x | head -n 1 || true)
      [ -n "$found_agy" ] && ln -sf "$found_agy" "$LOCAL_BIN/agy"
    else
      install -m 0755 "$tmp_dir/agy.pkg" "$LOCAL_BIN/agy"
    fi
  fi

  if [ -n "$ANTIGRAVITY_DESKTOP_URL" ] && [ "$INSTALL_DESKTOP" = true ]; then
    echo "[USER] Download Antigravity Desktop..."
    curl -fsSL "$ANTIGRAVITY_DESKTOP_URL" -o "$tmp_dir/desktop.pkg"
    if file "$tmp_dir/desktop.pkg" 2>/dev/null | grep -qiE "gzip|tar|xz"; then
      tar -xf "$tmp_dir/desktop.pkg" -C "$LOCAL_SHARE"
    else
      install -m 0755 "$tmp_dir/desktop.pkg" "$LOCAL_SHARE/antigravity"
    fi
  fi

  # Se non sono stati forniti URL diretti, usa lo script di installazione ufficiale
  if [ -z "$ANTIGRAVITY_CLI_URL" ] && [ -z "$ANTIGRAVITY_DESKTOP_URL" ]; then
    echo "[USER] Scaricamento installer ufficiale da $ANTIGRAVITY_INSTALL_URL ..."
    if curl -fsSL "$ANTIGRAVITY_INSTALL_URL" -o "$tmp_dir/install.sh"; then
      PREFIX="$HOME/.local" bash "$tmp_dir/install.sh"
    else
      echo "[AVVISO] Installer rapido non raggiungibile ($ANTIGRAVITY_INSTALL_URL)."
      echo "         Provo il fallback tramite repository APT ufficiale Debian..."
      install_via_apt_repo
    fi
  fi
}

echo ""
echo "Scegli il metodo di installazione di Antigravity:"
echo "  [1] Spazio utente (~/.local) — consigliato per ISO live / USB / stateless"
echo "  [2] Repository ufficiale Debian (APT di sistema — richiede sudo)"
read -r -p "Scelta [1/2, Invio=1]: " method_choice
method_choice="${method_choice:-1}"

case "$method_choice" in
  2)
    install_via_apt_repo
    ;;
  *)
    install_via_user_space
    ;;
esac

ensure_path_profile

# ------------------------------------------------------------------------------
# 4. Wrapper sicuro con gnome-libsecret per Antigravity Desktop
# ------------------------------------------------------------------------------
if [ "$INSTALL_DESKTOP" = true ]; then
  cat << 'EOF' > "$LOCAL_BIN/antigravity-desktop"
#!/usr/bin/env bash
# Wrapper SOIA v2: avvia Antigravity Desktop usando il portachiavi di sistema
export PATH="$HOME/.local/bin:$PATH"

EXTRA_FLAGS="--password-store=gnome-libsecret --ozone-platform-hint=auto"
if grep -q "nomodeset" /proc/cmdline 2>/dev/null; then
  EXTRA_FLAGS="$EXTRA_FLAGS --disable-gpu"
fi

if [ -x "$HOME/.local/share/antigravity/antigravity" ]; then
  exec "$HOME/.local/share/antigravity/antigravity" $EXTRA_FLAGS "$@"
elif command -v antigravity >/dev/null 2>&1; then
  exec antigravity $EXTRA_FLAGS "$@"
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
# 5. Guida al primo login OAuth Google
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
else
  echo "[AVVISO] 'agy' non risulta ancora nel PATH corrente. Controlla l'output sopra"
  echo "         o apri una nuova shell di login con: source ~/.profile"
fi
