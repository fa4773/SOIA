<p align="center">
  <a href="https://github.com/fa4773/SOIA">
    <picture>
      <source srcset=".github/assets/logo-dark.svg" media="(prefers-color-scheme: dark)">
      <source srcset=".github/assets/logo-light.svg" media="(prefers-color-scheme: light)">
      <img src=".github/assets/logo-light.svg" alt="SOIA — Agent-First Operating System" width="360">
    </picture>
  </a>
</p>

<p align="center">
  <strong>The open-source Linux OS operated by an AI agent.</strong><br>
  Built on Debian Trixie around <strong>Google Antigravity</strong> — where natural language is your primary interface.
</p>

<p align="center">
  <a href="https://github.com/fa4773/SOIA/releases/latest"><img alt="Download ISO" src="https://img.shields.io/github/v/release/fa4773/SOIA?style=flat-square&label=download%20ISO&color=4F46E5" /></a>
  <a href="https://github.com/fa4773/SOIA/actions/workflows/build-iso.yml"><img alt="ISO Build" src="https://img.shields.io/github/actions/workflow/status/fa4773/SOIA/build-iso.yml?style=flat-square&label=ISO%20build" /></a>
  <img alt="Base" src="https://img.shields.io/badge/base-Debian%20Trixie-A81D33?style=flat-square" />
  <img alt="Desktop" src="https://img.shields.io/badge/desktop-Wayland%20labwc-4F46E5?style=flat-square" />
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/github/license/fa4773/SOIA?style=flat-square" /></a>
</p>

<p align="center">
  <a href="#what-is-soia">Vision</a> •
  <a href="#what-it-feels-like">In Action</a> •
  <a href="#screenshots">Screenshots</a> •
  <a href="#quick-start">Quick Start</a> •
  <a href="#architecture">Architecture</a> •
  <a href="#roadmap">Roadmap</a>
</p>

<br>

<p align="center">
  <img src="docs/screenshots/hero.jpg" alt="SOIA v2 Desktop — Google Antigravity controlling PipeWire volume and checking RAM alongside Google Chrome on Light Mode Wayland" width="100%">
</p>

<p align="center">
  <sub><em>SOIA v2 Light Mode desktop: watching a movie in Chrome while asking Google Antigravity to set system volume to 75% and check RAM usage.</em></sub>
</p>

---

## What is SOIA?

**SOIA** (*Sistema Operativo Intelligenza Artificiale*) is an open-source Linux distribution designed from the ground up around a single idea:

> **Your operating system should be operated by an AI agent — not buried under menus, settings panels, and layers of UI chrome.**

Instead of bolting a chat sidebar onto a bloated desktop, or wrapping Linux inside a heavy Electron/Tauri shell, **SOIA v2** strips the operating system down to pure **Debian Trixie** + **Wayland (`labwc`)** and puts **Google Antigravity** at the center as the native agent harness.

You talk to your computer in plain language. Antigravity executes commands, manages packages, configures hardware, organizes files, and runs workflows directly on the OS — while a crisp, distraction-free Light Mode desktop stays out of your way.

### The Pragmatic Balance
We believe natural language should handle 90% of computing tasks — from installing software to troubleshooting drivers and automating workflows. At the same time, we are honest about ergonomics: some micro-actions (like sliding the volume bar while watching a movie) are faster with a single click. SOIA evolves by keeping the agent in charge of the complex work while polishing instant physical controls where they make life genuinely faster.

---

## What It Feels Like

Imagine booting a lightweight mini-PC or USB drive, opening a movie on YouTube in Chrome, and managing everything around it just by asking:

| What you say to Antigravity | What SOIA does for you |
| :--- | :--- |
| *"Turn up the system volume to 75%"* | Adjusts PipeWire audio (`wpctl`) without leaving your movie |
| *"Connect to my Wi-Fi and sync the system clock"* | Configures NetworkManager and triggers time sync automatically |
| *"Install VLC and play the video in my Downloads folder"* | Installs via APT and launches the media player |
| *"Update SOIA and Antigravity, then clean unused packages"* | Runs `soia-update` and keeps disk & RAM lean |
| *"Back up my configuration to my private Git repository"* | Syncs dotfiles and package lists declaratively |

