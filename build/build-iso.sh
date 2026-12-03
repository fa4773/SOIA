#!/usr/bin/env bash
# ==============================================================================
# SOIA v2 — Builder ISO Debian Trixie (GUI-First + Calamares Dual Boot + CLI)
# ==============================================================================
# Genera una ISO avviabile (UEFI + Legacy BIOS) basata su Debian Trixie con:
#   - Avvio diretto in sessione Live grafica (LightDM autologin + labwc + Waybar)
#   - Antigravity preinstallato di default (opzione --without-antigravity per ISO clean)
#   - Installer grafico Calamares + os-prober per Dual Boot o installazione pulita
#   - Ottimizzazioni prestazioni: SquashFS zstd, zram-tools, tastiera IT
#   - Modalità esperto Console Pura (Livello 0 CLI) sempre accessibile da GRUB
# ==============================================================================

set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

INCLUDE_ANTIGRAVITY=true
for arg in "$@"; do
  case "$arg" in
    --without-antigravity)
      INCLUDE_ANTIGRAVITY=false
      ;;
    --with-antigravity)
      INCLUDE_ANTIGRAVITY=true
      ;;
    --help|-h)
      echo "Uso: sudo ./build/build-iso.sh [--with-antigravity | --without-antigravity]"
      exit 0
      ;;
    *)
      echo "[ERRORE] Opzione sconosciuta: $arg" >&2
      exit 1
      ;;
  esac
done

WORK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$WORK_DIR/.." && pwd)"
BUILD_DIR="/tmp/soia_v2_build_iso"
OUTPUT_ISO="$WORK_DIR/soia-v2-latest-amd64.iso"

echo "========================================================================"
echo "               BUILDING SOIA v2 LINUX ISO IMAGE (DEBIAN)                "
echo "  Antigravity preinstallato nella ISO: $INCLUDE_ANTIGRAVITY"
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
  zstd \
  xorriso \
  grub-pc-bin \
  grub-efi-amd64-bin \
  dosfstools \
  mtools \
  rsync \
  curl \
  gnupg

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
  --iso-application "SOIA Autonomous OS" \
  --iso-publisher "SOIA Open Source Project" \
  --iso-volume "SOIA_V2_LIVE" \
  --memtest none \
  --win32-loader false

# ------------------------------------------------------------------------------
# 3. Lista pacchetti SOIA v2 (GUI leggera + Calamares + zram + tastiera IT)
# ------------------------------------------------------------------------------
echo "[3/6] Definizione pacchetti di sistema SOIA v2..."
mkdir -p config/package-lists
cat << 'EOF' > config/package-lists/soia-v2.list.chroot
# Kernel Linux, firmware hardware essenziale e accelerazione GPU
linux-image-amd64
firmware-linux
firmware-misc-nonfree
firmware-realtek
firmware-iwlwifi
wireless-regdb
pciutils
usbutils
mesa-va-drivers
mesa-vulkan-drivers

# Sistema base, systemd, prestazioni RAM (zram) e localizzazione italiana
systemd
systemd-sysv
dbus-user-session
sudo
ca-certificates
gnupg
zram-tools
locales
keyboard-configuration
console-setup

# Portachiavi di sistema e sblocco silenzioso PAM (Identità & Libsecret)
gnome-keyring
libpam-gnome-keyring
libsecret-1-0
libsecret-tools
libnss3

# Login grafico leggero + Desktop Wayland labwc + Barra Waybar + Wi-Fi grafico
lightdm
lightdm-gtk-greeter
labwc
xwayland
waybar
foot
firefox-esr
network-manager
network-manager-gnome
wl-clipboard
x11-xserver-utils
libgl1-mesa-dri
libegl1
libgles2
fonts-dejavu-core
pipewire
wireplumber
xdg-utils

# Installer grafico su disco (Dual Boot + Wipe) e supporto partizioni Windows/UEFI
calamares
calamares-settings-debian
os-prober
ntfs-3g
efibootmgr
grub-efi-amd64
grub-efi-amd64-bin
grub-pc-bin

