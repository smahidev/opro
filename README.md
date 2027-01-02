<div align="center">

<h1>opro</h1>

<p><strong>A living frosted-glass desktop suite for <a href="https://hyprland.org/">Hyprland</a> on Arch, Fedora, Debian/Ubuntu, and openSUSE</strong><br/>
Refined bars, living dock, themes, studio overlays, and 10 native Qt 6 / C++ system applications designed for a cohesive experience from <strong>Windows</strong> and <strong>macOS</strong>.</p>

<p>
  <a href="https://github.com/smahidev/opro/releases/latest"><img src="https://img.shields.io/badge/Release-v2.4.3-5e9eff?style=for-the-badge&logo=github" alt="Release v2.4.3" /></a>
  <a href="https://github.com/smahidev/opro/actions/workflows/ci.yml"><img src="https://github.com/smahidev/opro/actions/workflows/ci.yml/badge.svg" alt="CI Status" /></a>
</p>

<p>
  <img src="https://img.shields.io/badge/Opro-Desktop%20Suite-5e9eff?style=for-the-badge" alt="Opro Desktop Suite" />
  <img src="https://img.shields.io/badge/Hyprland%20%2B%20Quickshell-28%20Plugins-2ee6a6?style=for-the-badge" alt="28 Quickshell Plugins" />
  <img src="https://img.shields.io/badge/Qt%206%20%2F%20C%2B%2B-10%20Native%20Apps-ff8c61?style=for-the-badge" alt="10 Native Apps" />
  <img src="https://img.shields.io/badge/Themes-32%20Total-8b85ff?style=for-the-badge" alt="32 Total Themes" />
  <img src="https://img.shields.io/badge/License-MIT-64748b?style=for-the-badge" alt="MIT License" />
  <img src="https://img.shields.io/badge/Version-v2.4.3-5e9eff?style=for-the-badge" alt="v2.4.3" />
</p>

<p>
  <a href="#quick-install">Quick Install</a> •
  <a href="#desktop-presets">Desktop Presets</a> •
  <a href="#screenshots">Screenshots</a> •
  <a href="#themes-and-wallpapers">Themes</a> •
  <a href="#28-quickshell-plugins">28 Plugins</a> •
  <a href="#10-native-desktop-applications">10 Apps</a> •
  <a href="#keyboard-shortcuts">Shortcuts</a>
</p>

<img src="docs/screenshots/opro-settings-desktop.png" alt="Opro Settings — Desktop & Presets" width="880" />

</div>

> [!NOTE]
> **Update-safe by design:** Every Opro configuration, plugin, theme, preset, and compiled binary lives strictly inside `~/.config/` and `~/.local/`. Nothing in system directories is ever modified, your custom pinned dock apps survive preset switches, and one command restores your original setup cleanly.

## Contents