---

## Screenshots

<p align="center">
  <img src="docs/screenshots/desktop.png" alt="SOIA v2 Clean Light Mode Desktop with minimal Waybar" width="100%">
</p>

<p align="center">
  <sub><em>Clean First Impression: zero bloat, pastel Light Mode wallpaper, and the White &amp; Indigo bottom Waybar (Antigravity, Browser, Terminal, Volume slider, Wi-Fi, RAM, Update, Power).</em></sub>
</p>

---

## Key Highlights

- **Agent-First, Zero Bloat** — No proprietary Electron/Tauri wrapper (archived in `legacy-tauri`). Pure Debian Trixie + Wayland `labwc` (~250 MB RAM in CLI mode).
- **Crisp Light Mode UI** — Minimal White & Indigo (`#4F46E5`) bottom bar (`Waybar`) with one-click access to **Antigravity**, **Browser** (Chrome with Firefox ESR fallback, launched on demand to save RAM), **Terminal**, **Wi-Fi**, **RAM**, **Update**, and **Power**.
- **Try Live or Dual-Boot Safely** — Boot straight into the desktop from USB without touching your drive, run with USB persistence, or install alongside Windows/Linux using the **Calamares** graphical installer (`os-prober` included).
- **Zero-Friction Identity & Security** — Silent PAM `gnome-keyring` unlock on boot so Google sessions and credentials persist cleanly across reboots. The browser runs as an isolated process to protect sensitive accounts.
- **Tuned for Mini-PCs & USB Drives** — `zstd` SquashFS compression, 50% `zram` compressed RAM swap, Mesa VA/Vulkan hardware acceleration, automatic clock sync on network connect, and passwordless admin ergonomics.

---

## Quick Start