# Rete, storage, cifratura LUKS e Cloud-First (rclone + git)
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
EOF

# ------------------------------------------------------------------------------
# 4. Inclusione file di configurazione, script e branding nella root Live
# ------------------------------------------------------------------------------
echo "[4/6] Copia configurazioni, script SOIA v2 e menu GRUB..."

mkdir -p \
  config/includes.chroot/etc/soia/pam \
  config/includes.chroot/etc/soia/systemd \
  config/includes.chroot/etc/soia/wayland/labwc \
  config/includes.chroot/etc/soia/wayland/waybar \
  config/includes.chroot/etc/systemd/system \
  config/includes.chroot/etc/systemd/user \
  config/includes.chroot/etc/lightdm/lightdm.conf.d \
  config/includes.chroot/etc/default/grub.d \
  config/includes.chroot/usr/share/wayland-sessions \
  config/includes.chroot/usr/local/bin \
  config/includes.chroot/usr/share/icons/hicolor/scalable/apps

# Configurazioni PAM, systemd, labwc e Waybar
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
cp "$REPO_ROOT/config/wayland/waybar/config.jsonc" \
  config/includes.chroot/etc/soia/wayland/waybar/config.jsonc
cp "$REPO_ROOT/config/wayland/waybar/style.css" \
  config/includes.chroot/etc/soia/wayland/waybar/style.css

# Logo/branding SOIA
if [ -f "$REPO_ROOT/app-icon.svg" ]; then
  cp "$REPO_ROOT/app-icon.svg" \
    config/includes.chroot/usr/share/icons/hicolor/scalable/apps/soia.svg
fi

# Script SOIA v2 installati in /usr/local/bin
cp "$REPO_ROOT/scripts/soia-session.sh" \
  config/includes.chroot/usr/local/bin/soia-session
cp "$REPO_ROOT/scripts/soia-gui.sh" \
  config/includes.chroot/usr/local/bin/soia-gui
cp "$REPO_ROOT/scripts/soia-install-antigravity.sh" \
  config/includes.chroot/usr/local/bin/soia-install-antigravity
cp "$REPO_ROOT/scripts/soia-setup-persistence.sh" \
  config/includes.chroot/usr/local/bin/soia-setup-persistence
cp "$REPO_ROOT/scripts/soia-update.sh" \
  config/includes.chroot/usr/local/bin/soia-update
cp "$REPO_ROOT/scripts/soia-install-system.sh" \
  config/includes.chroot/usr/local/bin/soia-install-system
cp "$REPO_ROOT/scripts/soia-power.sh" \
  config/includes.chroot/usr/local/bin/soia-power

# Sessione Wayland SOIA registrata per LightDM (Live + Installato)
cat << 'EOF' > config/includes.chroot/usr/share/wayland-sessions/soia-labwc.desktop
[Desktop Entry]
Name=SOIA Desktop (Wayland)
Comment=Ambiente leggero SOIA con labwc, Waybar e Antigravity
Exec=/usr/local/bin/soia-gui
Type=Application
DesktopNames=labwc;wlroots
EOF

# Autologin grafico immediato per la sessione Live (Calamares lo aggiorna su disco)
cat << 'EOF' > config/includes.chroot/etc/lightdm/lightdm.conf.d/50-soia-autologin.conf
[Seat:*]
autologin-user=soia
autologin-user-timeout=0
user-session=soia-labwc
greeter-session=lightdm-gtk-greeter
EOF

# Abilita os-prober di default per rilevare Windows / altri OS in Dual Boot
cat << 'EOF' > config/includes.chroot/etc/default/grub.d/99-soia-osprober.cfg
GRUB_DISABLE_OS_PROBER=false
EOF

# Configurazione zram (swap compressa in RAM con zstd per fluidità su 4-8 GB RAM)
cat << 'EOF' > config/includes.chroot/etc/default/zramswap
ALGO=zstd
PERCENT=50
PRIORITY=100
EOF

