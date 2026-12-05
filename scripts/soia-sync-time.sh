#!/usr/bin/env bash
# ==============================================================================
# SOIA v2 - Sincronizzazione automatica data e ora di sistema (soia-sync-time)
# ==============================================================================
# Eseguito automaticamente:
#   - Dal dispatcher NetworkManager appena una rete (Wi-Fi/Ethernet) si connette
#   - All'avvio della sessione grafica (labwc/autostart)
#   - All'inizio di soia-update (prima di git/apt per evitare errori TLS)
# ==============================================================================
set -euo pipefail

run_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo -n "$@" 2>/dev/null || true
  fi
}

# 1. Imposta fuso orario italiano se ancora su UTC / non impostato
if command -v timedatectl >/dev/null 2>&1; then
  CURRENT_TZ="$(timedatectl show -p Timezone --value 2>/dev/null || true)"
  if [ -z "$CURRENT_TZ" ] || [ "$CURRENT_TZ" = "Etc/UTC" ] || [ "$CURRENT_TZ" = "UTC" ]; then
    run_root timedatectl set-timezone Europe/Rome || true
  fi
  run_root timedatectl set-ntp true || true
fi

# 2. Riavvia systemd-timesyncd se disponibile per forzare un sync NTP immediato
if command -v systemctl >/dev/null 2>&1 && systemctl list-unit-files systemd-timesyncd.service >/dev/null 2>&1; then
  run_root systemctl enable systemd-timesyncd.service >/dev/null 2>&1 || true
  run_root systemctl restart systemd-timesyncd.service >/dev/null 2>&1 || true
fi

# 3. Fallback HTTP Date: immediato (usa HTTP così funziona anche con data errata/certificati TLS scaduti o UDP 123 bloccata)
if command -v curl >/dev/null 2>&1; then
  HTTP_DATE=""
  for url in "http://deb.debian.org" "http://www.google.com" "http://cloudflare.com"; do
    HTTP_DATE="$(curl -fsSI --max-time 5 "$url" 2>/dev/null \
      | awk 'BEGIN{IGNORECASE=1} /^date:/ {sub(/^[^:]+:[[:space:]]*/, ""); sub(/\r$/, ""); print; exit}' || true)"
    [ -n "$HTTP_DATE" ] && break
  done

  if [ -n "$HTTP_DATE" ]; then
    REMOTE_EPOCH="$(date -u -d "$HTTP_DATE" +%s 2>/dev/null || true)"
    LOCAL_EPOCH="$(date -u +%s 2>/dev/null || true)"
    if [ -n "$REMOTE_EPOCH" ] && [ -n "$LOCAL_EPOCH" ]; then
      DIFF=$(( REMOTE_EPOCH - LOCAL_EPOCH ))
      [ "$DIFF" -lt 0 ] && DIFF=$(( -DIFF ))
      # Aggiorna subito se lo scarto supera 5 secondi
      if [ "$DIFF" -gt 5 ]; then
        run_root date -u -s "@$REMOTE_EPOCH" >/dev/null 2>&1 || true
        if command -v hwclock >/dev/null 2>&1; then
          run_root hwclock --systohc >/dev/null 2>&1 || true
        fi
      fi
    fi
  fi
fi
