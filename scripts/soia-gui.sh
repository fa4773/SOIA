#!/usr/bin/env bash
# ==============================================================================
# SOIA v2 - Comando di passaggio al Livello 2 (Ambiente Grafico Wayland)
# ==============================================================================
# Avvia il compositore ultra-leggero `labwc` con:
#   - Antigravity Desktop (con --password-store=gnome-libsecret)
#   - Firefox ESR (processo isolato per navigazione web e sessioni sensibili)
#   - Terminale leggero `foot`
#
# Alla chiusura di `labwc` (es. Super+Shift+E), tutta la memoria grafica viene
# liberata e l'utente rientra istantaneamente al Livello 0 (Console CLI).
# ==============================================================================

set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"
LOG_FILE="/tmp/soia-gui.log"
FORCE_SOFTWARE=false

show_help() {
  cat << 'EOF'
Uso: soia-gui [--software] [--help]

Passa dal Livello 0 (Console CLI) al Livello 2 (Ambiente Grafico Wayland).
Alla chiusura del compositore Wayland (Super+Shift+E), rientra al Livello 0.

Opzioni:
  --software   Forza il rendering software (WLR_RENDERER=pixman)
  --help, -h   Mostra questo messaggio di aiuto
EOF
}

for arg in "$@"; do
  case "$arg" in
    --software)
      FORCE_SOFTWARE=true
      ;;
    --help|-h)
      show_help
      exit 0
      ;;
    *)
      echo "[SOIA-GUI] Opzione sconosciuta: $arg" >&2
      show_help >&2
      exit 1
      ;;
  esac
done

# Evita di lanciare un compositore Wayland dentro una sessione grafica già attiva
if [ -n "${WAYLAND_DISPLAY:-}" ]; then
  echo "[SOIA-GUI] Sei già dentro una sessione Wayland ($WAYLAND_DISPLAY)."
  exit 0
fi

# ------------------------------------------------------------------------------
# 1. Preparazione runtime XDG e configurazione labwc utente
# ------------------------------------------------------------------------------
if [ -z "${XDG_RUNTIME_DIR:-}" ]; then
  export XDG_RUNTIME_DIR="/run/user/$(id -u)"
  if [ ! -d "$XDG_RUNTIME_DIR" ]; then
    export XDG_RUNTIME_DIR="/tmp/soia-runtime-$(id -u)"
  fi
fi
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

LABWC_USER_DIR="$HOME/.config/labwc"
LABWC_SYS_DIR="/etc/soia/wayland/labwc"
mkdir -p "$LABWC_USER_DIR"

if [ ! -f "$LABWC_USER_DIR/rc.xml" ] && [ -f "$LABWC_SYS_DIR/rc.xml" ]; then
  cp "$LABWC_SYS_DIR/rc.xml" "$LABWC_USER_DIR/rc.xml"
fi
if [ ! -f "$LABWC_USER_DIR/autostart" ] && [ -f "$LABWC_SYS_DIR/autostart" ]; then
  cp "$LABWC_SYS_DIR/autostart" "$LABWC_USER_DIR/autostart"
  chmod +x "$LABWC_USER_DIR/autostart"
fi
if [ ! -f "$LABWC_USER_DIR/themerc" ] && [ -f "$LABWC_SYS_DIR/themerc" ]; then
  cp "$LABWC_SYS_DIR/themerc" "$LABWC_USER_DIR/themerc"
fi

FOOT_USER_DIR="$HOME/.config/foot"
FOOT_SYS_DIR="/etc/soia/wayland/foot"
mkdir -p "$FOOT_USER_DIR"
if [ ! -f "$FOOT_USER_DIR/foot.ini" ] && [ -f "$FOOT_SYS_DIR/foot.ini" ]; then
  cp "$FOOT_SYS_DIR/foot.ini" "$FOOT_USER_DIR/foot.ini"
fi