# Banner di login pulito per la modalità console CLI (Livello 0)
cat << 'EOF' > config/includes.chroot/etc/soia/issue
========================================================================
  SOIA v2 - Sistema Operativo Intelligenza Artificiale (Debian + agy)
  Modalita Console CLI | Utente Live predefinito: soia (password: soia)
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
  config/includes.chroot/etc/soia/wayland/waybar/config.jsonc \
  config/includes.chroot/etc/soia/wayland/waybar/style.css \
  config/includes.chroot/etc/soia/issue \
  config/includes.chroot/usr/local/bin/soia-session \
  config/includes.chroot/usr/local/bin/soia-gui \
  config/includes.chroot/usr/local/bin/soia-install-antigravity \
  config/includes.chroot/usr/local/bin/soia-setup-persistence \
  config/includes.chroot/usr/local/bin/soia-update \
  config/includes.chroot/usr/local/bin/soia-install-system \
  config/includes.chroot/usr/local/bin/soia-power

chmod +x \
  config/includes.chroot/etc/soia/wayland/labwc/autostart \
  config/includes.chroot/usr/local/bin/soia-session \
  config/includes.chroot/usr/local/bin/soia-gui \
  config/includes.chroot/usr/local/bin/soia-install-antigravity \
  config/includes.chroot/usr/local/bin/soia-setup-persistence \
  config/includes.chroot/usr/local/bin/soia-update \
  config/includes.chroot/usr/local/bin/soia-install-system \
  config/includes.chroot/usr/local/bin/soia-power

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

# 0. Hostname, lingua e tastiera italiana di default
echo "soia" > /etc/hostname
if [ -f /etc/hosts ]; then
  if grep -q '^127\.0\.1\.1' /etc/hosts; then
    sed -i 's/^127\.0\.1\.1.*/127.0.1.1\tsoia/' /etc/hosts
  else
    printf '127.0.1.1\tsoia\n' >> /etc/hosts
  fi
fi

if [ -f /etc/locale.gen ]; then
  sed -i 's/^# *it_IT.UTF-8 UTF-8/it_IT.UTF-8 UTF-8/' /etc/locale.gen
  sed -i 's/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
  locale-gen || true
  update-locale LANG=it_IT.UTF-8 || true
fi

cat << 'KB' > /etc/default/keyboard
XKBMODEL="pc105"
XKBLAYOUT="it"
XKBVARIANT=""
XKBOPTIONS=""
BACKSPACE="guess"
KB

# 1. Creazione utente Live 'soia' con gruppi hardware/rete e sudo NOPASSWD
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

# 2. Integrazione PAM per sblocco silenzioso gnome-keyring (TTY + LightDM)
for pam_file in /etc/pam.d/login /etc/pam.d/lightdm; do
  if [ -f "$pam_file" ] && ! grep -q "pam_gnome_keyring.so" "$pam_file"; then
    awk '
      /^@include common-auth/     { print; print "auth       optional     pam_gnome_keyring.so"; next }
      /^@include common-session/  { print; print "session    optional     pam_gnome_keyring.so auto_start"; next }
      /^@include common-password/ { print; print "password   optional     pam_gnome_keyring.so"; next }
      { print }
    ' "$pam_file" > "${pam_file}.soia" && mv "${pam_file}.soia" "$pam_file"
  fi
done

# 3. Servizi: LightDM grafico di default + soia-tty1 per modalità Console CLI + zramswap
systemctl set-default graphical.target >/dev/null 2>&1 || true
systemctl enable lightdm.service >/dev/null 2>&1 || true
systemctl enable zramswap.service >/dev/null 2>&1 || true
systemctl disable getty@tty1.service >/dev/null 2>&1 || true
systemctl mask getty@tty1.service >/dev/null 2>&1 || true
systemctl enable soia-tty1.service >/dev/null 2>&1 || true

# 4. Configurazione default labwc + Waybar in /etc/skel (nuovi utenti) e /home/soia
mkdir -p \
  /etc/skel/.config/labwc /home/soia/.config/labwc \
  /etc/skel/.config/waybar /home/soia/.config/waybar
