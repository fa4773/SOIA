#!/usr/bin/env bash
# ==============================================================================
# SOIA v2 - Configurazione portachiavi senza richiesta password al login
# ==============================================================================
# Elimina il popup "An application wants access to the keyring 'Default Keyring',
# but it is locked" (gcr-prompter / gnome-keyring) subito dopo l'accesso a SOIA:
#   - Crea un portachiavi Default_keyring non cifrato (sempre sbloccato) in
#     ~/.local/share/keyrings/ così Antigravity, Chrome e nm-applet funzionano
#     senza chiedere password ad ogni avvio (anche con autologin LightDM).
#   - Con --reset-locked sposta in backup eventuali file *.keyring cifrati
#     preesistenti e li sostituisce in modo idempotente (se il keyring è già
#     sbloccato, non tocca i segreti salvati).
#   - Con --system configura /etc/skel/.local/share/keyrings e corregge PAM
#     (/etc/pam.d/login, /etc/pam.d/lightdm, /etc/pam.d/lightdm-autologin).
# ==============================================================================

set -euo pipefail

MODE_ENSURE=false
MODE_RESET_LOCKED=false
MODE_SYSTEM=false

show_help() {
  cat << 'EOF'
Uso: soia-fix-keyring [OPZIONI]

Configura gnome-keyring su SOIA per evitare la richiesta password al login.

Opzioni:
  --ensure        Crea il portachiavi sbloccato solo se non esiste ancora (veloce, per autostart)
  --reset-locked  Sposta in backup eventuali keyring cifrati e attiva il keyring sbloccato
  --system        Configura anche /etc/skel e i moduli PAM (richiede sudo/root)
  --help, -h      Mostra questo messaggio di aiuto

Senza opzioni equivale a: --reset-locked
EOF
}

if [ "$#" -eq 0 ]; then
  MODE_RESET_LOCKED=true
else
  for arg in "$@"; do
    case "$arg" in
      --ensure)
        MODE_ENSURE=true
        ;;
      --reset-locked)
        MODE_RESET_LOCKED=true
        ;;
      --system)
        MODE_SYSTEM=true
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
fi

is_plaintext_keyring() {
  local file="$1"
  [ -f "$file" ] || return 1
  local first_line=""
  first_line="$(head -n 1 "$file" 2>/dev/null | tr -d '\r' || true)"
  [ "$first_line" = "[keyring]" ]
}

write_unlocked_keyring_dir() {
  local target_dir="$1"
  mkdir -p "$target_dir"
  chmod 700 "$target_dir"
  cat << 'EOF' > "$target_dir/Default_keyring.keyring"
[keyring]
display-name=Default keyring
ctime=0
mtime=0
lock-on-idle=false
lock-after=false
EOF
  chmod 600 "$target_dir/Default_keyring.keyring"
  printf 'Default_keyring' > "$target_dir/default"
  chmod 600 "$target_dir/default"
}

restart_keyring_daemon() {
  if command -v systemctl >/dev/null 2>&1 && systemctl --user is-active gnome-keyring-daemon.service >/dev/null 2>&1; then
    systemctl --user restart gnome-keyring-daemon.service >/dev/null 2>&1 || true
    return 0
  fi

  if command -v gnome-keyring-daemon >/dev/null 2>&1 && [ -n "${DBUS_SESSION_BUS_ADDRESS:-}${XDG_RUNTIME_DIR:-}" ]; then
    gnome-keyring-daemon --replace --daemonize --components=pkcs11,secrets,ssh >/dev/null 2>&1 || true
  fi
}

