#!/usr/bin/env bash
# ==============================================================================
# SOIA v2 - Wizard Interattivo Strategia di Persistenza (soia-setup-persistence)
# ==============================================================================
# Permette di configurare il sistema scegliendo tra 3 profili:
#   1) Profilo Locale      : Installazione Debian su SSD/NVMe con /home standard
#                            o cifrata con LUKS2
#   2) Profilo Portatile   : Live ISO + partizione `persistence` (opz. LUKS2)
#                            con file persistence.conf
#   3) Profilo Cloud-First : RAM + Sync Online (rclone mount Google Drive +
#                            ripristino dichiarativo da repository Git privato)
# ==============================================================================

set -euo pipefail

SOIA_CONFIG_DIR="$HOME/.config/soia"
PERSIST_MARKER="$SOIA_CONFIG_DIR/persistence-configured"
PERSIST_MODE_FILE="$SOIA_CONFIG_DIR/persistence-mode"
LOCAL_BIN="$HOME/.local/bin"

mkdir -p "$SOIA_CONFIG_DIR" "$LOCAL_BIN"

show_help() {
  cat << 'EOF'
Uso: soia-setup-persistence [--status] [--help]

Wizard interattivo per scegliere e configurare la strategia di persistenza
di SOIA v2:
  1. Profilo Locale      (Disco interno / SSD NVMe USB-C, /home std o LUKS)
  2. Profilo Portatile   (Live ISO + partizione persistence cifrata su USB)
  3. Profilo Cloud-First (Stateless in RAM + rclone Google Drive + Git)

Opzioni:
  --status     Mostra il profilo di persistenza attualmente configurato
  --help, -h   Mostra questo messaggio di aiuto
EOF
}

show_status() {
  local mode="non configurata"
  [ -f "$PERSIST_MODE_FILE" ] && mode=$(cat "$PERSIST_MODE_FILE")
  echo "=== Stato Persistenza SOIA v2 ==="
  echo " Profilo salvato : $mode"
  if grep -q "persistence" /proc/cmdline 2>/dev/null; then
    echo " Kernel cmdline  : parametro 'persistence' attivo"
  fi
  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user list-units 'soia-rclone@*' --no-pager 2>/dev/null || true
  fi
}

for arg in "$@"; do
  case "$arg" in
    --status)
      show_status
      exit 0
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

mark_configured() {
  local mode="$1"
  echo "$mode" > "$PERSIST_MODE_FILE"
  date -Iseconds > "$PERSIST_MARKER"
}