### 1. Try SOIA Live (USB — No Disk Changes)
1. Download the latest `soia-v2-latest-amd64.iso` directly from [GitHub Releases](https://github.com/fa4773/SOIA/releases/latest) (no login required — also available via [GitHub Actions](https://github.com/fa4773/SOIA/actions/workflows/build-iso.yml)).
2. Flash the ISO to a USB drive using [BalenaEtcher](https://etcher.balena.io/), [Rufus](https://rufus.ie/), or `dd`.
3. Boot from USB and select **Start SOIA** in GRUB — you land directly on the Live desktop with Antigravity ready.

> [!NOTE]
> Default Live credentials (if ever prompted in CLI mode): user `soia` / password `soia`.

### 2. Install to Disk (Dual-Boot or Full Wipe)
Click **Install SOIA** on the bottom bar in Live mode to launch **Calamares**. Choose Dual-Boot alongside Windows/Linux or a clean install with optional disk encryption.

### 3. Build Locally (Debian Trixie)
```bash
git clone https://github.com/fa4773/SOIA.git
cd SOIA
sudo ./build/build-iso.sh
```
The bootable hybrid ISO (UEFI + Legacy BIOS) is generated at `build/soia-v2-latest-amd64.iso`.

> [!TIP]
> Pass `--without-antigravity` to build a clean open-source ISO that installs Antigravity on first boot via `soia-install-antigravity`.

### 4. Test in QEMU + noVNC (Codespaces / Linux)
```bash
bash build/test-codespace.sh
```

---

## Architecture

SOIA v2 uses a modular **two-stage architecture** built entirely on standard Debian components:

<p align="center">
  <img src=".github/assets/architecture.svg" alt="SOIA v2 Architecture Diagram" width="100%">
</p>

### Boot Modes

| Mode | How to start | What you get |
| :--- | :--- | :--- |
| **Live Desktop (Default)** | GRUB entry 1 (*Start SOIA*) | Instant autologin into Wayland `labwc` + `Waybar`, Wi-Fi picker, and Antigravity ready without touching your disk. |
| **Disk Install (Dual-Boot)** | **Install SOIA** button on Waybar | Graphical **Calamares** installer with `os-prober` for Windows/Linux Dual-Boot or full-disk install. |
| **Live + USB Persistence** | GRUB entry 2 (*USB Persistence*) | Immutable live OS with persistent storage for files, Wi-Fi networks, and credentials on the USB stick. |
| **Expert Mode (Level 0 CLI)** | GRUB → *Advanced* → *Pure Console* | Ultra-light `tty1` text console (~250 MB RAM) running `soia-session` and Antigravity CLI (`agy`). |

### Flexible Persistence (`soia-setup-persistence`)
Run `soia-setup-persistence` at any time to configure how your data lives:
1. **Local Disk / External NVMe** — Dedicated GPT layout (`EFI` + `SOIA_ROOT` + `SOIA_HOME`) with optional **LUKS2** encryption.
2. **Portable USB** — Live ISO paired with an optionally encrypted `persistence` partition (`/home`, NetworkManager, `/etc/ssh`).
3. **Cloud-First / Stateless** — Boots cleanly into RAM (`toram`), mounts Google Drive via `rclone` (`soia-rclone@.service`), and restores your setup from a private Git repo.

---

## Reference

<details>
<summary><strong>Keyboard Shortcuts (Wayland <code>labwc</code>)</strong></summary>

<br>

| Shortcut | Action |
| :--- | :--- |
| `Super + A` | Launch **Antigravity Desktop** (with `gnome-libsecret`) |
| `Super + B` | Launch **Browser** (Google Chrome, fallback Firefox ESR) |
| `Super + Enter` | Open Wayland terminal (`foot`) |
| `Super + F` | Maximize / Restore active window |
| `Super + Q` / `Alt + F4` | Close active window |
| `Alt + Tab` | Switch window |
| `Super + Shift + E` | Exit Level 2 GUI and return to Level 0 CLI |

</details>

<details>
<summary><strong>Repository Structure</strong></summary>

```text
SOIA/
├── README.md                          # Project overview & documentation
├── LICENSE                            # MIT License
├── app-icon.svg                       # Application icon
├── .github/
│   ├── assets/                        # Logos, hero preview & architecture diagrams
│   └── workflows/build-iso.yml        # Automated Debian Trixie ISO CI build
├── config/
│   ├── networkmanager/                # Auto time-sync dispatcher hook
│   ├── pam/                           # Silent gnome-keyring PAM unlock
│   ├── systemd/                       # tty1 session & rclone user services
│   └── wayland/                       # labwc, Waybar (Light Mode), foot & wallpaper
├── scripts/
│   ├── soia-session.sh                # Level 0 CLI entrypoint (agy loop)
│   ├── soia-gui.sh                    # Transition from Level 0 to Level 2 Wayland
│   ├── soia-install-antigravity.sh    # First-boot Antigravity CLI & Desktop installer
│   ├── soia-setup-persistence.sh      # Local / USB / Cloud-First persistence wizard
│   ├── soia-update.sh                 # One-click OS & Antigravity updater
│   └── soia-*.sh                      # Browser, Wi-Fi, Power, Time-Sync & Installer helpers
└── build/
    ├── build-iso.sh                   # Debian Trixie live-build ISO generator
    ├── test-codespace.sh              # QEMU + noVNC test harness
    └── grub/grub.cfg                  # UEFI/BIOS GRUB boot menu
```

</details>

---

## Roadmap

SOIA is actively evolving through real daily use. Upcoming ergonomic and distribution improvements include:

- [x] **Quick Volume Slider** — Interactive PipeWire volume slider right on Waybar (`soia-volume`) with scroll & mute support alongside agent control.
- [x] **Built-in Screenshot & Screen Recording** — Preinstalled `grim` + `wf-recorder` for instant Wayland captures and demo clips.
- [x] **GitHub Releases** — Automated direct downloadable ISO images attached to `v2.0-latest` releases.
- [ ] **Quick Brightness Control** — One-click screen brightness slider for laptops.
- [ ] **Dedicated Website** — Product landing page, interactive demos, and full user guide.
- [ ] **Internationalization** — Seamless English/Italian (and multi-language) first-boot keyboard & locale selector.

---

## Contributing & License

SOIA is open-source under the [MIT License](LICENSE). Ideas, pull requests, and real-world feedback on what should be handled by the AI agent vs. quick manual controls are warmly welcome!

> **Note:** SOIA is an independent open-source project and is not affiliated with or endorsed by Google.
