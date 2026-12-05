# SOIA v2 — Sistema Operativo Intelligenza Artificiale (Debian + Antigravity Harness)

> **Distribuzione Linux Debian minimale progettata attorno a Google Antigravity come harness agentico nativo — zero UI intermedie proprietarie.**

SOIA v2 evolve l'architettura originale (archiviata sul branch `legacy-tauri` e sul tag `v0.1-tauri`) sostituendo qualsiasi shell Electron/Tauri intermedia con una **architettura a due stadi** leggera, modulare e interamente basata su componenti standard Debian.

---

## Esperienza d'Uso Semplificata (Prova Live + Installazione Dual Boot)

SOIA v2 è progettato per essere utilizzabile subito anche da utenti non esperti, mantenendo la modalità console CLI per utenti avanzati:

| Modalità | Come si avvia | Cosa offre |
| :--- | :--- | :--- |
| **Prova Live (Default)** | Voce 1 GRUB (*Avvia SOIA*) | Autologin diretto in ambiente grafico leggero (`labwc` + barra `Waybar`), tastiera italiana, Wi-Fi cliccabile e **Antigravity già pronto** senza toccare il disco. |
| **Installazione su Disco (Dual Boot / Wipe)** | Pulsante **Installa SOIA** sulla barra in Live | Installer grafico **Calamares** con `os-prober`: permette di affiancare SOIA a Windows/Linux (Dual Boot) o sostituire il sistema esistente scegliendo utente, password e cifratura. |
| **Live con Persistenza USB** | Voce 2 GRUB (*Persistenza USB*) | Salva dati, reti e credenziali direttamente sulla chiavetta USB. |
| **Modalità Esperto (Livello 0 CLI)** | GRUB → *Opzioni Avanzate* → *Console Pura* | Console testuale minimale su `tty1` (~250 MB RAM) con `soia-session` e `agy`. |

### Barra Inferiore (`Waybar`), Tema Chiaro e Ottimizzazioni Prestazioni
- **Stile Minimalista Bianco & Indaco (Light Mode)**: barra posizionata in basso su sfondo bianco con pulsanti grigio perla, **Antigravity** indaco (`#4f46e5`) e **Spegni** rosso acceso (`#dc2626`), coordinati con tema chiaro di `labwc`, `foot` e app GTK.
- **Pulsanti cliccabili**: `Antigravity`, `Browser` (Google Chrome predefinito con fallback Firefox ESR, avviato solo su richiesta per risparmiare RAM), `Terminale`, `Installa SOIA` (visibile solo in Live), `Wi-Fi`, `RAM`, `Aggiorna` (`soia-update`) e `Spegni` (`soia-power`, dialogo grafico senza password).
- **Data automatica & Zero password continue**: sincronizzazione automatica dell'orario (`soia-sync-time` + `systemd-timesyncd` + hook NetworkManager) appena il sistema va online e `sudo` senza password per l'utente amministratore.
- **Prestazioni su mini-PC / USB**: compressione SquashFS **`zstd`**, swap compressa in RAM (**`zram-tools`** al 50%), accelerazione Mesa VA/Vulkan e nessun avvio automatico simultaneo del browser.

### Scorciatoie Tastiera in Livello 2 (`labwc`)

| Scorciatoia | Azione |
| :--- | :--- |
| `Super + Invio` | Apre il terminale Wayland (`foot`) |
| `Super + A` | Apre **Antigravity Desktop** (con `gnome-libsecret`) |
| `Super + B` | Apre il **Browser** (Google Chrome con fallback Firefox ESR) |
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
    ├── build-iso.sh                   # Script live-build Debian Trixie per la ISO SOIA v2
    ├── test-codespace.sh              # Script di test rapido su QEMU + noVNC
    └── grub/
        └── grub.cfg                   # Menu GRUB UEFI/BIOS (Livello 0, Safe Graphics, RAM, Persistenza)
```

---

## Build della ISO Debian e Test su QEMU

### Build locale su Debian Trixie
```bash
sudo ./build/build-iso.sh
```
L'immagine generata viene salvata in `build/soia-v2-latest-amd64.iso`, pronta per essere scritta su chiavetta USB (`dd`, Rufus o BalenaEtcher).

### GitHub Actions (CI) e Test in Codespaces
Il workflow [.github/workflows/build-iso.yml](.github/workflows/build-iso.yml) compila automaticamente la ISO all'interno di un container `debian:trixie` e pubblica l'artifact `soia-v2-latest-amd64`. Per avviarlo in emulazione QEMU + noVNC:
```bash
bash build/test-codespace.sh
```