# ==============================================================================
# PROFILO 1: LOCALE (Disco Interno o SSD Esterno NVMe USB-C)
# ==============================================================================
setup_local_profile() {
  echo ""
  echo "========================================================================"
  echo "   PROFILO 1 — Installazione Locale su Disco (Standard o /home LUKS2)   "
  echo "========================================================================"
  echo " Dischi rilevati:"
  lsblk -d -p -n -l -o NAME,SIZE,MODEL,TRAN | grep -v "loop" || true
  echo "------------------------------------------------------------------------"
  read -r -p "Inserisci il percorso del disco destinazione (es. /dev/nvme0n1 o /dev/sda): " TARGET_DISK

  if [ ! -b "$TARGET_DISK" ]; then
    echo "[ERRORE] Il disco '$TARGET_DISK' non esiste o non è valido." >&2
    return 1
  fi

  echo ""
  echo "ATTENZIONE: TUTTI I DATI SU $TARGET_DISK SARANNO ELIMINATI IN MODO IRREVERSIBILE!"
  read -r -p "Per procedere digita esattamente 'CONFERMA': " CONFIRM_ACTION
  if [ "$CONFIRM_ACTION" != "CONFERMA" ]; then
    echo "[ANNULLATO] Operazione annullata dall'utente."
    return 0
  fi

  echo ""
  echo "Tipo di /home da creare:"
  echo "  [1] /home cifrata con LUKS2 (consigliato — protegge portachiavi e dati)"
  echo "  [2] /home standard ext4 non cifrata"
  read -r -p "Scelta [1/2, Invio=1]: " home_enc_choice
  home_enc_choice="${home_enc_choice:-1}"
  local USE_LUKS=true
  [ "$home_enc_choice" = "2" ] && USE_LUKS=false

  echo "[1/6] Partizionamento GPT su $TARGET_DISK..."
  sudo wipefs -a "$TARGET_DISK"
  sudo parted -s "$TARGET_DISK" mklabel gpt
  # Partizione 1: EFI System Partition (512 MiB)
  sudo parted -s "$TARGET_DISK" mkpart ESP fat32 1MiB 513MiB
  sudo parted -s "$TARGET_DISK" set 1 esp on
  # Partizione 2: Sistema Debian Root (25 GiB)
  sudo parted -s "$TARGET_DISK" mkpart SOIA_ROOT ext4 513MiB 26113MiB
  # Partizione 3: /home persistente (spazio rimanente)
  sudo parted -s "$TARGET_DISK" mkpart SOIA_HOME ext4 26113MiB 100%
  sudo partprobe "$TARGET_DISK" || true
  sleep 2

  local PART_EFI PART_ROOT PART_HOME
  if [[ "$TARGET_DISK" =~ [0-9]$ ]]; then
    PART_EFI="${TARGET_DISK}p1"
    PART_ROOT="${TARGET_DISK}p2"
    PART_HOME="${TARGET_DISK}p3"
  else
    PART_EFI="${TARGET_DISK}1"
    PART_ROOT="${TARGET_DISK}2"
    PART_HOME="${TARGET_DISK}3"
  fi

  echo "[2/6] Formattazione partizioni EFI e Root..."
  sudo mkfs.vfat -F32 -n "SOIA_EFI" "$PART_EFI"
  sudo mkfs.ext4 -F -L "SOIA_ROOT" "$PART_ROOT"

  local HOME_MAPPER_DEV="$PART_HOME"
  local HOME_LUKS_UUID=""
  if [ "$USE_LUKS" = true ]; then
    echo "[3/6] Cifratura LUKS2 per /home ($PART_HOME)..."
    echo "      Inserisci la passphrase di cifratura per la tua partizione /home:"
    sudo cryptsetup luksFormat --type luks2 --label "SOIA_HOME_LUKS" "$PART_HOME"
    sudo cryptsetup open "$PART_HOME" soia_home
    HOME_MAPPER_DEV="/dev/mapper/soia_home"
    HOME_LUKS_UUID=$(sudo blkid -s UUID -o value "$PART_HOME")
  fi
  sudo mkfs.ext4 -F -L "SOIA_HOME" "$HOME_MAPPER_DEV"

  echo "[4/6] Copia del sistema SOIA v2 su disco..."
  local TARGET_MOUNT="/mnt/soia_install"
  sudo mkdir -p "$TARGET_MOUNT"
  sudo mount "$PART_ROOT" "$TARGET_MOUNT"
  sudo mkdir -p "$TARGET_MOUNT/boot/efi" "$TARGET_MOUNT/home"
  sudo mount "$PART_EFI" "$TARGET_MOUNT/boot/efi"
  sudo mount "$HOME_MAPPER_DEV" "$TARGET_MOUNT/home"

  sudo rsync -aAX --info=progress2 \
    --exclude={"/dev/*","/proc/*","/sys/*","/tmp/*","/run/*","/mnt/*","/media/*","/lost+found","/live/*"} \
    / "$TARGET_MOUNT"

  echo "[5/6] Generazione /etc/fstab e /etc/crypttab..."
  local UUID_EFI UUID_ROOT UUID_HOME
  UUID_EFI=$(sudo blkid -s UUID -o value "$PART_EFI")
  UUID_ROOT=$(sudo blkid -s UUID -o value "$PART_ROOT")
  UUID_HOME=$(sudo blkid -s UUID -o value "$HOME_MAPPER_DEV")

  sudo tee "$TARGET_MOUNT/etc/fstab" >/dev/null << EOF
# /etc/fstab generato da SOIA v2 (soia-setup-persistence)
UUID=$UUID_ROOT  /          ext4  errors=remount-ro  0  1
UUID=$UUID_EFI   /boot/efi  vfat  umask=0077         0  2
EOF

  if [ "$USE_LUKS" = true ]; then
    echo "soia_home  UUID=$HOME_LUKS_UUID  none  luks,discard" | sudo tee "$TARGET_MOUNT/etc/crypttab" >/dev/null
    echo "/dev/mapper/soia_home  /home  ext4  defaults  0  2" | sudo tee -a "$TARGET_MOUNT/etc/fstab" >/dev/null
  else
    echo "UUID=$UUID_HOME  /home  ext4  defaults  0  2" | sudo tee -a "$TARGET_MOUNT/etc/fstab" >/dev/null
  fi

  echo "[6/6] Installazione bootloader GRUB UEFI..."
  sudo mount --bind /dev "$TARGET_MOUNT/dev"
  sudo mount --bind /proc "$TARGET_MOUNT/proc"
  sudo mount --bind /sys "$TARGET_MOUNT/sys"
  sudo chroot "$TARGET_MOUNT" grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=SOIA --recheck
  sudo chroot "$TARGET_MOUNT" update-grub

  sudo umount "$TARGET_MOUNT/boot/efi" || true
  sudo umount "$TARGET_MOUNT/home" || true
  [ "$USE_LUKS" = true ] && sudo cryptsetup close soia_home || true
  sudo umount "$TARGET_MOUNT/dev" || true
  sudo umount "$TARGET_MOUNT/proc" || true
  sudo umount "$TARGET_MOUNT/sys" || true
  sudo umount "$TARGET_MOUNT" || true

  mark_configured "local"
  echo ""
  echo "[OK] Installazione locale completata! Puoi riavviare e rimuovere la chiavetta Live."
}

