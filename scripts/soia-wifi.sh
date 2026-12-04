#!/usr/bin/env bash
# ==============================================================================
# SOIA v2 - Selettore Grafico Wi-Fi 1-Click (nmcli + zenity)
# ==============================================================================
# Scansiona automaticamente le reti Wi-Fi disponibili, le mostra in una finestra
# grafica ordinata per potenza del segnale e richiede solo la password per le
# nuove reti protette.
# ==============================================================================

set -u

export PATH="$HOME/.local/bin:/usr/local/bin:/usr/sbin:/sbin:$PATH"

# Fallback su nmtui/nm-connection-editor se zenity o nmcli mancano
if ! command -v nmcli >/dev/null 2>&1; then
  if command -v nm-connection-editor >/dev/null 2>&1; then
    exec nm-connection-editor
  fi
  exit 1
fi

if ! command -v zenity >/dev/null 2>&1; then
  if command -v foot >/dev/null 2>&1 && command -v nmtui-connect >/dev/null 2>&1; then
    exec foot -e nmtui-connect
  elif command -v foot >/dev/null 2>&1 && command -v nmtui >/dev/null 2>&1; then
    exec foot -e nmtui
  fi
  exit 1
fi

# Evita istanze duplicate contemporanee
LOCK_FILE="/tmp/soia-wifi-${UID:-1000}.lock"
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  exit 0
fi

# Verifica che esista un'interfaccia Wi-Fi
WIFI_DEV="$(nmcli -t -f DEVICE,TYPE device status 2>/dev/null | awk -F: '$2 == "wifi" { print $1; exit }')"
if [ -z "$WIFI_DEV" ]; then
  zenity --warning \
    --title="SOIA Wi-Fi" \
    --width=420 \
    --text="Nessuna scheda Wi-Fi rilevata su questo PC.\n\nSe sei collegato via cavo Ethernet la rete funziona già automaticamente.\nAltrimenti verifica che il Wi-Fi non sia disattivato da tastiera/BIOS."
  exit 0
fi

# Assicura che il radio Wi-Fi sia acceso
if [ "$(nmcli radio wifi 2>/dev/null || echo disabled)" != "enabled" ]; then
  nmcli radio wifi on >/dev/null 2>&1 || true
  sleep 1
fi

is_saved_connection() {
  local target_ssid="$1"
  nmcli -t -f NAME,TYPE connection show 2>/dev/null \
    | awk -F: -v s="$target_ssid" '$2 == "802-11-wireless" && $1 == s { found=1; exit } END { exit !found }'
}

connect_to_ssid() {
  local ssid="$1"
  local security="$2"
  local output=""

  # 1. Se la rete è già salvata, prova a connetterti subito senza chiedere password
  if is_saved_connection "$ssid"; then
    if output=$(nmcli connection up id "$ssid" 2>&1); then
      zenity --info \
        --title="SOIA Wi-Fi" \
        --width=380 \
        --text="Connesso alla rete Wi-Fi:\n<b>${ssid}</b>"
      return 0
    fi
    # Se fallisce con profilo salvato (es. password cambiata), rimuove e richiede password
    nmcli connection delete id "$ssid" >/dev/null 2>&1 || true
  fi

  # 2. Rete aperta (nessuna sicurezza)
  if [ -z "$security" ] || [ "$security" = "--" ] || [ "$security" = "Aperta" ]; then
    if output=$(nmcli device wifi connect "$ssid" ifname "$WIFI_DEV" 2>&1); then
      zenity --info \
        --title="SOIA Wi-Fi" \
        --width=380 \
        --text="Connesso alla rete Wi-Fi aperta:\n<b>${ssid}</b>"
      return 0
    else
      zenity --error \
        --title="SOIA Wi-Fi" \
        --width=420 \
        --text="Impossibile connettersi a <b>${ssid}</b>.\n\nDettagli:\n${output}"
      return 1
    fi
  fi

  # 3. Rete protetta: chiedi solo la password
  while true; do
    local password
    password=$(zenity --password \
      --title="Password Wi-Fi — ${ssid}" \
      --text="Inserisci la password per la rete <b>${ssid}</b>:" 2>/dev/null) || return 1

    if [ -z "$password" ]; then
      return 1
    fi

    if output=$(nmcli device wifi connect "$ssid" password "$password" ifname "$WIFI_DEV" 2>&1); then
      zenity --info \
        --title="SOIA Wi-Fi" \
        --width=380 \
        --text="Connesso alla rete Wi-Fi:\n<b>${ssid}</b>"
      return 0
    else
      # Pulisce eventuale profilo incompleto creato da NetworkManager
      nmcli connection delete id "$ssid" >/dev/null 2>&1 || true
      zenity --question \
        --title="SOIA Wi-Fi — Errore connessione" \
        --width=420 \
        --ok-label="Riprova password" \
        --cancel-label="Torna all'elenco" \
        --text="Connessione a <b>${ssid}</b> non riuscita (password errata o segnale debole).\n\nDettagli:\n${output}" || return 1
    fi
  done
}

