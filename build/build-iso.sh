#!/usr/bin/env bash
# ==============================================================================
# SOIA v2 — Builder ISO Debian Trixie Minimale (Livello 0 CLI + Livello 2 GUI)
# ==============================================================================
# Genera una ISO avviabile (UEFI + Legacy BIOS) basata su Debian Trixie
# senza nessuna UI intermedia Electron/Tauri, pronta per Google Antigravity
# CLI (`agy`) su tty1 e compositore Wayland `labwc` su richiesta (`soia-gui`).
# ==============================================================================

set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

WORK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$WORK_DIR/.." && pwd)"
BUILD_DIR="/tmp/soia_v2_build_iso"
OUTPUT_ISO="$WORK_DIR/soia-v2-latest-amd64.iso"

echo "========================================================================"
echo "               BUILDING SOIA v2 LINUX ISO IMAGE (DEBIAN)                "
echo "========================================================================"

if [ "$EUID" -ne 0 ]; then
  echo "[ERRORE] Esegui questo script con privilegi root: sudo ./build/build-iso.sh" >&2
  exit 1
fi

# ------------------------------------------------------------------------------
# 1. Verifica prerequisiti sull'host Debian di build
# ------------------------------------------------------------------------------
echo "[1/6] Verifica e installazione dipendenze live-build..."
apt-get update -y
apt-get install -y \
  live-build \
  debootstrap \
  squashfs-tools \
  xorriso \
  grub-pc-bin \
  grub-efi-amd64-bin \
  dosfstools \
  mtools \
  rsync \
  curl

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"

# ------------------------------------------------------------------------------
# 2. Configurazione live-build per Debian Trixie (amd64)
# ------------------------------------------------------------------------------
echo "[2/6] Configurazione ambiente live-build (Debian Trixie amd64)..."
lb config \
  --mode debian \
  --distribution trixie \
  --architectures amd64 \
  --archive-areas "main contrib non-free non-free-firmware" \
  --mirror-bootstrap http://deb.debian.org/debian/ \
  --mirror-chroot http://deb.debian.org/debian/ \
  --mirror-binary http://deb.debian.org/debian/ \
  --parent-mirror-bootstrap http://deb.debian.org/debian/ \
  --parent-mirror-chroot http://deb.debian.org/debian/ \
  --parent-mirror-binary http://deb.debian.org/debian/ \
  --bootloaders "grub-pc grub-efi" \
  --binary-images iso-hybrid \
  --iso-application "SOIA v2 Autonomous OS" \
  --iso-publisher "SOIA Open Source Project" \
  --iso-volume "SOIA_V2_LIVE" \
  --memtest none \
  --win32-loader false

# ------------------------------------------------------------------------------
# 3. Lista pacchetti minimali SOIA v2 (zero Node/Electron, zero DM pesanti)
# ------------------------------------------------------------------------------
echo "[3/6] Definizione pacchetti di sistema SOIA v2..."
mkdir -p config/package-lists
cat << 'EOF' > config/package-lists/soia-v2.list.chroot
# Kernel Linux e firmware hardware essenziale
linux-image-amd64
firmware-linux
firmware-misc-nonfree
firmware-realtek
firmware-iwlwifi
wireless-regdb
pciutils
usbutils

# Sistema base, systemd e DBus utente
systemd
systemd-sysv
dbus-user-session
sudo
ca-certificates
gnupg

# Portachiavi di sistema e sblocco silenzioso PAM (Identità & Libsecret)
gnome-keyring
libpam-gnome-keyring
libsecret-1-0
libsecret-tools
libnss3

# Livello 2 On-Demand: Compositore Wayland ultra-leggero + Browser isolato + Terminale
# Nota: usiamo systemd-logind nativo (NO seatd) per mantenere Ctrl+Alt+F2/F3 puliti
labwc
sway
xwayland
foot
firefox-esr
libgl1-mesa-dri
libegl1
libgles2
fonts-dejavu-core
pipewire
wireplumber
xdg-utils

# Rete, storage, cifratura LUKS e Cloud-First (rclone + git)
network-manager
iproute2
iputils-ping
parted
util-linux
e2fsprogs
dosfstools
btrfs-progs
cryptsetup
rsync
rclone
fuse3
git
curl
wget
tmux
jq
nano
file

# Bootloader UEFI / BIOS per installazione locale
grub-efi-amd64-bin
grub-pc-bin
EOF

# ------------------------------------------------------------------------------
# 4. Inclusione file di configurazione, script e branding nella root Live
# ------------------------------------------------------------------------------
echo "[4/6] Copia configurazioni, script SOIA v2 e menu GRUB..."

# Directory di configurazione di sistema SOIA
mkdir -p \
  config/includes.chroot/etc/soia/pam \
  config/includes.chroot/etc/soia/systemd \
  config/includes.chroot/etc/soia/wayland/labwc \
  config/includes.chroot/etc/systemd/system \
  config/includes.chroot/etc/systemd/user \
  config/includes.chroot/usr/local/bin \
  config/includes.chroot/usr/share/icons/hicolor/scalable/apps

