#!/usr/bin/env bash
# ==============================================================================
# SOIA v2 - Entrypoint Livello 0 (Console Pura su tty1)
# ==============================================================================
# Avviato automaticamente al login dell'utente su tty1 (~/.bash_profile).
# Gestisce:
#   - Ambiente utente, XDG_RUNTIME_DIR e portachiavi gnome-keyring (sbloccato
#     silenziosamente via PAM al login)
#   - Sincronizzazione automatica rclone/Git per il profilo Cloud-First
#   - Wizard di persistenza al primo avvio (soia-setup-persistence)
#   - Installazione pulita first-boot di Antigravity (soia-install-antigravity)
#   - Avvio diretto della sessione Antigravity CLI (`agy`) e loop di rientro
# ==============================================================================

set -u

export PATH="$HOME/.local/bin:$PATH"
export SOIA_SESSION_ACTIVE=1
SOIA_CONFIG_DIR="$HOME/.config/soia"
PERSIST_MARKER="$SOIA_CONFIG_DIR/persistence-configured"
PERSIST_MODE_FILE="$SOIA_CONFIG_DIR/persistence-mode"

mkdir -p "$SOIA_CONFIG_DIR"

# ------------------------------------------------------------------------------
# 1. Configurazione XDG_RUNTIME_DIR e DBus utente
# ------------------------------------------------------------------------------
if [ -z "${XDG_RUNTIME_DIR:-}" ]; then
  export XDG_RUNTIME_DIR="/run/user/$(id -u)"
  if [ ! -d "$XDG_RUNTIME_DIR" ]; then
    export XDG_RUNTIME_DIR="/tmp/soia-runtime-$(id -u)"
    mkdir -p "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
  fi
fi

# Avvia un bus DBus di sessione se non già esposto (utile per libsecret)
if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -S "$XDG_RUNTIME_DIR/bus" ]; then
  export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
fi

# ------------------------------------------------------------------------------
# 2. Verifica / Avvio Portachiavi di Sistema (gnome-keyring + libsecret)
# ------------------------------------------------------------------------------
init_keyring() {
  if command -v soia-fix-keyring >/dev/null 2>&1; then
    soia-fix-keyring --ensure >/dev/null 2>&1 || true
  fi
  if ! command -v gnome-keyring-daemon >/dev/null 2>&1; then
    return 0
  fi

  # Se PAM ha già sbloccato e avviato gnome-keyring al login, recuperiamo le env
  if pgrep -u "$(id -u)" -x gnome-keyring-daemon >/dev/null 2>&1; then
    eval "$(gnome-keyring-daemon --start --components=pkcs11,secrets,ssh 2>/dev/null || true)"
  else
    # Fallback sicuro (es. modalità live con autologin senza password)
    eval "$(gnome-keyring-daemon --start --components=pkcs11,secrets,ssh 2>/dev/null || true)"
  fi
  export GNOME_KEYRING_CONTROL SSH_AUTH_SOCK
}

# ------------------------------------------------------------------------------
# 3. Funzioni di stato sistema (rete, RAM, profilo persistenza)
# ------------------------------------------------------------------------------
check_network() {
  if command -v nmcli >/dev/null 2>&1; then
    local state
    state=$(nmcli -t -f STATE general 2>/dev/null || echo "unknown")
    [ "$state" = "connected" ] || [ "$state" = "connected (site only)" ] && return 0
  fi
  ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 || ping -c 1 -W 2 deb.debian.org >/dev/null 2>&1
}

get_ram_summary() {
  free -m | awk '/^Mem:/ { printf "%s MB liberi / %s MB totali (usati: %s MB)", $7, $2, $3 }'
}

get_persistence_mode() {
  if [ -f "$PERSIST_MODE_FILE" ]; then
    cat "$PERSIST_MODE_FILE"
  elif grep -q "persistence" /proc/cmdline 2>/dev/null; then
    echo "portable"
  else
    echo "non configurata"
  fi
}

# ------------------------------------------------------------------------------
# 4. Sync profilo Cloud-First (se attivo)
# ------------------------------------------------------------------------------
init_cloud_profile() {
  local mode
  mode="$(get_persistence_mode)"
  if [ "$mode" != "cloud" ]; then
    return 0
  fi

  if command -v systemctl >/dev/null 2>&1 && [ -f "$HOME/.config/rclone/rclone.conf" ]; then
    local remote
    remote=$(grep -m1 '^\[.*\]$' "$HOME/.config/rclone/rclone.conf" | tr -d '[]' || true)
    if [ -n "$remote" ]; then
      systemctl --user start "soia-rclone@${remote}.service" >/dev/null 2>&1 || true
    fi
  fi

  if [ -d "$HOME/.config/soia/dotfiles/.git" ] && check_network; then
    echo "[SOIA] Sincronizzazione configurazioni da repository Git privato..."
    git -C "$HOME/.config/soia/dotfiles" pull --ff-only >/dev/null 2>&1 || true
  fi
}