fix_user_keyring() {
  local keyrings_dir="$HOME/.local/share/keyrings"
  local changed=false

  if [ "$MODE_ENSURE" = true ] && [ "$MODE_RESET_LOCKED" = false ]; then
    local default_name=""
    if [ -f "$keyrings_dir/default" ]; then
      default_name="$(tr -d '\r\n' < "$keyrings_dir/default" 2>/dev/null || true)"
    fi
    if [ -z "$default_name" ] || [ ! -f "$keyrings_dir/${default_name}.keyring" ]; then
      write_unlocked_keyring_dir "$keyrings_dir"
    fi
    return 0
  fi

  mkdir -p "$keyrings_dir"
  chmod 700 "$keyrings_dir"

  # Cerca eventuali file .keyring cifrati (binari: non iniziano con "[keyring]")
  local locked_files=()
  local kf
  for kf in "$keyrings_dir"/*.keyring; do
    [ -f "$kf" ] || continue
    if ! is_plaintext_keyring "$kf"; then
      locked_files+=("$kf")
    fi
  done

  if [ "${#locked_files[@]}" -gt 0 ]; then
    local backup_dir="$keyrings_dir/backup-locked-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$backup_dir"
    chmod 700 "$backup_dir"
    for kf in "${locked_files[@]}"; do
      mv "$kf" "$backup_dir/"
    done
    echo "[INFO] Portachiavi cifrati spostati in backup: $backup_dir"
    changed=true
  fi

  local current_default=""
  if [ -f "$keyrings_dir/default" ]; then
    current_default="$(tr -d '\r\n' < "$keyrings_dir/default" 2>/dev/null || true)"
  fi

  if [ -z "$current_default" ] \
    || [ ! -f "$keyrings_dir/${current_default}.keyring" ] \
    || ! is_plaintext_keyring "$keyrings_dir/${current_default}.keyring"; then
    write_unlocked_keyring_dir "$keyrings_dir"
    changed=true
  fi

  if [ "$changed" = true ]; then
    restart_keyring_daemon
    echo "[OK] Portachiavi configurato senza richiesta password (Default_keyring sbloccato)."
  else
    echo "[OK] Portachiavi utente già configurato senza richiesta password."
  fi
}

fix_system_keyring_and_pam() {
  local run_as_root=""
  if [ "$EUID" -ne 0 ]; then
    if command -v sudo >/dev/null 2>&1; then
      run_as_root="sudo"
    else
      echo "[AVVISO] Privilegi root non disponibili per la configurazione di sistema (--system)." >&2
      return 0
    fi
  fi

  # 1. Pre-popola /etc/skel/.local/share/keyrings per tutti i futuri utenti
  local tmp_dir
  tmp_dir="$(mktemp -d)"
  write_unlocked_keyring_dir "$tmp_dir"
  $run_as_root mkdir -p /etc/skel/.local/share/keyrings
  $run_as_root chmod 700 /etc/skel/.local/share/keyrings
  $run_as_root install -m 0600 "$tmp_dir/Default_keyring.keyring" /etc/skel/.local/share/keyrings/Default_keyring.keyring
  $run_as_root install -m 0600 "$tmp_dir/default" /etc/skel/.local/share/keyrings/default
  rm -rf "$tmp_dir"

  # 2. Corregge PAM ignorando eventuali righe commentate con '#'
  local pam_file
  for pam_file in /etc/pam.d/login /etc/pam.d/lightdm; do
    if [ -f "$pam_file" ] && ! grep -Eq '^[[:space:]]*-?(auth|session|password)[[:space:]]+.*pam_gnome_keyring\.so' "$pam_file"; then
      local tmp_pam
      tmp_pam="$(mktemp)"
      awk '
        /^@include common-auth/     { print; print "-auth      optional     pam_gnome_keyring.so"; next }
        /^@include common-session/  { print; print "-session   optional     pam_gnome_keyring.so auto_start"; next }
        /^@include common-password/ { print; print "-password  optional     pam_gnome_keyring.so"; next }
        { print }
      ' "$pam_file" > "$tmp_pam"
      $run_as_root install -m 0644 "$tmp_pam" "$pam_file"
      rm -f "$tmp_pam"
    fi
  done

  if [ -f /etc/pam.d/lightdm-autologin ] \
    && ! grep -Eq '^[[:space:]]*-?session[[:space:]]+.*pam_gnome_keyring\.so' /etc/pam.d/lightdm-autologin; then
    local tmp_pam
    tmp_pam="$(mktemp)"
    awk '
      /^@include common-session/ { print; print "-session   optional     pam_gnome_keyring.so auto_start"; next }
      { print }
    ' /etc/pam.d/lightdm-autologin > "$tmp_pam"
    $run_as_root install -m 0644 "$tmp_pam" /etc/pam.d/lightdm-autologin
    rm -f "$tmp_pam"
  fi
}

if [ "$MODE_ENSURE" = true ] || [ "$MODE_RESET_LOCKED" = true ]; then
  fix_user_keyring
fi

if [ "$MODE_SYSTEM" = true ]; then
  fix_system_keyring_and_pam
fi
