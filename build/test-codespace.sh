#!/usr/bin/env bash
# ==============================================================================
# SOIA v2 - Test ISO su GitHub Codespaces (QEMU + noVNC)
# ==============================================================================
# Uso:
#   bash build/test-codespace.sh [URL_ISO | TAG_RELEASE | RUN_ID] [--uefi]
# Esempi:
#   bash build/test-codespace.sh              # scarica l'ultima ISO v2 da GitHub Actions
#   bash build/test-codespace.sh 45805008813  # scarica l'artifact di uno specifico run
#   bash build/test-codespace.sh v2.0.0 --uefi
# ==============================================================================
set -euo pipefail

TARGET="${1:-}"
USE_UEFI=false
if [ "${1:-}" = "--uefi" ]; then
  TARGET=""
  USE_UEFI=true
elif [ "${2:-}" = "--uefi" ]; then
  USE_UEFI=true
fi

ISO_FILE="/tmp/soia-v2-test.iso"
ARTIFACT_NAME="soia-v2-latest-amd64"
ISO_ASSET_NAME="soia-v2-latest-amd64.iso"

echo "=== [1/4] Download della ISO SOIA v2 ==="
if [ -z "$TARGET" ]; then
  if ! command -v gh >/dev/null 2>&1; then
    echo "[ERRORE] 'gh' CLI non installata. Passa l'URL diretto della ISO."
    exit 1
  fi
  RUN_ID=$(gh run list --workflow="build-iso.yml" --status success -L 1 --json databaseId -q '.[0].databaseId')
  if [ -z "$RUN_ID" ]; then
    echo "[ERRORE] Nessun build riuscito trovato per build-iso.yml."
    exit 1
  fi
  echo "[INFO] Scarico artifact dell'ultimo build riuscito (Run ID: $RUN_ID)..."
  rm -f "$ISO_FILE" "/tmp/$ISO_ASSET_NAME"
  gh run download "$RUN_ID" -n "$ARTIFACT_NAME" -D /tmp
  mv "/tmp/$ISO_ASSET_NAME" "$ISO_FILE"
elif [[ "$TARGET" =~ ^[0-9]+$ ]]; then
  echo "[INFO] Scarico artifact dal Run ID: $TARGET..."
  rm -f "$ISO_FILE" "/tmp/$ISO_ASSET_NAME"
  gh run download "$TARGET" -n "$ARTIFACT_NAME" -D /tmp
  mv "/tmp/$ISO_ASSET_NAME" "$ISO_FILE"
elif [[ "$TARGET" =~ ^https?:// ]]; then
  wget -O "$ISO_FILE" "$TARGET"
else
  if ! command -v gh >/dev/null 2>&1; then
    echo "[ERRORE] Hai passato un tag ('$TARGET') ma 'gh' CLI non è installata. Passa l'URL diretto."
    exit 1
  fi
  rm -f "$ISO_FILE"
  gh release download "$TARGET" -p "*.iso" -O "$ISO_FILE"
fi

echo "=== [2/4] Verifica file scaricato ==="
ls -lh "$ISO_FILE"
FILE_SIZE_BYTES=$(stat -c%s "$ISO_FILE" 2>/dev/null || wc -c < "$ISO_FILE")
if [ "$FILE_SIZE_BYTES" -lt 52428800 ]; then
  echo "[ERRORE] Il file è più piccolo di 50 MB ($FILE_SIZE_BYTES byte)."
  exit 1
fi

echo "=== [3/4] Installazione QEMU, noVNC e websockify ==="
PKGS=(qemu-system-x86 novnc websockify)
if [ "$USE_UEFI" = true ]; then
  PKGS+=(ovmf)
fi
sudo apt-get update -y
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${PKGS[@]}"

pkill -f "qemu-system-x86_64.*-vnc :0" 2>/dev/null || true
pkill -f "websockify.*6080" 2>/dev/null || true
sleep 2

echo "=== [4/4] Avvio QEMU + noVNC ==="
QEMU_ARGS=(
  -cdrom "$ISO_FILE"
  -m 4096
  -smp 2
  -vga virtio
  -usb
  -device usb-tablet
  -vnc :0
)

if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
  echo "[INFO] KVM disponibile: attivo accelerazione hardware."
  QEMU_ARGS+=(-enable-kvm)
else
  echo "[INFO] KVM non disponibile: emulazione software."
fi

if [ "$USE_UEFI" = true ]; then
  if [ -f /usr/share/ovmf/OVMF.fd ]; then
    QEMU_ARGS+=(-bios /usr/share/ovmf/OVMF.fd)
  else
    echo "[ERRORE] /usr/share/ovmf/OVMF.fd non trovato."
    exit 1
  fi
fi

qemu-system-x86_64 "${QEMU_ARGS[@]}" >/tmp/qemu-soia.log 2>&1 &
QEMU_PID=$!

websockify --web=/usr/share/novnc 6080 localhost:5900 >/tmp/websockify-soia.log 2>&1 &
WS_PID=$!

sleep 2
if ! kill -0 "$QEMU_PID" 2>/dev/null; then
  echo "[ERRORE] QEMU si è chiuso subito. Log:"
  cat /tmp/qemu-soia.log
  exit 1
fi

echo ""
echo "========================================================================"
echo "  SOIA v2 in esecuzione su QEMU (PID $QEMU_PID) + noVNC (PID $WS_PID)"
echo "========================================================================"
echo "1. Apri la scheda 'Ports' e clicca sulla porta 6080 (Open in Browser)."
echo "2. Apri 'vnc.html' -> 'Connect' (credenziali live: soia / soia)."
echo "3. Dal Livello 0 CLI esegui 'soia-gui' per testare il Livello 2 Wayland."
echo "Per fermare tutto: pkill -f qemu-system-x86_64; pkill -f websockify"
echo "========================================================================"