cp /etc/soia/wayland/labwc/rc.xml /etc/skel/.config/labwc/rc.xml
cp /etc/soia/wayland/labwc/autostart /etc/skel/.config/labwc/autostart
cp /etc/soia/wayland/labwc/rc.xml /home/soia/.config/labwc/rc.xml
cp /etc/soia/wayland/labwc/autostart /home/soia/.config/labwc/autostart
cp /etc/soia/wayland/waybar/config.jsonc /etc/skel/.config/waybar/config.jsonc
cp /etc/soia/wayland/waybar/style.css /etc/skel/.config/waybar/style.css
cp /etc/soia/wayland/waybar/config.jsonc /home/soia/.config/waybar/config.jsonc
cp /etc/soia/wayland/waybar/style.css /home/soia/.config/waybar/style.css
chmod +x /etc/skel/.config/labwc/autostart /home/soia/.config/labwc/autostart

cat << 'SH' > /etc/skel/.bash_profile
# SOIA v2: carica ~/.bashrc e avvia Livello 0 su tty1 se in modalità console
[ -f "$HOME/.bashrc" ] && . "$HOME/.bashrc"
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"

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

# Hook opzionale (default: attivo): preinstalla Antigravity nella ISO
if [ "$INCLUDE_ANTIGRAVITY" = true ]; then
  cat << 'EOF' > config/hooks/live/02-install-antigravity.hook.chroot
#!/bin/sh
set -e
echo "[SOIA v2] Preinstallazione Antigravity nella ISO..."

mkdir -p /etc/apt/keyrings
curl -fsSL "https://us-central1-apt.pkg.dev/doc/repo-signing-key.gpg" \
  | gpg --dearmor --yes -o /etc/apt/keyrings/antigravity-repo-key.gpg

echo "deb [signed-by=/etc/apt/keyrings/antigravity-repo-key.gpg] https://us-central1-apt.pkg.dev/projects/antigravity-auto-updater-dev/ antigravity-debian main" \
  > /etc/apt/sources.list.d/antigravity.list

apt-get update -y
apt-get install -y antigravity
apt-get clean

# Wrapper di sistema con integrazione portachiavi gnome-libsecret (valido per tutti gli utenti)
cat << 'WRAP' > /usr/local/bin/antigravity-desktop
#!/usr/bin/env bash
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"
EXTRA_FLAGS="--password-store=gnome-libsecret --ozone-platform-hint=auto"
if grep -q "nomodeset" /proc/cmdline 2>/dev/null; then
  EXTRA_FLAGS="$EXTRA_FLAGS --disable-gpu"
fi
exec /usr/bin/antigravity $EXTRA_FLAGS "$@"
WRAP
chmod +x /usr/local/bin/antigravity-desktop

# Link CLI 'agy' in /usr/local/bin se fornito dal pacchetto
for candidate in \
  /usr/bin/agy \
  /usr/share/antigravity/bin/agy \
  /usr/share/antigravity/resources/app/bin/agy; do
  if [ -x "$candidate" ] && [ ! -e /usr/local/bin/agy ]; then
    ln -sf "$candidate" /usr/local/bin/agy
    break
  fi
done

cat << 'DESK' > /usr/share/applications/antigravity.desktop
[Desktop Entry]
Name=Antigravity Desktop
Comment=Ambiente agentico multi-agente Google Antigravity
Exec=/usr/local/bin/antigravity-desktop %F
Icon=/usr/share/icons/hicolor/scalable/apps/soia.svg
Terminal=false
Type=Application
Categories=Development;Utility;
DESK
EOF
  chmod +x config/hooks/live/02-install-antigravity.hook.chroot
fi

# Binary hook: garantisce che /live/vmlinuz e /live/initrd.img siano file regolari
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
# 6. Avvio live-build (con compressione SquashFS zstd per boot rapido) e output
# ------------------------------------------------------------------------------
echo "[5/6] Esecuzione live-build (debootstrap + squashfs zstd + xorriso)..."
if mksquashfs -help-all 2>&1 | grep -q "zstd"; then
  export MKSQUASHFS_OPTIONS="-comp zstd -Xcompression-level 15"
fi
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