WAYBAR_USER_DIR="$HOME/.config/waybar"
WAYBAR_SYS_DIR="/etc/soia/wayland/waybar"
mkdir -p "$WAYBAR_USER_DIR"
if [ ! -f "$WAYBAR_USER_DIR/config.jsonc" ] && [ -f "$WAYBAR_SYS_DIR/config.jsonc" ]; then
  cp "$WAYBAR_SYS_DIR/config.jsonc" "$WAYBAR_USER_DIR/config.jsonc"
fi
if [ ! -f "$WAYBAR_USER_DIR/style.css" ] && [ -f "$WAYBAR_SYS_DIR/style.css" ]; then
  cp "$WAYBAR_SYS_DIR/style.css" "$WAYBAR_USER_DIR/style.css"
fi

# Variabili d'ambiente Wayland e tastiera italiana
export XDG_SESSION_TYPE=wayland
export XDG_CURRENT_DESKTOP=labwc:wlroots
export XKB_DEFAULT_LAYOUT="${XKB_DEFAULT_LAYOUT:-it}"
export MOZ_ENABLE_WAYLAND=1
export GDK_BACKEND=wayland
export QT_QPA_PLATFORM=wayland
export ELECTRON_OZONE_PLATFORM_HINT=auto
export GTK_THEME=Adwaita:light

# Abilita fallback software automatico se il kernel è avviato con nomodeset
if [ "$FORCE_SOFTWARE" = true ] || grep -q "nomodeset" /proc/cmdline 2>/dev/null; then
  export WLR_RENDERER=pixman
  export WLR_NO_HARDWARE_CURSORS=1
  export LIBGL_ALWAYS_SOFTWARE=1
fi

# ------------------------------------------------------------------------------
# 2. Avvio del compositore Wayland (labwc con fallback automatico pixman / sway)
# ------------------------------------------------------------------------------
echo "[SOIA] Passaggio al Livello 2 (Ambiente Grafico Wayland)..."
echo "[SOIA] Scorciatoia per chiudere la GUI e tornare al Livello 0: Super+Shift+E"

if command -v labwc >/dev/null 2>&1; then
  if ! labwc -C "$LABWC_USER_DIR" 2>"$LOG_FILE"; then
    if [ "${WLR_RENDERER:-}" != "pixman" ]; then
      echo "[SOIA-GUI] Avvio grafico hardware fallito, riprovo con renderer software (pixman)..."
      export WLR_RENDERER=pixman
      export WLR_NO_HARDWARE_CURSORS=1
      export LIBGL_ALWAYS_SOFTWARE=1
      labwc -C "$LABWC_USER_DIR" 2>>"$LOG_FILE" || {
        echo "[SOIA-GUI] Errore avvio labwc. Log: $LOG_FILE" >&2
        tail -n 20 "$LOG_FILE" 2>/dev/null || true
        exit 1
      }
    else
      echo "[SOIA-GUI] Errore avvio labwc. Log: $LOG_FILE" >&2
      tail -n 20 "$LOG_FILE" 2>/dev/null || true
      exit 1
    fi
  fi
elif command -v sway >/dev/null 2>&1; then
  echo "[SOIA-GUI] 'labwc' non trovato, avvio fallback con 'sway'..."
  sway 2>"$LOG_FILE" || true
else
  echo "[ERRORE] Nessun compositore Wayland installato (labwc / sway)." >&2
  exit 1
fi

# ------------------------------------------------------------------------------
# 3. Rientro al Livello 0 (Console CLI) e riepilogo RAM liberata
# ------------------------------------------------------------------------------
RAM_FREE=$(free -m | awk '/^Mem:/ { print $7 }')
echo ""
echo "[SOIA] Sessione grafica Livello 2 chiusa. Rientro al Livello 0 (CLI)."
echo "[SOIA] RAM disponibile attuale: ${RAM_FREE} MB"
sleep 1