# Configurazioni PAM, systemd e Wayland labwc
cp "$REPO_ROOT/config/pam/login-keyring" \
  config/includes.chroot/etc/soia/pam/login-keyring
cp "$REPO_ROOT/config/systemd/soia-tty1.service" \
  config/includes.chroot/etc/systemd/system/soia-tty1.service
cp "$REPO_ROOT/config/systemd/soia-rclone@.service" \
  config/includes.chroot/etc/soia/systemd/soia-rclone@.service
cp "$REPO_ROOT/config/systemd/soia-rclone@.service" \
  config/includes.chroot/etc/systemd/user/soia-rclone@.service
cp "$REPO_ROOT/config/wayland/labwc/rc.xml" \
  config/includes.chroot/etc/soia/wayland/labwc/rc.xml
cp "$REPO_ROOT/config/wayland/labwc/autostart" \
  config/includes.chroot/etc/soia/wayland/labwc/autostart

# Logo/branding SOIA
if [ -f "$REPO_ROOT/app-icon.svg" ]; then
  cp "$REPO_ROOT/app-icon.svg" \
    config/includes.chroot/usr/share/icons/hicolor/scalable/apps/soia.svg
fi

# Script SOIA v2 installati in /usr/local/bin (senza estensione .sh per comodità CLI)
cp "$REPO_ROOT/scripts/soia-session.sh" \
  config/includes.chroot/usr/local/bin/soia-session
cp "$REPO_ROOT/scripts/soia-gui.sh" \
  config/includes.chroot/usr/local/bin/soia-gui
cp "$REPO_ROOT/scripts/soia-install-antigravity.sh" \
  config/includes.chroot/usr/local/bin/soia-install-antigravity
cp "$REPO_ROOT/scripts/soia-setup-persistence.sh" \
  config/includes.chroot/usr/local/bin/soia-setup-persistence

# Banner di login pulito per agetty su tty1
cat << 'EOF' > config/includes.chroot/etc/soia/issue
========================================================================
  SOIA v2 - Sistema Operativo Intelligenza Artificiale (Debian + agy)
  Livello 0 Console CLI | Utente Live predefinito: soia (password: soia)
========================================================================

EOF

# Rimozione difensiva di eventuali fine riga CRLF
sed -i 's/\r$//' \
  config/includes.chroot/etc/soia/pam/login-keyring \
  config/includes.chroot/etc/systemd/system/soia-tty1.service \
  config/includes.chroot/etc/soia/systemd/soia-rclone@.service \
  config/includes.chroot/etc/systemd/user/soia-rclone@.service \
  config/includes.chroot/etc/soia/wayland/labwc/rc.xml \
  config/includes.chroot/etc/soia/wayland/labwc/autostart \
  config/includes.chroot/etc/soia/issue \
  config/includes.chroot/usr/local/bin/soia-session \
  config/includes.chroot/usr/local/bin/soia-gui \
  config/includes.chroot/usr/local/bin/soia-install-antigravity \
  config/includes.chroot/usr/local/bin/soia-setup-persistence

chmod +x \
  config/includes.chroot/etc/soia/wayland/labwc/autostart \
  config/includes.chroot/usr/local/bin/soia-session \
  config/includes.chroot/usr/local/bin/soia-gui \
  config/includes.chroot/usr/local/bin/soia-install-antigravity \
  config/includes.chroot/usr/local/bin/soia-setup-persistence

# Terminali di emergenza tty2-tty4 sempre disponibili con Ctrl+Alt+F2/F3/F4
for tty in tty2 tty3 tty4; do
  mkdir -p "config/includes.chroot/etc/systemd/system/getty@${tty}.service.d"
  cat << 'EOF' > "config/includes.chroot/etc/systemd/system/getty@${tty}.service.d/zz-soia-tty.conf"
[Service]
ExecStart=
ExecStart=-/sbin/agetty --noclear %I $TERM
EOF
done

# Configurazione GRUB personalizzata per UEFI / BIOS
mkdir -p config/includes.binary/boot/grub
cp "$WORK_DIR/grub/grub.cfg" config/includes.binary/boot/grub/grub.cfg
sed -i 's/\r$//' config/includes.binary/boot/grub/grub.cfg

# ------------------------------------------------------------------------------
# 5. Hook chroot e binary di live-build (.hook.chroot / .hook.binary richiesti)
# ------------------------------------------------------------------------------
mkdir -p config/hooks/live

cat << 'EOF' > config/hooks/live/01-setup-soia-v2.hook.chroot
#!/bin/sh
set -e
echo "[SOIA v2] Esecuzione hook 01-setup-soia-v2.hook.chroot..."

# 0. Hostname di sistema SOIA
echo "soia" > /etc/hostname
if [ -f /etc/hosts ]; then
  if grep -q '^127\.0\.1\.1' /etc/hosts; then
    sed -i 's/^127\.0\.1\.1.*/127.0.1.1\tsoia/' /etc/hosts
  else
    printf '127.0.1.1\tsoia\n' >> /etc/hosts
  fi
