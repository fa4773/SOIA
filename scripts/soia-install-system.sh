#!/usr/bin/env bash
# ==============================================================================
# SOIA - Avvio Installer Grafico su Disco (Calamares - Dual Boot / Wipe)
# ==============================================================================
# Esegue un controllo pre-volo (read-only) per rilevare i blocchi più comuni
# del Dual Boot con Windows (BitLocker, Avvio Rapido/Ibernazione NTFS,
# controller Intel VMD/RST in BIOS) e salva il log completo di Calamares per
# mostrare eventuali errori in modo chiaro.
# ==============================================================================
set -u

LOG_FILE="/tmp/soia-calamares.log"

if ! command -v calamares >/dev/null 2>&1; then
  echo "[ERRORE] Calamares non trovato. Avvio il wizard testuale di fallback..."
  exec soia-setup-persistence
fi

# ------------------------------------------------------------------------------
# 1. Pre-check automatico Dual Boot Windows / Dischi interni (100% read-only)
# ------------------------------------------------------------------------------
WARNINGS=""

# 1a. Verifica presenza di almeno un disco interno non-USB (rileva Intel VMD/RST)
INTERNAL_DISKS="$(lsblk -dpno NAME,TRAN,TYPE 2>/dev/null | awk '$3 == "disk" && $2 != "usb" && $1 !~ /\/dev\/(loop|zram|sr)/ { print $1 }')"
if [ -z "$INTERNAL_DISKS" ]; then
  WARNINGS="${WARNINGS}• Nessun disco interno rilevato (SSD/NVMe invisibile).\n  Sui PC MSI/Intel questo accade spesso quando nel BIOS è attivo 'Intel VMD' o 'RAID/RST'.\n  Disabilita VMD (o imposta SATA/NVMe su AHCI) nel BIOS.\n\n"
fi

# 1b. Verifica BitLocker / Crittografia dispositivo Windows
BITLOCKER_PARTS="$(sudo blkid 2>/dev/null | grep -i 'TYPE="BitLocker"' | cut -d: -f1 || true)"
if [ -n "$BITLOCKER_PARTS" ]; then
  WARNINGS="${WARNINGS}• Rilevata crittografia Windows BitLocker su:\n  ${BITLOCKER_PARTS}\n  Calamares non può ridimensionare partizioni cifrate con BitLocker.\n  Soluzione: avvia Windows, disattiva BitLocker (oppure riduci C: da 'Gestione Disco' lasciando spazio Non allocato) e riprova.\n\n"
fi

# 1c. Verifica Avvio Rapido / Ibernazione Windows su partizioni NTFS (read-only)
if command -v ntfs-3g.probe >/dev/null 2>&1; then
  HIBERNATED_PARTS=""
  for part in $(sudo blkid -t TYPE=ntfs -o device 2>/dev/null || true); do
    sudo ntfs-3g.probe --readwrite "$part" >/dev/null 2>&1
    rc=$?
    if [ "$rc" -eq 14 ] || [ "$rc" -eq 13 ]; then
      HIBERNATED_PARTS="${HIBERNATED_PARTS} ${part}"
    fi
  done
  if [ -n "$HIBERNATED_PARTS" ]; then
    WARNINGS="${WARNINGS}• Rilevato Avvio Rapido (Ibernazione) Windows attivo su:${HIBERNATED_PARTS}\n  Windows lascia il disco bloccato e impedisce il ridimensionamento automatico ('Installa accanto a Windows').\n  Soluzione consigliata:\n   1) Avvia Windows, apri Prompt dei comandi (Admin) ed esegui: powercfg /h off\n   2) Ancora più sicuro: in Windows apri 'Gestione Disco', riduci C: di 40-60 GB lasciando spazio 'Non allocato', poi riavvia su SOIA.\n\n"
  fi
fi

# Mostra avviso grafico se sono stati rilevati potenziali blocchi
if [ -n "$WARNINGS" ] && command -v zenity >/dev/null 2>&1 && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
  zenity --question \
    --title="SOIA — Controllo Pre-Installazione Dual Boot" \
    --width=560 \
    --ok-label="Apri comunque Calamares" \
    --cancel-label="Annulla" \
    --text="Attenzione: rilevati possibili ostacoli al Dual Boot con Windows:\n\n${WARNINGS}Vuoi aprire comunque l'installer Calamares?" 2>/dev/null || exit 0
fi

# ------------------------------------------------------------------------------
# 2. Avvio Calamares con log diagnostico completo
# ------------------------------------------------------------------------------
# Consente a Calamares (eseguito come root) di connettersi a XWayland
if command -v xhost >/dev/null 2>&1 && [ -n "${DISPLAY:-}" ]; then
  xhost +SI:localuser:root >/dev/null 2>&1 || true
fi

rm -f "$LOG_FILE"

if [ -n "${DISPLAY:-}" ]; then
  sudo -E env \
    DISPLAY="$DISPLAY" \
    XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}" \
    QT_QPA_PLATFORM=xcb \
    LANG="${LANG:-it_IT.UTF-8}" \
    calamares -d >"$LOG_FILE" 2>&1
  CAL_RC=$?
else
  sudo -E env \
    LANG="${LANG:-it_IT.UTF-8}" \
    calamares -d >"$LOG_FILE" 2>&1
  CAL_RC=$?
fi

# Se Calamares fallisce, mostra gli ultimi errori in una finestra leggibile
if [ "$CAL_RC" -ne 0 ] && [ -s "$LOG_FILE" ] && command -v zenity >/dev/null 2>&1 && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
  tail -n 80 "$LOG_FILE" | zenity --text-info \
    --title="SOIA — Dettagli errore Calamares (log: $LOG_FILE)" \
    --width=720 \
    --height=460 \
    --font="DejaVu Sans Mono 9" 2>/dev/null || true
fi

exit "$CAL_RC"