# ==============================================================================
# PROFILO 2: PORTATILE (Live ISO + Partizione Persistente Cifrata)
# ==============================================================================
setup_portable_profile() {
  echo ""
  echo "========================================================================"
  echo "     PROFILO 2 — Portatile (Live USB + Partizione Persistente)          "
  echo "========================================================================"

  local PERSIST_DEV
  PERSIST_DEV=$(blkid -L persistence 2>/dev/null || true)

  if [ -z "$PERSIST_DEV" ]; then
    echo "Nessuna partizione già etichettata 'persistence' rilevata."
    echo "Partizioni disponibili:"
    lsblk -p -n -l -o NAME,SIZE,FSTYPE,LABEL,MODEL | grep -v "loop" || true
    echo "------------------------------------------------------------------------"
    read -r -p "Inserisci la partizione da formattare come 'persistence' (es. /dev/sdb3): " TARGET_PART
    if [ ! -b "$TARGET_PART" ]; then
      echo "[ERRORE] Partizione '$TARGET_PART' non valida." >&2
      return 1
    fi
    echo "ATTENZIONE: Tutti i dati su $TARGET_PART verranno cancellati!"
    read -r -p "Digita 'CONFERMA' per formattare $TARGET_PART: " p_confirm
    if [ "$p_confirm" != "CONFERMA" ]; then
      echo "[ANNULLATO] Operazione annullata."
      return 0
    fi

    read -r -p "Vuoi cifrare la partizione persistente con LUKS2? [S/n] " enc_ans
    if [[ ! "${enc_ans,,}" =~ ^(n|no)$ ]]; then
      sudo cryptsetup luksFormat --type luks2 --label "persistence" "$TARGET_PART"
      sudo cryptsetup open "$TARGET_PART" soia_persist
      sudo mkfs.ext4 -F -L "persistence" /dev/mapper/soia_persist
      PERSIST_DEV="/dev/mapper/soia_persist"
    else
      sudo mkfs.ext4 -F -L "persistence" "$TARGET_PART"
      PERSIST_DEV="$TARGET_PART"
    fi
  else
    echo "[OK] Rilevata partizione persistence esistente: $PERSIST_DEV"
  fi

  local MOUNT_PT="/mnt/soia-persistence"
  sudo mkdir -p "$MOUNT_PT"
  if ! mountpoint -q "$MOUNT_PT"; then
    sudo mount "$PERSIST_DEV" "$MOUNT_PT"
  fi

  echo ""
  echo "Scegli cosa rendere persistente in persistence.conf:"
  echo "  [1] Selettivo (consigliato): /home, reti NetworkManager, chiavi & profili"
  echo "  [2] Completo (/ union): salva l'intero filesystem"
  read -r -p "Scelta [1/2, Invio=1]: " pconf_choice
  pconf_choice="${pconf_choice:-1}"

  if [ "$pconf_choice" = "2" ]; then
    echo "/ union" | sudo tee "$MOUNT_PT/persistence.conf" >/dev/null
  else
    sudo tee "$MOUNT_PT/persistence.conf" >/dev/null << 'EOF'
/home
/etc/NetworkManager/system-connections
/etc/ssh
EOF
  fi

  local uid gid
  uid=$(id -u)
  gid=$(id -g)
  sudo mkdir -p "$MOUNT_PT/home/$(whoami)/.config/soia" \
    "$MOUNT_PT/home/$(whoami)/.local" \
    "$MOUNT_PT/home/$(whoami)/.mozilla"
  sudo chown -R "${uid}:${gid}" "$MOUNT_PT/home/$(whoami)"

  sudo umount "$MOUNT_PT" || true
  [ "$PERSIST_DEV" = "/dev/mapper/soia_persist" ] && sudo cryptsetup close soia_persist || true

  mark_configured "portable"
  echo ""
  echo "[OK] Persistenza portatile configurata! Al prossimo avvio seleziona nel GRUB:"
  echo "     'Avvia SOIA v2 Live con Persistenza (USB / LUKS)'."
}