fi

# 1. Creazione utente 'soia' con gruppi hardware/rete e sudo NOPASSWD
if ! id -u soia >/dev/null 2>&1; then
  useradd -m -s /bin/bash -G sudo,audio,video soia
fi
for grp in netdev plugdev render input fuse; do
  getent group "$grp" >/dev/null 2>&1 && usermod -aG "$grp" soia || true
done
echo "soia:soia" | chpasswd
echo "root:soia" | chpasswd
echo "soia ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/soia
chmod 0440 /etc/sudoers.d/soia

# 2. Integrazione PAM per sblocco silenzioso gnome-keyring al login TTY
if [ -f /etc/pam.d/login ] && ! grep -q "pam_gnome_keyring.so" /etc/pam.d/login; then
  awk '
    /^@include common-auth/     { print; print "auth       optional     pam_gnome_keyring.so"; next }
    /^@include common-session/  { print; print "session    optional     pam_gnome_keyring.so auto_start"; next }
    /^@include common-password/ { print; print "password   optional     pam_gnome_keyring.so"; next }
    { print }
  ' /etc/pam.d/login > /etc/pam.d/login.soia && mv /etc/pam.d/login.soia /etc/pam.d/login
fi

# 3. Attivazione soia-tty1.service al posto di getty@tty1.service
systemctl disable getty@tty1.service >/dev/null 2>&1 || true
systemctl mask getty@tty1.service >/dev/null 2>&1 || true
systemctl enable soia-tty1.service >/dev/null 2>&1 || true

# 4. Configurazione default labwc e avvio Livello 0 in /etc/skel e /home/soia
mkdir -p /etc/skel/.config/labwc /home/soia/.config/labwc
cp /etc/soia/wayland/labwc/rc.xml /etc/skel/.config/labwc/rc.xml
cp /etc/soia/wayland/labwc/autostart /etc/skel/.config/labwc/autostart
cp /etc/soia/wayland/labwc/rc.xml /home/soia/.config/labwc/rc.xml
cp /etc/soia/wayland/labwc/autostart /home/soia/.config/labwc/autostart
chmod +x /etc/skel/.config/labwc/autostart /home/soia/.config/labwc/autostart

cat << 'SH' > /etc/skel/.bash_profile
# SOIA v2: carica ~/.bashrc e avvia automaticamente Livello 0 su tty1
[ -f "$HOME/.bashrc" ] && . "$HOME/.bashrc"
export PATH="$HOME/.local/bin:$PATH"

if [ -z "${WAYLAND_DISPLAY:-}" ] && [ -z "${SOIA_SESSION_ACTIVE:-}" ] && [ "$(tty 2>/dev/null || true)" = "/dev/tty1" ]; then
  if [ -x /usr/local/bin/soia-session ]; then
    exec /usr/local/bin/soia-session
  fi
fi
SH

cp /etc/skel/.bash_profile /home/soia/.bash_profile
chown -R soia:soia /home/soia
EOF
chmod +x config/hooks/live/01-setup-soia-v2.hook.chroot

# Binary hook: garantisce che /live/vmlinuz e /live/initrd.img siano file regolari
# (necessario per GRUB e compatibilità estrazione su chiavette FAT32)
cat << 'EOF' > config/hooks/live/99-fix-live-kernel.hook.binary
#!/bin/sh
set -e
echo "[SOIA v2] Verifica kernel e initrd regolari in live/..."
if [ -d live ]; then
  VMLINUZ=$(ls live/vmlinuz-* 2>/dev/null | head -n 1 || true)
  INITRD=$(ls live/initrd.img-* 2>/dev/null | head -n 1 || true)
  if [ -n "$VMLINUZ" ] && [ ! -f live/vmlinuz ]; then
    cp -f "$VMLINUZ" live/vmlinuz
  fi
  if [ -n "$INITRD" ] && [ ! -f live/initrd.img ]; then
    cp -f "$INITRD" live/initrd.img
  fi
  ls -lh live/
fi
EOF
chmod +x config/hooks/live/99-fix-live-kernel.hook.binary

# ------------------------------------------------------------------------------
# 6. Avvio live-build e salvataggio ISO finale
# ------------------------------------------------------------------------------
echo "[5/6] Esecuzione live-build (debootstrap + squashfs + xorriso)..."
lb build

if [ -f live-image-amd64.hybrid.iso ]; then
  mv live-image-amd64.hybrid.iso "$OUTPUT_ISO"
elif [ -f live-image-amd64.iso ]; then
  mv live-image-amd64.iso "$OUTPUT_ISO"
else
  echo "[ERRORE] Nessuna immagine ISO generata da live-build." >&2
  exit 1
fi

echo "[6/6] Build SOIA v2 completato!"
echo "-> $OUTPUT_ISO"