# Loop principale: scansiona e mostra la lista reti
while true; do
  # Scansione attiva in background breve
  nmcli device wifi rescan ifname "$WIFI_DEV" >/dev/null 2>&1 || true
  sleep 1

  # Raccoglie le reti deduplicate per SSID, ordinate per segnale decrescente
  ROWS=()
  declare -A SEEN_SSIDS=()
  declare -A SSID_SEC=()

  while IFS=: read -r in_use ssid signal security; do
    # Ignora reti nascoste senza SSID
    [ -z "$ssid" ] && continue
    [ -n "${SEEN_SSIDS[$ssid]+x}" ] && continue
    SEEN_SSIDS["$ssid"]=1

    local_sec="${security:-Aperta}"
    [ "$local_sec" = "--" ] && local_sec="Aperta"
    SSID_SEC["$ssid"]="$local_sec"

    if [ "$in_use" = "*" ]; then
      status="Connessa"
    elif is_saved_connection "$ssid"; then
      status="Salvata"
    elif [ "$local_sec" = "Aperta" ]; then
      status="Aperta"
    else
      status="Protetta"
    fi

    ROWS+=("$ssid" "$status" "${signal}%" "$local_sec")
  done < <(
    nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY device wifi list ifname "$WIFI_DEV" 2>/dev/null \
      | awk -F: 'NF>=4 { print $0 }' \
      | sort -t: -k3 -nr
  )

  # Voci di servizio sempre disponibili in fondo
  ROWS+=("__RESCAN__" "Azione" "-" "Aggiorna elenco reti Wi-Fi")
  ROWS+=("__DISCONNECT__" "Azione" "-" "Disconnetti Wi-Fi attuale")
  if command -v nm-connection-editor >/dev/null 2>&1; then
    ROWS+=("__ADVANCED__" "Azione" "-" "Impostazioni rete avanzate")
  fi

  CHOICE=$(zenity --list \
    --title="SOIA Wi-Fi — Seleziona una rete" \
    --width=560 \
    --height=420 \
    --text="Scegli la tua rete Wi-Fi e clicca <b>Connetti</b>:" \
    --ok-label="Connetti" \
    --cancel-label="Chiudi" \
    --column="Rete Wi-Fi" \
    --column="Stato" \
    --column="Segnale" \
    --column="Sicurezza" \
    "${ROWS[@]}" 2>/dev/null) || exit 0

  case "$CHOICE" in
    "__RESCAN__")
      unset SEEN_SSIDS SSID_SEC
      continue
      ;;
    "__DISCONNECT__")
      nmcli device disconnect "$WIFI_DEV" >/dev/null 2>&1 || true
      zenity --info --title="SOIA Wi-Fi" --width=340 --text="Wi-Fi disconnesso."
      exit 0
      ;;
    "__ADVANCED__")
      nm-connection-editor >/dev/null 2>&1 &
      exit 0
      ;;
    "")
      exit 0
      ;;
    *)
      if connect_to_ssid "$CHOICE" "${SSID_SEC[$CHOICE]:-WPA2}"; then
        exit 0
      fi
      unset SEEN_SSIDS SSID_SEC
      ;;
  esac
done