- [Overview](#overview)
- [Desktop Presets](#desktop-presets)
- [Screenshots](#screenshots)
- [Themes and Wallpapers](#themes-and-wallpapers)
- [28 Quickshell Plugins](#28-quickshell-plugins)
- [10 Native Desktop Applications](#10-native-desktop-applications)
- [Quick Install](#quick-install)
- [Everyday CLI](#everyday-cli)
- [Keyboard Shortcuts](#keyboard-shortcuts)
- [Project Structure and Development](#project-structure-and-development)
- [Uninstall and Rollback](#uninstall-and-rollback)

---

## Overview

- **3 Instant Desktop Layouts:** Switch between **Hybrid** *(default)*, **macOS**, and **Windows 11** ergonomics without losing your pinned dock applications or idle timers.
- **28 Validated Quickshell Plugins:** Unified frosted-glass bar, native system tray, notification toast daemon, PolicyKit authentication dialog with native `fprintd` fingerprint badge, AI Quota monitor with real SVG logos & 1-click installer, merged cross-distro System & Opro Updates widget, Dynamic Island clock with live Open-Meteo weather, optional Desktop Widgets wallpaper layer, living magnification dock with live window previews, Spotlight-style launcher, Mission Control overview, Snap Layouts HUD, Capture Studio, Visual Clipboard, Frosted Lock Screen, and more.
- **10 Native Qt Quick / C++ Apps:** Visual Settings & Display Studio, **Opro Files** *(with Spacebar Quick Look)*, **Opro Setup & Updater**, Multi-Source Software Store (**Arch**, **AUR**, **Flatpak/Flathub**, **Snap**, **Mise**), Device Manager & COM/Serial Console, System Monitor, Backup & Snapshots, Network/VPN/Firewall, Disks & Storage Analyzer, and PipeWire Audio Studio.
- **32 Themes:** 8 curated Opro flagship themes (4 Dark/Light pairs) + 24 ported Omarchy themes with palettes and wallpapers, featuring a universal frosted glass templating (`themed/shell.toml.tpl`) across every installed theme.
- **Shortcut-Aware Multilingual UI:** Built-in hover tooltips display Hyprland keybindings (`Super`, `Ctrl`, `Shift`, `Alt`), with localized `en`, `da`, `fr`, `es`, and RTL `ar` support across apps and plugins.

---

## Desktop Presets

Switch presets anytime from **Opro Settings**, the top/start **System Menu**, or `opro preset <mode>`:

| Preset | Bar Position & Style | Dock Behavior | Rounding & Gaps | Motion Curves | Touchpad Scroll |
|---|---|---|---|---|---|
| **Hybrid** *(default)* | Top, floating glassy Dynamic Island | Bottom, auto-hide (`first-app`) | `12 px` radius · `6 / 10 px` gaps | Balanced fluid spring | Natural scroll |
| **macOS** | Top, flush glassy menu bar (`12h` clock) | Bottom, always visible | `16 px` radius · `10 / 14 px` gaps | Relaxed spring | Natural scroll |
| **Windows 11** | Bottom unified taskbar (`Start`, `Search`, `Tray`) | Off *(no double dock)* | `8 px` radius · `4 / 6 px` gaps | Crisp snappy spring | Standard scroll |

> [!TIP]
> Custom `dock.pinned` applications and `idle` timeouts in `~/.config/opro/shell.json` are automatically preserved whenever you switch between `hybrid`, `macos`, and `windows`. Pass `--reset-pins` to `opro-preset apply <mode>` if you intentionally want the preset's default pin list back.

---

## Screenshots

### Appearance Studio & Multi-Monitor Arrangement

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/opro-settings-themes.png" alt="Opro Settings — Appearance & Flagship Themes" width="100%" /><br/>
      <sub><strong>Appearance &amp; Themes</strong> — Custom Accent Studio and all 32 Themes (8 Opro + 24 Omarchy ported)</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/opro-settings-displays.png" alt="Opro Settings — Visual Display Arrangement Studio" width="100%" /><br/>
      <sub><strong>Display Arrangement Studio</strong> — Drag-to-snap multi-monitor geometry, resolution/refresh/scale/rotation, and 15s revert guard</sub>
    </td>
  </tr>
</table>

### Frosted File Manager (`opro-files`) & Spacebar Quick Look

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/opro-files-overview.png" alt="Opro Files — Frosted-Glass File Manager" width="100%" /><br/>
      <sub><strong>Opro Files</strong> — List &amp; Grid views, image thumbnails, breadcrumbs, bookmarks, mounted drives, and full keyboard shortcuts</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/opro-files-quicklook.png" alt="Opro Files — Spacebar Quick Look Overlay" width="100%" /><br/>
      <sub><strong>Spacebar Quick Look</strong> — Instant inline previews for images, UTF-8 text/code, directories, and metadata with arrow-key stepping</sub>
    </td>
  </tr>
</table>

### Opro Setup & Updater (`opro-installer`)

<p align="center">
  <img src="docs/screenshots/opro-installer-setup.png" alt="Opro Setup — Guided Cross-Distro Installer Wizard" width="820" /><br/>
  <sub><strong>Opro Setup &amp; Updater</strong> — Auto-detects your distro, installs dependencies, guides layout &amp; theme setup, and runs in-GUI updates &amp; AI CLI installs</sub>
</p>

### Unified Software Center (`opro-store`)

<p align="center">
  <img src="docs/screenshots/opro-store-discover.png" alt="Opro Store — Multi-Source Package & Runtime Catalog" width="880" /><br/>
  <sub><strong>Opro Store</strong> — Live full catalogs across Arch (<code>pacman</code>), AUR (with PKGBUILD inspector), Flatpak/Flathub, Snap, and Mise runtimes with infinite scroll and real desktop icons</sub>
</p>

### Native System Suite

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/opro-monitor-performance.png" alt="Opro Monitor — Live System Telemetry" width="100%" /><br/>
      <sub><strong>Opro Monitor</strong> — Live CPU/Memory/Network/Disk charts, per-core bars, Intel/AMD GPU &amp; thermal sensors, processes, systemd units &amp; ports</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/opro-devices-overview.png" alt="Opro Devices — Hardware & COM/Serial Console" width="100%" /><br/>
      <sub><strong>Opro Devices</strong> — Hardware &amp; driver explorer, live hotplug feed, Bluetooth pairing, and POSIX COM/Serial console</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/opro-audio-overview.png" alt="Opro Audio — PipeWire Mixer & Studio" width="100%" /><br/>
      <sub><strong>Opro Audio</strong> — PipeWire per-app routing, live mic peak meter, L/R test chime, Bluetooth codecs (LDAC/aptX HD/AAC), and quantum tuning</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/opro-network-overview.png" alt="Opro Network — Wi-Fi, DNS, VPN & Firewall" width="100%" /><br/>
      <sub><strong>Opro Network</strong> — Wi-Fi &amp; WPA2 hotspot, one-click DNS/Static IPv4, WireGuard/OpenVPN/Tailscale, and UFW firewall rules</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/opro-disks-overview.png" alt="Opro Disks — Partitions, Storage Analyzer & USB Flasher" width="100%" /><br/>
      <sub><strong>Opro Disks</strong> — Drive &amp; partition map, LUKS unlock, async storage analyzer, SMART health, and verified USB ISO flasher</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/opro-backup-overview.png" alt="Opro Backup — Btrfs Snapshots & Config Archives" width="100%" /><br/>
      <sub><strong>Opro Backup</strong> — Limine/Snapper Btrfs snapshots, SHA-256 verified desktop archives, scheduled backups, and rsync folder sync</sub>
    </td>
  </tr>
</table>

---

## Themes and Wallpapers

Opro ships **32 themes**: **8 curated flagship themes** organized into **4 Dark & Light paired families** (3 paired `2.5K` / `4K` wallpapers each), plus **24 ported Omarchy themes** with their palettes and wallpapers, and a universal [themed/shell.toml.tpl](themed/shell.toml.tpl) (`0.74` bar / `0.86` popup / `0.96` tooltip frosted glass) that seamlessly themes every installed theme without touching system directories:

| Family | Dark Slug | Light Slug | Primary Accent | Chrome Opacity (Bar / Popup) | Wallpapers |
|---|---|---|---|---|---|
| **Opro Glass** | `opro-glass-dark` (`#5e9eff`) | `opro-glass-light` (`#1d63eb`) | Sapphire | `0.72` / `0.86` Frosted Glass | 3 + 3 |
| **Opro Aurora** | `opro-aurora` (`#2ee6a6`) | `opro-aurora-light` (`#0d9468`) | Aurora Emerald | `0.72` / `0.86` Frosted Glass | 3 + 3 |
| **Opro Sunset** | `opro-sunset` (`#ff8c61`) | `opro-sunset-light` (`#d9532b`) | Sunset Coral | `0.72` / `0.86` Frosted Glass | 3 + 3 |
| **Opro Minimal** | `opro-minimal-dark` (`#8b85ff`) | `opro-minimal-light` (`#4f46e5`) | Matte Indigo | `0.96` / `0.98` Matte Surface | 3 + 3 |

In **Opro Settings -> Appearance & Themes** and the fullscreen **Frosted Theme Gallery**, every theme family appears as a **single split Dark | Light card** with instant tone toggles. Single-mode or custom themes automatically generate a color-harmonized Light or Dark companion on demand via `opro-theme-helper` (`~/.config/opro/themes/`).

You can also generate live `opro-custom` overlays from any hex color, extract an accent directly from your current wallpaper (**Match Wallpaper Accent**), run **Follow-Current Auto Day/Night Theme** (`opro auto-theme enable`, switching only between Light and Dark of your current theme), and schedule **Automatic Day/Night Light** color warmth via `opro nightlight enable` (backed by native `hyprsunset`).

Opro also unifies desktop branding (`Opro 2.4.3`) in **About** (`fastfetch` via `~/.config/fastfetch/config.jsonc`) and the optional **Plymouth Boot Splash** (`plymouth/opro/`, managed with `opro boot-splash`), preserving custom user configs.

---

## 28 Quickshell Plugins

All `opro.*` plugins are validated JSON manifests and configured via clean `~/.config/opro/shell.json` overrides:

### Bar & Status Widgets (10)

| Plugin | Role | Highlights |
|---|---|---|
| `opro.bar` | Floating Glass Status Bar | Width-budgeted section layout, top specular sheen, and 4-edge shortcut-aware tooltip engine |
| `opro.system-menu` | System / Start Menu | Apple/Start launcher with preset switcher, 3×2 Opro Suite grid, quick appearance mood grid, and session footer |
| `opro.workspace-pills` | Workspace Strip | Expanding pill indicators, `+` create workspace button, mouse-wheel switching, and `Tile` / `Float` / `Scroll` toggle |
| `opro.window-controls` | Window Actions & Title | Unified active app icon + title chip paired with clickable Minimize / Maximize / Float / Close (or macOS traffic lights) |
| `opro.taskbar-apps` | Search & Running Windows | Preset-aware Windows 11 taskbar (`Search`, pinned apps, live windows with context menu) and macOS Spotlight pill |
| `opro.clock` | Morphing Dynamic Island | Live recording / reminder / MPRIS equalizer capsule + frosted calendar popup, cached live Open-Meteo weather (`°C`/`°F`), quick reminders (`+15m`/`+30m`/`+1h`), and DND |
| `opro.control-center` | Unified Control Center | Live MPRIS Now Playing card, UPower battery, Wi-Fi / Bluetooth / VPN drawers, live UFW state, audio mixer shortcut & power profiles |
| `opro.tray` | System Tray | Frosted-glass SNI tray with HiDPI symbolic icon tinting, Nerd Font fallback, and nested submenu drill-down |
| `opro.ai-quota` | AI Quota & Installer | Auto-detects 8 AI CLIs (Antigravity, Claude, Codex, Gemini, OpenCode, Copilot, Cursor, Aider), lets you choose one installed provider for the bar from its closed-state dropdown, shows quota/usage windows, and 1-click installs missing tools |
| `opro.updates` | Unified Updates | Merges System Packages (Arch/AUR, Fedora/dnf/rpm-ostree, Debian/Ubuntu/apt, openSUSE/zypper, Flatpak, Snap) with Opro Suite releases in one bar widget |

### Dock & Workspace Overlays (7)

| Plugin | Trigger | Highlights |
|---|---|---|
| `opro.dock` | Bottom edge / `first-app` | Living glass shelf with `1.0×–1.36×` parabolic magnification, live window thumbnail popovers, pinned apps & Downloads stack |
| `opro.launcher` | `Super + Space` | Spotlight/Raycast overlay for fuzzy apps, files (`f `), open windows (`w `), math & unit conversion (`=`), commands (`>`), and web search (`? `) |
| `opro.switcher` | `Alt + Tab` | Live MRU frosted window carousel with real-time Wayland `ScreencopyView` thumbnails |
| `opro.overview` | `Super + Tab` | Mission Control workspace & window grid with instant text filtering and cross-workspace movement |
| `opro.drawer` | `Super + N` | Right-edge frosted Notification Center, Focus 25m timer, system sparkline, 6-pill live Opro Suite status strip, scratchpad & reminders |
| `opro.snap` | `Super + Z` | 6-layout visual window snapping HUD (`50/50`, `70/30`, `3-Col`, `Quadrants`, `Stage`, `Max/Tile`) |
| `opro.clipboard` | `Super + Shift + V` | Visual clipboard history with pinned clips, image previews, live hex color swatches, and type filters |

### Capture, Gallery & Personalization (6)

| Plugin | Trigger | Highlights |
|---|---|---|
| `opro.image-picker` | `Super + Ctrl + T` / `Ctrl + Space` | Fullscreen frosted Theme & Wallpaper Studio with miniature desktop mockups, palette strips, resolution badges (`5K`/`4K`/`QHD`), and custom theme deletion |
| `opro.capture` | `Super + Shift + S` | 7-mode Screenshot & Screen-Recording Studio HUD (Region, Window, Screen, Recording + Audio/Mic/Webcam, OCR, QR, Color Picker) |
| `opro.emojis` | `Super + .` | Categorized Unicode emoji, arrows, math, and technical symbols studio with persistent recents and direct insert or copy |
| `opro.shortcuts` | `Super + K` | Preset-aware searchable guide to Opro's configured keyboard bindings, one primary shortcut per action, including custom bindings from Opro Settings |
| `opro.desktop-menu` | Desktop right-click | Clamped `WlrLayer.Bottom` context menu for wallpapers, themes, capture, terminal, files, displays, settings, shortcuts, and lock |
| `opro.desktop-widgets` | Settings toggle / IPC | Optional `WlrLayer.Bottom` frosted wallpaper widgets for clock & date, cached live weather, CPU/RAM vitals, and quick note preview (zero idle overhead when off) |

### System HUDs & Lock Screen (5)

| Plugin | Trigger | Highlights |
|---|---|---|
| `opro.osd` | Volume / Brightness / Media keys | Frosted HUD pill with dynamic clearance above the dock or cleanly positioned above the Windows 11 bottom taskbar |
| `opro.notifications` | `org.freedesktop.Notifications` | Native toast daemon with frosted stacks, urgency rails, hover-to-pause timers, inline actions, Clear All, and atomic sync with `opro.drawer` |
| `opro.polkit` | `pkexec` / privileged actions | Frosted PolicyKit authentication dialog with program badges, password toggle, shake feedback, and pulsing `fprintd` fingerprint badge when configured |
| `opro.power` | `Super + Esc` | Centered 5-action Power & Session HUD (`L` / `S` / `O` / `R` / `P`) with uptime chip and 5-second safety confirmation |
| `opro.lock` | `Super + L` | Frosted-glass PAM + fingerprint lock screen with hero clock, user monogram, live battery, and MPRIS media controls |

---

## 10 Native Desktop Applications

Built with **Qt 6**, **Qt Quick**, and **C++** atop the shared [apps/common](apps/common) `OproUi` kit, with live Opro palette hot-reload and 5-locale UI parity (`en`, `da`, `fr`, `es`, `ar`):

| App | CLI Command | Key Capabilities |
|---|---|---|
| **Opro Settings** | `opro settings` / `opro displays` | 8 sections: Presets + Desktop Widgets toggle, Themes + Custom Accent Studio, Effects & Motion curves, Bar & Dock + visual Pinned Apps editor, Drag-to-Snap Multi-Monitor Studio (with 15s revert guard & Display Profiles), Network & Power, Language/Keyboard/Touchpad Gestures & Custom Shortcuts Editor/File Associations/Startup Apps, and Profile Export/Restore + 4-step Welcome Tour (`--welcome`). |
| **Opro Files** | `opro files` | Frosted-glass file manager with List/Grid views, image thumbnails, breadcrumbs + path editor (`Ctrl+L`), search (`Ctrl+F`), hidden files (`Ctrl+H`), bookmarks, deduplicated mounted drives, create/rename/copy/cut/paste/trash, and **Spacebar Quick Look** (images, UTF-8 text/code, directories & metadata). |
| **Opro Setup & Updater** | `opro setup` | Auto-detecting cross-distro GUI installer wizard (`--update-system`, `--install-ai <id>`, `--uninstall`), PTY progress & password modal, and zero-compile prebuilt bundle support. |
| **Opro Store** | `opro store` | Unified Software Center across **Arch (`pacman`)**, **AUR** (`yay`/`paru` + AUR RPC v5 + PKGBUILD viewer), **Flatpak / Flathub**, **Snap (`snapd`)**, and **Mise** (`node`, `python`, `go`, `rust`, `flutter`, CLI tools) with live full catalogs, infinite scroll, 1-click provider setup, real desktop/SVG icons, and direct app launch. |
| **Opro Devices** | `opro devices` | 8 hardware views (`Overview`, `COM & Serial`, `USB`, `Storage`, `PCI & Graphics`, `Audio & Input`, `Network & BT`, `Firmware & Sensors`), live `udevadm` hotplug monitor, Bluetooth scan/pair/trust/forget, `uucp`/ACL permission fixer, and built-in POSIX serial terminal (`9600–921600`, Hex TX/RX, DTR/RTS). |
| **Opro Monitor** | `opro monitor` | Live 60-sample CPU/Memory/Swap/Disk/Network charts, per-core bars, Intel/AMD GPU & `hwmon` thermals, filterable `/proc` task manager (`renice`, `SIGTERM`/`SIGKILL` with Polkit elevation), `systemctl` services + `journalctl` logs, `ss -tulnp` ports, and startup units. |
| **Opro Backup** | `opro backup` | Btrfs / Snapper snapshot timeline + `limine-snapper-restore` / `snapper undochange` rollback, SHA-256 verified atomic `.tar.zst`/`.tar.gz` desktop config archives with pre-restore safety backups, `systemd --user` schedules, and `rsync` folder sync with dry-run preview. |
| **Opro Network** | `opro network` | NetworkManager Wi-Fi scanner + WPA2 hotspot, one-click DNS presets (`Cloudflare`, `Quad9`, `Google`, Custom) & static CIDR IPv4, Desktop Portal `.conf`/`.ovpn` WireGuard/OpenVPN import, Tailscale explorer, and Polkit-guarded UFW firewall profile/rule builder. |
| **Opro Disks** | `opro disks` | Interactive drive & proportional partition strip, unprivileged `udisksctl` mount/eject & stdin-safe LUKS unlock, async `du` Storage Analyzer with protected Trash cleanup, `hwmon`/SMART health + TRIM + Btrfs inspector, and SHA-256 verified removable USB ISO flasher. |
| **Opro Audio** | `opro audio` | PipeWire overview & master/mic gain with live `parec` peak meter, filterable per-app volume (`150%` boost) & stream routing, physical port switching + L/R test chime, ALSA/BT codec (`LDAC`, `aptX HD`, `AAC`, `HFP`) & A/V sync offset, and runtime `pw-metadata` sample rate/quantum controls. |

---

## Quick Install

### One-Line Web Installer *(Zero-Compile, Opens GUI Setup)*

Downloads the latest prebuilt `x86_64` bundle, verifies its SHA-256 checksum, and opens the **Opro Setup** wizard (or runs headless over SSH):

```bash
curl -fsSL https://raw.githubusercontent.com/smahidev/opro/master/scripts/get-opro.sh | bash
```

### Supported Distributions

| Distribution | Mode | Package Manager | Notes |
|---|---|---|---|
| **Arch, CachyOS, EndeavourOS, Garuda, Manjaro** | Full Standalone Desktop *(Hyprland + `opro-shell` + 28 plugins + 10 apps)* | `pacman` | Prebuilt `x86_64` bundle; auto-installs AUR deps |
| **Fedora / Nobara / Bazzite** | Full Standalone Desktop *(Hyprland + `opro-shell` + 28 plugins + 10 apps)* | `dnf` | Native `.rpm` release asset; auto-enables COPR for `quickshell` |
| **Ubuntu / Debian / Pop!_OS / Mint** | Full Standalone Desktop *(Hyprland + `opro-shell` + 28 plugins + 10 apps)* | `apt` | Native `.deb` release asset; auto-enables Ubuntu PPAs for `quickshell` & `hyprland` |
| **openSUSE** | Full Standalone Desktop *(Hyprland + `opro-shell` + 28 plugins + 10 apps)* | `zypper` | Native `.rpm` release asset; auto-adds OBS repo for `quickshell` |

> **Opro Store Note:** Supports **Arch (`pacman`)**, **AUR**, **Flatpak/Flathub**, **Snap**, and **Mise** today; native `apt` and `dnf` store providers are planned for a follow-up release.

### AUR (Arch Linux)

- **`opro`** ([`packaging/PKGBUILD`](packaging/PKGBUILD)) — builds from release tarball
- **`opro-bin`** ([`packaging/opro-bin/PKGBUILD`](packaging/opro-bin/PKGBUILD)) — zero-compile prebuilt bundle
- **`opro-git`** ([`packaging/opro-git/PKGBUILD`](packaging/opro-git/PKGBUILD)) — latest `master` build

### Build from Source / Interactive Guided Setup

Installs cleanly while backing up existing configs:

```bash
git clone https://github.com/smahidev/opro.git opro
cd opro
./install.sh
```

Re-open the GUI manager anytime with `opro setup` (or `opro setup --uninstall`).

### Non-Interactive Install

```bash
./install.sh --preset hybrid --theme opro-glass-dark --install-deps --yes
```

Opro automatically detects your distribution and configures the right setup with no mode flags:
- **Supported Linux distros** (Arch/CachyOS/EndeavourOS/Manjaro, Fedora, Ubuntu/Debian/Mint, openSUSE Tumbleweed): installs the **full standalone Opro desktop** (Hyprland + `opro-shell`, frosted login screen, 28 plugins, 32 themes, and 10 native Qt 6 apps) automatically with zero mode flags, preparing required repos (`AUR`, Fedora `COPR`, Ubuntu `PPA`, openSUSE `OBS`) automatically.

| Flag | Description | Default |
|---|---|---|
| `--install-deps` | Install missing packages & repos via `pacman`, `dnf`, `apt`, or `zypper` | Off |
| `--prebuilt <dir>` | Install precompiled apps from an extracted `opro-bin` bundle | Build from source |
| `--preset <hybrid\|macos\|windows>` | Initial desktop layout preset | `hybrid` |
| `--theme <slug>` | Starting theme (`opro-*` or any installed theme) | `opro-glass-dark` |
| `--no-build` | Skip building & installing the Qt 6 / C++ desktop apps | Build all apps |
| `--welcome` | Launch the 4-step Opro Welcome Wizard right after installation | Off *(prompted interactively)* |
| `--yes`, `-y` | Skip confirmation prompts | Off |

### Start the Opro Desktop

- **Display manager:** install the Opro package *(or run the source installer as root / with passwordless `sudo`)* so `/usr/share/wayland-sessions/opro.desktop` or `/usr/local/share/wayland-sessions/opro.desktop` is present, then log out and choose **Opro** at GDM, SDDM, or LightDM. Source installs also keep a user-local copy at `~/.local/share/wayland-sessions/opro.desktop`.
- **TTY:** run `opro-session`. It sets the standard Wayland session environment and launches Hyprland with Opro's shell.
- **Optional frosted greetd login screen:** `opro greeter enable --force`.

---

## Everyday CLI

```bash
# Status, Presets & Appearance
opro status                                       # Active preset, theme, night light, effects & apps
opro version                                      # Print installed Opro suite version
opro-session                                      # Launch the Opro Wayland session (TTY / compositor)
opro preset <hybrid|macos|windows>                # Switch preset (preserves pins, idle, clock 24h & plugins)
opro-preset apply <preset> --keep-layout          # Update preset hooks while preserving bar & dock layout
opro-preset apply <preset> --reset-pins           # Switch preset and restore default dock pins
opro theme <slug>                                 # Apply any Opro or installed theme
opro theme-mode <dark|light|toggle>               # Switch current active theme family to Dark or Light
opro themes                                       # Open fullscreen Frosted Themes Gallery (split Dark|Light cards)
opro wallpapers                                   # Open fullscreen Frosted Wallpapers Gallery
opro auto-theme enable --day-hour 7 --night-hour 19          # Follow-current theme Light/Dark day-night schedule
opro nightlight enable --start 20 --end 7 --temp 4000

# Applications & Overlays
opro settings [--displays|--startup|--defaults]   # Open Opro Settings
opro displays                                     # Open Visual Display Arrangement Studio
opro store [--updates|--sources|--installed]      # Open Opro Store Software Center
opro devices [--serial|--bluetooth]               # Open Opro Devices & COM/Serial Monitor
opro monitor [--processes|--services|--ports|--startup]
opro backup [--snapshots|--desktop|--sync]
opro network [--wifi|--ethernet|--vpn|--firewall]
opro disks [--drives|--analyzer|--health|--flasher]
opro audio [--apps|--devices|--profiles|--studio]
opro files [--quicklook <file>]                   # Open Opro Files or Spacebar Quick Look directly
opro boot-splash <status|enable|disable>          # Manage the Opro Plymouth boot splash
opro capture | shortcuts | emojis | welcome

# Maintenance
opro updates [--json|--refresh|--print-command <target>] # Check unified System & Opro updates across distros
opro update [--all|--system] [--no-build] [--no-pull] [--repo dir] # Update Opro (or System + Opro) while preserving custom tweaks
opro doctor                                       # Check binaries, Wayland session entry, plugins, PAM/greeter, keybindings & all 32 themes
opro repair                                       # Repair Opro greeter setup; report theme/keybinding issues safely
opro uninstall [--yes] [--restore-backup]         # Cleanly remove opro from anywhere
```

---

## Keyboard Shortcuts

Presets bind consistent ergonomics inside `presets/*/hypr-standalone.lua`:

| Shortcut | Action |
|---|---|
| `Super + Space` | Open **Opro Launcher** (Apps, Files, Windows, Math, Commands, Web) |
| `Super + Return` | Open Terminal |
| `Super + Shift + B` | Open Browser |
| `Super + Shift + Alt + B` | Open Private Browser Window |
| `Super + C` / `Super + V` | Copy / Paste (forwards `Ctrl+Shift+C`/`V` in terminals) |
| `Alt + Tab` | Cycle forward through the Live Visual Window Switcher |
| `Alt + Shift + Tab` | Cycle backward through the Live Visual Window Switcher |
| `Super + Tab` | Mission Control Workspace & Window Overview |
| `Super + 1–0` | Switch to workspace 1–10 on the focused monitor |
| `Super + Shift + 1–0` | Move focused window to workspace 1–10 and follow |
| `Super + Shift + Alt + 1–0` | Move focused window to workspace 1–10 without following |
| `Super + N` | Notifications & Widgets Drawer |
| `Super + Shift + ,` | Dismiss all notifications |
| `Super + Ctrl + Alt + ,` | Toggle Do Not Disturb |
| `Super + Z` | Snap Layouts HUD |
| `Super + Esc` / `XF86PowerOff` | Power & Session HUD |
| `Super + Shift + V` | Visual Clipboard Manager |
| `Super + Shift + S` | Capture & Screen-Recording Studio |
| `Print` | Capture a full-screen screenshot |
| `Shift + Print` | Select a region to capture |
| `Ctrl + Print` | Select a window-sized area to capture |
| `4` / `5` / `6` / `7` *(Capture Studio)* | Start/stop recording · OCR text · scan QR · pick screen color |
| `Super + K` | Visual Keyboard Shortcuts Cheatsheet |
| `Super + .` | Emoji & Symbol Studio |
| `Super + Ctrl + T` | Frosted Themes Gallery |
| `Super + Ctrl + Space` | Frosted Wallpapers Gallery |
| `Super + I` *(Hybrid/Win)* · `Super + ,` *(macOS)* | Open **Opro Settings** |
| `Super + E` | Open **Opro Files** |
| `Super + L` | Lock Screen |
| `Super + Alt + L` | Cycle Workspace Layout (`Tile` / `Float` / `Scroll`) |
| `Super + Backspace` | Toggle focused-window transparency |
| `Super + Shift + Backspace` | Toggle window gaps and borders |
| `Super + Ctrl + Backspace` | Toggle focused-window square aspect |
| `Super + S` | Toggle Scratchpad |
| `Super + Alt + S` | Move focused window to Scratchpad |
| `Super + \`` | Toggle Quake Console |
| `Super + Shift + \`` | Move focused window to Quake Console |
| `Super + Alt + I` | Cycle input method / keyboard layout forward |
| `Super + Alt + Shift + I` | Cycle input method / keyboard layout backward |
| `Super + T` | Toggle focused window floating / tiled |
| `Super + J` | Toggle split orientation |
| `Super + F` | Toggle fullscreen |
| `Super + Alt + F` *(Hybrid/macOS)* · `Super + Up` *(Windows 11)* | Maximize active window |
| `Super + Shift + ←/→/↑/↓` | Swap focused window in direction |
| `Super + M` | Minimize focused window |
| `Super + Q` | Close focused window |
| `Ctrl + Shift + Esc` | Open **Opro Monitor** |
| `Super + Ctrl + A` | Open **Opro Audio** |
| `Super + Ctrl + B` | Open **Opro Devices** (Bluetooth) |
| `Super + Ctrl + D` | Open **Opro Settings** (Displays) |
| `Super + Ctrl + N` | Open **Opro Network** |
| `Super + Ctrl + H` | Open **Opro Devices** |
| Desktop right-click | Open Frosted Desktop Context Menu |
| Touchpad 3-finger Up / Down | Overview / **Opro Launcher** *(customizable in Opro Settings)* |
| Touchpad 4-finger Up | Notifications & Widgets Drawer *(customizable in Opro Settings)* |

<details>
<summary><strong>Per-Application Shortcuts (Files, Store, Devices, Monitor, Backup, Network, Disks, Audio)</strong></summary>

| Application | Navigation & Search | Actions & Tools |
|---|---|---|
| **Opro Files** | `Alt+Left/Right/Up` · `Ctrl+L` Path · `Ctrl+F` Search | `Space` Quick Look · `Ctrl+H` Hidden · `Ctrl+Shift+N` Folder · `F2` Rename · `Del` Trash |
| **Opro Store** | `1`–`5` Tabs · `/` or `Ctrl+F` Search · `U` Updates | `R` Refresh · `L` Build Log · `?` Help · `Q` / `Ctrl+Q` Quit |
| **Opro Devices** | `1`–`8` Categories · `/` or `Ctrl+F` Filter | `M` Toggle Serial Monitor · `R` Refresh · `?` Help · `Q` / `Ctrl+Q` Quit |
| **Opro Monitor** | `1`–`5` Views · `/` or `Ctrl+F` Filter | `Space` Pause Telemetry · `R` Refresh · `Ctrl+E` Export JSON · `?` Help · `Q` / `Ctrl+Q` Quit |
| **Opro Backup** | `1`–`4` Views · `/` or `Ctrl+F` Filter | `N` New Desktop Backup · `S` New Snapshot · `R` Refresh · `L` Log · `?` Help · `Q` / `Ctrl+Q` Quit |
| **Opro Network** | `1`–`5` Views · `/` or `Ctrl+F` Filter | `R` Refresh · `L` Live Log · `?` Help · `Esc` Close Dialog/Log · `Q` / `Ctrl+Q` Quit |
| **Opro Disks** | `1`–`5` Views · `/` or `Ctrl+F` Filter | `R` Refresh · `L` Live Log · `?` Help · `Esc` Close Dialog/Log · `Q` / `Ctrl+Q` Quit |
| **Opro Audio** | `1`–`5` Views · `/` or `Ctrl+F` Filter | `M` Mute Default Output · `R` Refresh · `L` Live Log · `?` Help · `Esc` Back · `Q` / `Ctrl+Q` Quit |

</details>

---

## Project Structure and Development

```text
opro/
├── apps/
│   ├── common/            # Shared OproUi 1.0 components, Theme watcher, I18n & PortalFilePicker
│   └── opro-*/            # 10 standalone Qt 6 / C++ desktop utilities + QtTest suites
├── bin/                   # Unified `opro`, `opro-session`, `opro-preset`, `opro-plymouth`, and helper CLI tools
├── branding/              # Unified Opro About & Screensaver ASCII branding + `fastfetch.jsonc`
├── wayland-sessions/      # Standard `opro.desktop` entry for GDM/SDDM/LightDM
├── docs/screenshots/      # Curated application screenshots
├── packaging/             # Arch Linux `PKGBUILD`
├── plugins/               # 28 validated Quickshell plugins (`opro.*`) with `en/fr/es/ar` i18n
├── plymouth/              # Opro frosted-glass Plymouth boot splash theme
├── presets/               # `hybrid`, `macos`, and `windows` `shell.json` + Hyprland Lua configs
├── scripts/               # Regression checks (`test-preset-pins.sh`, `test-config-preservation.sh`) & release packager
├── themed/                # Universal frosted-glass template (`shell.toml.tpl`) for installed themes
├── themes/                # 8 flagship Opro themes (4 Dark/Light pairs) + 24 ported Omarchy themes with wallpapers
├── install.sh             # Non-destructive guided & scriptable installer
└── uninstall.sh           # Clean uninstaller & `.pre-opro` backup restorer
```

### Build and Run All Tests

```bash
# Preset & config preservation checks
bash -n install.sh uninstall.sh bin/opro bin/opro-session bin/opro-preset scripts/package-release.sh scripts/test-preset-pins.sh scripts/test-config-preservation.sh
python3 -m py_compile bin/opro-theme-helper plugins/opro.image-picker/scan-themes.py
bash scripts/test-preset-pins.sh
bash scripts/test-config-preservation.sh

# Build and run QtTest suites for every native application
for app in opro-settings opro-store opro-devices opro-monitor opro-backup opro-network opro-disks opro-audio opro-files opro-installer; do
  (cd "apps/$app" && ./bin/build && ./bin/test -V)
done
```

### Release Packaging and Arch PKGBUILD

Build reproducible release archives (`.tar.gz`, `opro-bin`, `.deb`, `.rpm`) with verified `SHA256SUMS`:

```bash
bash scripts/package-release.sh v2.4.3 dist
bash scripts/package-deb.sh v2.4.3 dist
bash scripts/package-rpm.sh v2.4.3 dist
```

Or build an Arch Linux package using [packaging/PKGBUILD](packaging/PKGBUILD).

---

## Uninstall and Rollback

Remove `opro` cleanly from anywhere (even if the repository directory was moved or deleted):

```bash
opro uninstall
# Restore pre-install backups of shell.json and hyprland.lua:
opro uninstall --restore-backup
```

Or run `./uninstall.sh [--yes] [--restore-backup]` from inside the repository.

---

## Changelog & License

- Release history: [CHANGELOG.md](CHANGELOG.md)
- License: MIT — see [LICENSE](LICENSE)