# ==============================================================================
# PROFILO 3: CLOUD-FIRST / STATELESS (RAM + rclone Google Drive + Git)
# ==============================================================================
setup_cloud_profile() {
  echo ""
  echo "========================================================================"
  echo "   PROFILO 3 — Cloud-First / Stateless (RAM + Google Drive + Git)       "
  echo "========================================================================"
  echo " Il sistema resta pulito in RAM. Workspace su Google Drive (rclone) e"
  echo " configurazioni/pacchetti ripristinati da repository Git privato."
  echo ""

  if ! command -v rclone >/dev/null 2>&1; then
    echo "[ERRORE] 'rclone' non è installato nel sistema." >&2
    return 1
  fi

  local REMOTE_NAME="gdrive"
  read -r -p "Nome del remote rclone da usare/configurare [Invio=gdrive]: " input_remote
  REMOTE_NAME="${input_remote:-gdrive}"

  if ! rclone listremotes 2>/dev/null | grep -qx "${REMOTE_NAME}:"; then
    echo "[rclone] Avvio configurazione guidata per creare il remote '$REMOTE_NAME'..."
    echo "         Suggerimento: scegli 'drive' (Google Drive) quando richiesto."
    rclone config
  else
    echo "[OK] Remote rclone '${REMOTE_NAME}:' già presente."
  fi

  # Installa il template systemd utente se non ancora presente
  mkdir -p "$HOME/.config/systemd/user" "$HOME/Cloud/$REMOTE_NAME"
  if [ -f /etc/soia/systemd/soia-rclone@.service ]; then
    cp /etc/soia/systemd/soia-rclone@.service "$HOME/.config/systemd/user/soia-rclone@.service"
  fi

  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user daemon-reload || true
    systemctl --user enable --now "soia-rclone@${REMOTE_NAME}.service" || {
      echo "[AVVISO] Impossibile avviare il servizio systemd --user in questa sessione."
      echo "         Puoi montare manualmente con: rclone mount ${REMOTE_NAME}: ~/Cloud/${REMOTE_NAME} --daemon"
    }
  fi

  echo ""
  read -r -p "URL del repository Git privato per dotfiles/configurazioni (opzionale, Invio per saltare): " GIT_REPO
  if [ -n "$GIT_REPO" ]; then
    local DOTFILES_DIR="$SOIA_CONFIG_DIR/dotfiles"
    echo "$GIT_REPO" > "$SOIA_CONFIG_DIR/cloud-repo-url"
    if [ -d "$DOTFILES_DIR/.git" ]; then
      git -C "$DOTFILES_DIR" pull --ff-only || true
    else
      git clone "$GIT_REPO" "$DOTFILES_DIR" || echo "[AVVISO] Clone fallito, controlla credenziali SSH/HTTPS."
    fi

    # Se il repo contiene un file packages.txt o install.sh dichiarativo, applicalo
    if [ -f "$DOTFILES_DIR/packages.txt" ]; then
      echo "[Cloud-First] Rilevato packages.txt nel repository Git."
      read -r -p "Vuoi installare i pacchetti elencati via apt? [s/N] " pkg_ans
      if [[ "${pkg_ans,,}" =~ ^(s|si|sì|y|yes)$ ]]; then
        xargs -a "$DOTFILES_DIR/packages.txt" sudo apt-get install -y || true
      fi
    fi
    if [ -x "$DOTFILES_DIR/restore.sh" ]; then
      echo "[Cloud-First] Esecuzione script dichiarativo restore.sh..."
      bash "$DOTFILES_DIR/restore.sh" || true
    fi
  fi

  # Crea comando helper per sincronizzazione rapida
  cat << 'EOF' > "$LOCAL_BIN/soia-cloud-sync"
#!/usr/bin/env bash
set -euo pipefail
DOTFILES_DIR="$HOME/.config/soia/dotfiles"
if [ -d "$DOTFILES_DIR/.git" ]; then
  git -C "$DOTFILES_DIR" status -s
  git -C "$DOTFILES_DIR" add -A
  git -C "$DOTFILES_DIR" commit -m "SOIA sync $(date -Iseconds)" || true
  git -C "$DOTFILES_DIR" push || true
else
  echo "Nessun repository dotfiles configurato in $DOTFILES_DIR."
fi
EOF
  chmod +x "$LOCAL_BIN/soia-cloud-sync"

  mark_configured "cloud"
  echo ""
  echo "[OK] Profilo Cloud-First configurato!"
  echo "     Workspace cloud : $HOME/Cloud/$REMOTE_NAME"
  echo "     Sync dotfiles   : soia-cloud-sync"
}