# ------------------------------------------------------------------------------
# 5. Banner di sistema Livello 0
# ------------------------------------------------------------------------------
print_banner() {
  local net_status ram_info persist_mode agy_status
  if check_network; then
    net_status="Connesso"
  else
    net_status="Offline (esegui 'nmtui' per configurare Wi-Fi/rete)"
  fi
  ram_info="$(get_ram_summary)"
  persist_mode="$(get_persistence_mode)"
  if command -v agy >/dev/null 2>&1; then
    agy_status="Installato ($(command -v agy))"
  elif command -v antigravity >/dev/null 2>&1 || [ -x "$HOME/.local/bin/antigravity-desktop" ]; then
    agy_status="Desktop installato (avvia 'soia-gui')"
  else
    agy_status="Non installato (esegui 'soia-install-antigravity')"
  fi

  clear
  echo "========================================================================"
  echo "                 SOIA v2 - Livello 0 (Console Pura CLI)                 "
  echo "========================================================================"
  echo " Utente      : $(whoami)@$(hostname) | TTY: $(tty 2>/dev/null || echo tty1)"
  echo " RAM         : $ram_info"
  echo " Rete        : $net_status"
  echo " Persistenza : $persist_mode"
  echo " Antigravity : $agy_status"
  echo "------------------------------------------------------------------------"
  echo " Comandi rapidi:"
  echo "   soia-gui                  -> Avvia Livello 2 (Wayland + Desktop + Firefox)"
  echo "   soia-setup-persistence    -> Configura Locale / USB / Cloud-First"
  echo "   soia-install-antigravity  -> Installa/aggiorna Antigravity CLI & Desktop"
  echo "   nmtui                     -> Configura Wi-Fi e connessioni di rete"
  echo "========================================================================"
  echo ""
}

# ------------------------------------------------------------------------------
# 6. Avvio guidato su kernel cmdline o first-boot
# ------------------------------------------------------------------------------
init_keyring

# Se avviato dal menu GRUB con voce Wizard / Installer
if grep -qE "(soia_installer=true|soia_setup=true)" /proc/cmdline 2>/dev/null; then
  echo "[SOIA] Rilevata richiesta di configurazione dal bootloader..."
  soia-setup-persistence || true
fi

init_cloud_profile

# First-boot: proponi configurazione persistenza se non ancora eseguita
if [ ! -f "$PERSIST_MARKER" ]; then
  print_banner
  echo "[Primo Avvio] Nessuna strategia di persistenza configurata."
  read -r -p "Vuoi avviare ora il wizard 'soia-setup-persistence'? [s/N] " ans_persist
  case "${ans_persist,,}" in
    s|si|sì|y|yes)
      soia-setup-persistence || true
      ;;
    *)
      # Creiamo un marker temporaneo nella sessione per non ripeterlo nel loop
      mkdir -p "$SOIA_CONFIG_DIR"
      echo "skipped" > "$PERSIST_MARKER"
      ;;
  esac
fi

# First-boot: proponi installazione pulita di Antigravity se `agy` manca
if ! command -v agy >/dev/null 2>&1; then
  print_banner
  echo "[First-Boot] Antigravity CLI ('agy') non è presente nel sistema."
  if ! check_network; then
    echo "[SOIA] Connessione di rete assente."
    read -r -p "Vuoi aprire 'nmtui' per connetterti al Wi-Fi adesso? [S/n] " ans_net
    case "${ans_net,,}" in
      n|no) ;;
      *) nmtui || true ;;
    esac
  fi

  if check_network; then
    read -r -p "Vuoi installare ora Antigravity CLI & Desktop? [S/n] " ans_install
    case "${ans_install,,}" in
      n|no) ;;
      *) soia-install-antigravity || true ;;
    esac
  else
    echo "[SOIA] Rete ancora non disponibile. Potrai installare in seguito con: soia-install-antigravity"
    sleep 2
  fi
fi

# ------------------------------------------------------------------------------
# 7. Loop principale Livello 0 su tty1
# ------------------------------------------------------------------------------
while true; do
  print_banner

  if command -v agy >/dev/null 2>&1; then
    echo "[SOIA] Avvio sessione Antigravity CLI (agy) su tty1..."
    echo "       (Digita exit o premi Ctrl+D per accedere al menu di controllo SOIA)"
    echo ""
    agy || echo "[SOIA] Sessione 'agy' terminata (codice uscita: $?)."
  else
    echo "[SOIA] 'agy' non installato. Usa il menu sottostante per configurare il sistema."
  fi

  echo ""
  echo "------------------------------------------------------------------------"
  echo " Menu Livello 0 - Cosa vuoi fare?"
  echo "   [1] Avvia / Rilancia Antigravity CLI (agy)"
  echo "   [2] Passa al Livello 2 - Ambiente Grafico (soia-gui)"
  echo "   [3] Configura Rete / Wi-Fi (nmtui)"
  echo "   [4] Wizard Persistenza Locale / USB / Cloud (soia-setup-persistence)"
  echo "   [5] Installa / Aggiorna Antigravity (soia-install-antigravity)"
  echo "   [6] Apri shell Bash standard"
  echo "   [7] Riavvia il sistema"
  echo "   [8] Spegni il sistema"
  echo "------------------------------------------------------------------------"
  read -r -p "Scelta [1-8, Invio=1]: " choice
  choice="${choice:-1}"

  case "$choice" in
    1)
      continue
      ;;
    2)
      soia-gui || true
      ;;
    3)
      nmtui || true
      ;;
    4)
      soia-setup-persistence || true
      ;;
    5)
      soia-install-antigravity || true
      ;;
    6)
      echo "[SOIA] Avvio shell Bash. Digita 'exit' per tornare al menu SOIA."
      bash || true
      ;;
    7)
      sudo systemctl reboot
      ;;
    8)
      sudo systemctl poweroff
      ;;
    *)
      echo "Scelta non valida."
      sleep 1
      ;;
  esac
done
