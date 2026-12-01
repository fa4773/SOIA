# SOIA v2 — Sistema Operativo Intelligenza Artificiale (Debian + Antigravity Harness)

> **Distribuzione Linux Debian minimale progettata attorno a Google Antigravity come harness agentico nativo — zero UI intermedie proprietarie.**

SOIA v2 evolve l'architettura originale (archiviata sul branch `legacy-tauri` e sul tag `v0.1-tauri`) sostituendo qualsiasi shell Electron/Tauri intermedia con una **architettura a due stadi** leggera, modulare e interamente basata su componenti standard Debian.

---

## Architettura a Due Stadi (Livello 0 + Livello 2)

SOIA v2 elimina il sovraccarico di un ambiente desktop sempre acceso, separando il controllo operativo puro dalla sessione grafica su richiesta:

| Livello | Ruolo | Componenti | Consumo RAM indicativo |
| :--- | :--- | :--- | :--- |
| **Livello 0 (Default al Boot)** | Console Pura CLI su `tty1` | Debian Bookworm minimale + `soia-session` + **Antigravity CLI (`agy`)** | ~250 MB |
| **Livello 2 (On-Demand)** | Ambiente Grafico Completo | Compositore Wayland **`labwc`** + **Antigravity Desktop** + **Firefox ESR** + `foot` | Avviato solo su richiesta |

- **Passaggio da Livello 0 a Livello 2:** esegui `soia-gui` dal terminale (oppure chiedilo ad Antigravity). Se il sistema rileva `nomodeset` o problemi GPU, `soia-gui` applica automaticamente il fallback software (`WLR_RENDERER=pixman`), forzabile anche con `soia-gui --software`.
- **Rientro al Livello 0:** chiudendo `labwc` (`Super + Shift + E`), il compositore Wayland termina, tutta la memoria grafica viene liberata e l'utente rientra istantaneamente alla console CLI su `tty1`.

### Scorciatoie Tastiera in Livello 2 (`labwc`)

| Scorciatoia | Azione |
| :--- | :--- |
| `Super + Invio` | Apre il terminale Wayland (`foot`) |
| `Super + A` | Apre **Antigravity Desktop** (con `gnome-libsecret`) |
| `Super + B` | Apre **Firefox ESR** (browser web isolato) |
| `Super + F` | Massimizza / Ripristina la finestra attiva |
| `Super + Q` / `Alt + F4` | Chiude la finestra attiva |
| `Alt + Tab` | Cambia finestra |
| `Super + Shift + E` | Esce dal Livello 2 e torna al Livello 0 (CLI) |

---

## Gestione Identità, Portachiavi e Sblocco Silenzioso PAM

Per preservare le sessioni Google e le credenziali tra un riavvio e l'altro senza continue richieste di password:

1. **Portachiavi di Sistema:** la ISO integra `gnome-keyring`, `libpam-gnome-keyring` e `libsecret-1-0`. Antigravity Desktop viene avviato tramite il wrapper `~/.local/bin/antigravity-desktop` con `--password-store=gnome-libsecret`.
2. **Login Unico con Sblocco Silenzioso PAM:** [config/pam/login-keyring](config/pam/login-keyring) configura `pam_gnome_keyring.so` in `/etc/pam.d/login`, mentre [config/systemd/soia-tty1.service](config/systemd/soia-tty1.service) gestisce il login iniziale su `tty1`. L'unica password inserita al boot sblocca silenziosamente sia la sessione Linux sia il portachiavi per CLI e GUI (credenziali live predefinite: utente `soia`, password `soia`).
3. **Isolamento di Sicurezza del Browser:** Firefox ESR viene avviato al Livello 2 come processo separato rispetto ad Antigravity Desktop, mantenendo isolate le sessioni sensibili (banche, account personali) salvo esplicita autorizzazione tramite estensione/MCP.

---

## Strategia di Persistenza Multi-Scelta (`soia-setup-persistence`)

Al primo avvio (o in qualsiasi momento eseguendo `soia-setup-persistence`), lo script interattivo [scripts/soia-setup-persistence.sh](scripts/soia-setup-persistence.sh) permette di scegliere tra **3 modalità**:

1. **Profilo 1 — Locale (Disco Interno o SSD Esterno NVMe USB-C)**
   - Installa Debian su partizione dedicata GPT (`EFI` + `SOIA_ROOT` + `SOIA_HOME`) con `/home` standard `ext4` oppure cifrata con **LUKS2** (`cryptsetup`), generando `/etc/fstab`, `/etc/crypttab` e installando GRUB UEFI.
2. **Profilo 2 — Portatile (Live ISO + Partizione Persistente Cifrata)**
   - Sistema live immutabile su chiavetta USB affiancato da una partizione `persistence` (opzionalmente cifrata LUKS2) con `persistence.conf` selettivo (`/home`, reti `NetworkManager`, `/etc/ssh`) oppure `/ union`.
3. **Profilo 3 — Cloud-First / Stateless (RAM + Sync Online)**
   - Avvio pulito in memoria (`toram`) con montaggio automatico di Google Drive in `~/Cloud/<remote>` tramite il servizio utente [config/systemd/soia-rclone@.service](config/systemd/soia-rclone@.service) e ripristino dichiarativo di configurazioni/pacchetti da un repository **Git** privato (`soia-cloud-sync`).

---

## Installazione Pulita First-Boot di Antigravity

La ISO open-source di SOIA **non contiene binari proprietari di Antigravity**.

Al primo avvio, rilevata la rete (con assistenza `nmtui` se offline), [scripts/soia-install-antigravity.sh](scripts/soia-install-antigravity.sh) (`soia-install-antigravity`):
- Scarica e installa **Antigravity CLI (`agy`)** e **Antigravity Desktop** in spazio utente (`~/.local`) oppure tramite repository ufficiale Debian APT.
- Genera il wrapper `~/.local/bin/antigravity-desktop` con `--password-store=gnome-libsecret --ozone-platform-hint=auto`.
- Guida l'utente nel primo login OAuth Google.

---

## Struttura della Repository

```text
SOIA/
├── README.md                          # Documentazione architetturale SOIA v2
├── LICENSE                            # Licenza MIT open-source
├── app-icon.svg                       # Logo / icona SOIA
├── config/
│   ├── pam/
│   │   └── login-keyring              # Configurazione PAM per sblocco silenzioso gnome-keyring
│   ├── systemd/
│   │   ├── soia-tty1.service          # Servizio login/console su tty1 (Livello 0)
│   │   └── soia-rclone@.service       # Servizio utente rclone per Profilo Cloud-First
│   └── wayland/
│       └── labwc/
│           ├── rc.xml                 # Configurazione minimale compositore Wayland (Livello 2)
│           └── autostart              # Avvio automatico Antigravity Desktop + Firefox al Livello 2
├── scripts/
│   ├── soia-session.sh                # Entrypoint Livello 0: avvia agy su tty1 e gestisce il loop
│   ├── soia-gui.sh                    # Passaggio dal Livello 0 al Livello 2 (Wayland labwc)
│   ├── soia-install-antigravity.sh    # Installer first-boot per Antigravity CLI & Desktop
│   └── soia-setup-persistence.sh      # Wizard persistenza Locale / USB / Cloud-First
└── build/
    ├── build-iso.sh                   # Script live-build Debian Bookworm per la ISO SOIA v2
    ├── test-codespace.sh              # Script di test rapido su QEMU + noVNC
    └── grub/
        └── grub.cfg                   # Menu GRUB UEFI/BIOS (Livello 0, Safe Graphics, RAM, Persistenza)
```

---

## Build della ISO Debian e Test su QEMU

### Build locale su Debian Bookworm
```bash
sudo ./build/build-iso.sh
```
L'immagine generata viene salvata in `build/soia-v2-latest-amd64.iso`, pronta per essere scritta su chiavetta USB (`dd`, Rufus o BalenaEtcher).

### GitHub Actions (CI) e Test in Codespaces
Il workflow [.github/workflows/build-iso.yml](.github/workflows/build-iso.yml) compila automaticamente la ISO all'interno di un container `debian:bookworm` e pubblica l'artifact `soia-v2-latest-amd64`. Per avviarlo in emulazione QEMU + noVNC:
```bash
bash build/test-codespace.sh
```