# ==============================================================================
# MENU PRINCIPALE WIZARD
# ==============================================================================
clear
echo "========================================================================"
echo "           SOIA v2 — Wizard Strategia di Persistenza & Storage          "
echo "========================================================================"
echo " Scegli come salvare i tuoi dati, portachiavi e configurazioni:"
echo ""
echo "   [1] Profilo Locale (Disco Interno o SSD Esterno NVMe USB-C)"
echo "       -> Installa Debian su partizione dedicata (/home std o cifrata LUKS)"
echo ""
echo "   [2] Profilo Portatile (Live ISO + Partizione Persistente Cifrata)"
echo "       -> Sistema live su USB + partizione 'persistence' per /home e profili"
echo ""
echo "   [3] Profilo Cloud-First / Stateless (RAM + Sync Online)"
echo "       -> Avvio pulito in RAM + Google Drive (rclone) + ripristino Git"
echo ""
echo "   [0] Esci senza modificare"
echo "------------------------------------------------------------------------"
read -r -p "Scelta [0-3]: " wizard_choice

case "$wizard_choice" in
  1) setup_local_profile ;;
  2) setup_portable_profile ;;
  3) setup_cloud_profile ;;
  0) echo "Uscita dal wizard." ;;
  *) echo "Scelta non valida." >&2; exit 1 ;;
esac
