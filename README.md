# opro

A shareable, update-safe desktop override suite for [Omarchy](https://omarchy.org/) that transforms the bar, dock, widgets, themes, animations, frosted glass effects, settings experience, and shortcuts into a cohesive, premium environment familiar to people coming from **Windows** and **macOS**.

> **Update-safe by design:** Every override lives strictly inside `~/.config/` and `~/.local/`. Nothing in `/usr/share/omarchy/` is ever modified.

## What's Included

- **3 Switchable Desktop Presets** (`Hybrid`, `macOS`, `Windows 11`) with fluid bezier motion curves, workspace sliding, and frosted glass blur layer rules
- **6 Flagship Themes** (`Opro Glass Dark`, `Opro Glass Light`, `Opro Aurora`, `Opro Sunset`, `Opro Minimal Dark`, `Opro Minimal Light`) plus a universal `themed/shell.toml.tpl` that brings Opro's frosted glass bar, popups, and tooltips to all **23 stock Omarchy themes**
- **18 Validated Quickshell Plugins**:
  - `opro.bar` — Floating glassy status bar / taskbar with width-budgeted section layout, hairline glass sheen, and smooth transitions
  - `opro.image-picker` — Fullscreen frosted-glass Themes & Wallpapers studio replacing stock `omarchy.image-picker` (`Super + Ctrl + T`, `Super + Ctrl + Space`, desktop double-click) with live miniature desktop mockups, palette swatches, resolution badges, and theme filters (`All` / `Opro` / `Omarchy` / `Dark` / `Light`)
  - `opro.capture` — Frosted-glass Capture & Screen-Recording Studio HUD (`Super + Shift + S` / `Super + Shift + 5`) with 7 keyboard modes (region, window, screen, recording studio with audio/mic/webcam toggles, OCR text, QR, color picker)
  - `opro.desktop-menu` — Frosted-glass right-click Desktop Context Menu (`WlrLayer.Bottom` catcher + clamped overlay) for wallpapers, themes, capture, terminal, files, displays, settings, shortcuts, and lock while preserving left double-click wallpapers
  - `opro.shortcuts` — Preset-aware searchable Keyboard Shortcuts Cheatsheet (`Super + /` / `Super + K`) with category pills, keycap badges, and direct click/`Enter` launch
  - `opro.emojis` — Frosted Emoji & Symbol Studio replacing stock `omarchy.emojis` (`Super + .` / `Super + Ctrl + E`) with Unicode categories, curated arrows/math/mac glyphs, persistent recents, `Enter` insert, and `Ctrl+C` copy
  - `opro.clipboard` — Frosted visual clipboard manager (`Super + Ctrl + V` / `Super + Shift + V`) with pinned clips, image previews, live hex color swatches, and link/text filters
  - `opro.dock` — Living Glass Dock with parabolic hover magnification (`1.0×` -> `1.36×`), live hover window thumbnail popovers, and a Downloads & Captures recent-files stack
  - `opro.lock` — Frosted glass lock screen replacing stock `omarchy.lock` with hero clock, user monogram card, battery/media pills, and full PAM + fingerprint unlock
  - `opro.power` — Centered frosted Power & Session HUD (`Super + Esc`) with quick shortcuts (`L / S / O / R / P`) and 5-second destructive countdown confirmation
  - `opro.switcher` — Live visual `Alt + Tab` frosted-glass carousel with real-time Wayland `ScreencopyView` thumbnails and MRU ordering
  - `opro.overview` — Mission Control full-screen workspace & window overview (`Super + Tab`) with live filtering, workspace pills, and cross-desktop window movement
  - `opro.drawer` — Slide-out right-edge frosted Notification Center & Glass Widgets drawer (`Super + N`) with System Vitals sparkline, 6-pill live Opro Suite Status strip (Store, Backup, Devices, Disk %, VPN/UFW, Audio), persistent Quick Scratchpad, Reminders, and live notifications
  - `opro.snap` — Frosted-glass Snap Layouts HUD (`Super + Z`) with 6 visual zones (`50/50`, `70/30`, `3-Col`, `Quadrants`, `Stage`, `Max/Tile`)
  - `opro.launcher` — Spotlight/Raycast-inspired frosted-glass overlay (`Super + Space`) with fuzzy app search, recents frecency, open window switcher (`w `), safe inline calculator (`=`), command palette (`>`), and web search fallback (`? `)
  - `opro.osd` — Frosted-glass pill overlay replacing stock `omarchy.osd` for volume, brightness, mic, and media feedback (auto-positions top-center on Windows 11 bottom taskbar)
  - `opro.clock` — Morphing Dynamic Island (Hybrid: live recording / reminder / media equalizer & transport controls + clock) with frosted-glass Calendar popup, quick reminders (`+15m`, `+30m`, `+1h`), `12h/24h` toggle, and Do Not Disturb pill
  - `opro.taskbar-apps` — Windows 11 Search + Pinned/Live Open Windows with real desktop app icons and right-click context menu (Focus / Minimize / Maximize / Float / Close), or macOS Spotlight pill
  - `opro.system-menu` — Apple/Start-style menu with About, Opro Settings, All Apps, active preset highlight, quick Dark/Light toggle, Lock, Sleep, Restart, and Shut Down
  - `opro.window-controls` — Unified window actions (Minimize, Maximize, Float/Tile, Close or macOS traffic lights) paired with the active app icon & name badge (full window title on hover tooltip)
  - `opro.workspace-pills` — Expanding workspace pills with `+` new workspace button, scroll-wheel switching, and 3-mode layout toggle (`Tile` / `Float` / `Scroll`)
  - `opro.control-center` — Unified Control Center / Quick Settings card with live **MPRIS Now Playing** media card, live **UPower Battery** badge, expandable **Wi-Fi / Bluetooth / VPN** quick drawers, live **Firewall (UFW)** tile, 2×4 toggle grid, Sound slider with **Mixer** launch button & Mute toggle, Brightness slider, Power Profile strip, and footer actions
- **Standalone Qt Quick / C++ Settings App** (`opro-settings`) — 8-section desktop app with live Omarchy theme & language support:
  1. **Desktop & Presets** (Hybrid / macOS / Windows 11 + Workspace Behavior)
  2. **Appearance & Themes** (Color-swatch theme grid, **Custom Accent & Live Theme Studio** with **Match Wallpaper Accent**, **Auto Day / Night Theme Schedule**, Wallpaper gallery, Text Size)
  3. **Effects & Motion** (Animation Feel: Snappy/Fluid/Relaxed/Off, Frosted Glass Blur & Strength, Drop Shadows, Corner Radius, Window Gaps, Active/Inactive Opacity)
  4. **Bar & Dock** (Engine, Position, Background, Visibility, Shelf, **Dock Magnification**, **Visual Pinned Dock App Editor**, **Dynamic Island & Snap HUD** toggles)
  5. **Displays & Audio** (**Interactive Visual Multi-Monitor Arrangement Studio** with drag-to-snap layout canvas, per-display resolution/refresh/scale/rotation, mirror & laptop panel toggles, **15s safe auto-revert guard**, named **Display Profiles**, live Volume/Mute & Brightness sliders, Night Light)
  6. **Network & Power** (Power Mode, Stay Awake, Screensaver & Lock timeouts, **Lock Screen Media & Power Confirmation** controls, Quick Panels)
  7. **Input & Shortcuts** (**Display Language `en/fr/es/ar` + RTL Support & Multi-Keyboard Layout Manager**, Touchpad Natural Scroll & Speed, Browser/Terminal/Editor defaults, **Default File Associations** for Files/Media/PDF/Markdown/Text/Email, **Login Startup Apps** XDG autostart manager, searchable shortcut table)
  8. **System & Reset** (Version, Update, live **Health Check / Doctor**, **Backup / Export / Restore Profile**, Reset to Defaults)
- **Standalone Qt Quick / C++ Software Center** (`opro-store`) — Unified native App Store spanning **Arch Repos (`pacman`)**, **AUR (`yay`/`paru` + AUR RPC v5 + PKGBUILD Inspector)**, **Flatpak & Flathub** (1-click install & enablement), **Snap (`snapd`)** (1-click AUR install & socket activation), and **Mise** (`node`, `python`, `go`, `rust`, `flutter`, CLI tools) with real desktop/theme & cached app icons:
  1. **Discover** (Curated catalog across Browsers, Dev Tools, **Runtimes (mise)**, AI Tools, Creative, Gaming, Media, Productivity with multi-source switching & inline 1-click provider setup)
  2. **Search** (`/` or `Ctrl+F`, live multi-source search with Arch/AUR/Flatpak/Snap/Mise source filters, inline setup callouts & installed badges)
  3. **Installed** (Filterable list of Arch, AUR, Flatpak, Snap, and Mise packages/runtimes with details & removal)
  4. **Updates** (One-click Update All including Mise upgrades + Orphan package & cache cleanup)
  5. **Sources** (Live availability status & 1-click **Install Flatpak & Flathub**, **Install Snap (`snapd`)**, and **Install Mise** setup)
- **Standalone Qt Quick / C++ Device Manager & COM/Serial Console** (`opro-devices`) — Unified hardware & driver inspector across 8 categories:
  1. **Overview** (CPU, RAM, GPU, Kernel, Battery pills + live `udevadm` Hotplug feed + Hardware Report export)
  2. **COM & Serial** (USB-to-Serial & active UART enumeration, chip detection, `uucp`/ACL permission fixer, busy-PID check, and built-in POSIX serial monitor with baud `9600–921600`, `8N1`, Hex View/TX, DTR/RTS toggles, and `Reset Pulse`)
  3. **USB Devices** (Bus topology, `VID:PID`, speed, driver bindings, port reset)
  4. **Storage & Drives** (NVMe/SATA/USB drives & partitions with Mount, Unmount, Open, and Safe Eject)
  5. **PCI & Graphics** (Filterable GPU, Network, Audio, USB/Serial, and Storage controllers with kernel drivers)
  6. **Audio & Input** (PipeWire Sinks/Sources default switcher, Video4Linux cameras, HID devices)
  7. **Network & BT** (Interfaces, MAC/speed, `rfkill` switches, **Bluetooth Scan, Pair & Connect, Trust/Untrust & Forget** manager)
  8. **Firmware & Sensors** (`hwmon` temperatures/fans, `fwupd` firmware devices, CUPS printers)
- **Standalone Qt Quick / C++ System Monitor, Services & Ports** (`opro-monitor`, `Ctrl + Shift + Esc`) — Unified task manager and system inspector across 5 views:
  1. **Performance** (Live scrolling 60-sample charts for CPU, Memory & Swap, Disk R/W, Network RX/TX, per-core CPU bars, Intel/AMD GPU clocks & `hwmon` thermal badges, plus atomic snapshot export)
  2. **Processes** (Filterable & sortable `/proc` task manager, `My Tasks` toggle, Process Inspector with `nice -20..19` scheduling & confirmation-guarded `SIGTERM`/`SIGKILL` with Polkit elevation when needed)
  3. **Services** (`systemctl` user & system units with Start/Stop/Restart controls and live `journalctl` log viewer)
  4. **Ports & Net** (`ss -tulnp` TCP/UDP listening sockets with quick jump to owning process)
  5. **Startup** (`systemctl list-unit-files` boot & login auto-start Enable/Disable manager)
- **Standalone Qt Quick / C++ Backup & Snapshot Manager** (`apps/opro-backup`, `opro backup`) — Unified backup & recovery suite across 4 views:
  1. **Overview** (Overall protection status, quick actions, system snapshot summary, latest config backup & folder sync job cards)
  2. **System Snapshots** (Btrfs / Snapper snapshot timeline, create numbered snapshots, delete selected snapshots, inspect metadata & file diffs, and one-click restore via `limine-snapper-restore` or `snapper undochange` + `omarchy-boot-sync`)
  3. **Desktop & Config Backups** (Atomic `.tar.zst` / `.tar.gz` archives of `~/.config/omarchy`, `~/.config/hypr`, terminal configs (`foot`/`alacritty`/`kitty`/`ghostty`), and `~/.bashrc` / `~/.zshrc` under `~/.local/share/opro/backups/` with SHA-256 verification, pre-restore safety snapshots, retention pruning, and automated `systemd --user` schedules)
  4. **Folder Sync** (Saved `rsync` mirror/archive jobs with dry-run preview, delete-extraneous guard, exclude filters, and collapsible live command output)
- **Standalone Qt Quick / C++ Network, VPN & Firewall Manager** (`apps/opro-network`, `opro network`) — Unified connectivity & security manager across 5 views:
  1. **Overview** (Connectivity state badge, active primary adapter/IPv4/Wi-Fi signal summary, active VPN & UFW firewall status cards, and quick actions)
  2. **Wi-Fi & Hotspot** (Live NetworkManager Wi-Fi scanner with security badges, saved profile connect/forget controls, hidden network join, and native WPA2 Wi-Fi hotspot creation)
  3. **Interfaces & DNS** (Adapter & IPv4 inspector paired with one-click DNS presets — Auto DHCP, Cloudflare `1.1.1.1`, Quad9 `9.9.9.9`, Google `8.8.8.8`, Custom — and Static CIDR IPv4 configuration)
  4. **VPN & Tailscale** (Native WireGuard `.conf` & OpenVPN `.ovpn`/`.conf` import via Desktop Portal file picker, tunnel connect/disconnect/delete controls, and optional Tailscale tailnet status & peer explorer)
  5. **Firewall (UFW)** (Polkit unlock guard that never auto-elevates on launch, quick safety profiles — Home, Office, Strict — active rule search & deletion, and custom port/protocol/CIDR rule builder)
- **Standalone Qt Quick / C++ Disks & Storage Analyzer** (`apps/opro-disks`, `opro disks`) — Unified storage & disk utility across 5 views:
  1. **Overview** (Root volume usage %, physical drive & mounted volume counters, NVMe/hwmon thermal card, removable USB summary, and quick actions)
  2. **Drives & Partitions** (Interactive drive strip with proportional partition map, mount/unmount via `udisksctl`, stdin-safe LUKS unlock/lock, safe removable USB eject, and confirmation-guarded non-system partition formatting)
  3. **Storage Analyzer** (Async folder usage explorer with breadcrumb navigation, cache insight strip, and protected move-to-Trash cleanup)
  4. **Health & SMART** (Sysfs NVMe/block scheduler & temperature telemetry, on-demand `pkexec smartctl` reports, SSD TRIM, and Btrfs filesystem allocation viewer)
  5. **USB Flasher** (Removable-only USB target filter blocking internal/system disks, async SHA-256 verification, and confirmation-guarded `.iso`/`.img` writing with live `dd` progress)
- **Standalone Qt Quick / C++ Audio Mixer & Studio** (`apps/opro-audio`, `opro audio`) — Unified PipeWire mixer & audio router across 5 views:
  1. **Overview** (Default output & mic cards, active streams & PipeWire latency summary, master & microphone faders, live `parec` peak meter, and quick output switcher)
  2. **App Mixer** (Filterable per-app playback & recording volume/mute sliders, `150%` over-amplification option, and one-click `move-sink-input` / `move-source-output` device routing)
  3. **Devices** (Output sinks & input sources, physical port selectors, monitor source visibility toggle, and L/R stereo test tone generator via `paplay`)
  4. **Profiles & BT** (Hardware ALSA/HDMI profiles, Bluetooth codec badge detection — `LDAC`, `aptX HD`, `AAC`, `HFP` — and per-port A/V lip-sync latency offset calibration)
  5. **Studio & Engine** (`pw-metadata` runtime sample rate & quantum presets, live latency estimation, EasyEffects DSP launcher, and confirmation-guarded audio service restart)
- **Unified `opro` CLI** for status, preset switching, settings/store/devices/monitor/backup/network/disks/audio launching, health checks, and one-command uninstall from anywhere

## Quick Install

Interactive guided setup (automatically migrates any prior `omarchy-pro` installation):

```bash
cd ~/Work/opro
./install.sh
```

Or one-line non-interactive install:

```bash
./install.sh --preset hybrid --theme opro-glass-dark --yes
```

Options:
- `--preset <hybrid|macos|windows>` (default: `hybrid`)
- `--theme <opro-glass-dark|opro-glass-light|opro-aurora|opro-sunset|opro-minimal-dark|opro-minimal-light>` (or any of the 23 stock Omarchy themes; default: `opro-glass-dark`)
- `--no-build` — skip building/installing the standalone `opro-settings`, `opro-store`, `opro-devices`, `opro-monitor`, `opro-backup`, `opro-network`, `opro-disks`, and `opro-audio` apps
- `--welcome` — launch the 4-step First-Run Welcome Wizard after installing
- `--yes` — skip confirmation prompt

## Everyday CLI (`opro`)

```bash
opro status                       # Active preset, theme, effects & app status
opro preset hybrid|macos|windows  # Switch desktop layout preset
opro theme opro-glass-light       # Switch theme
opro themes                       # Open frosted-glass Themes Gallery
opro wallpapers                   # Open frosted-glass Wallpapers Gallery
opro auto-theme enable --day opro-glass-light --night opro-glass-dark --day-hour 7 --night-hour 19
opro settings                     # Launch Opro Settings
opro displays                     # Open Visual Multi-Monitor & Display Arrangement Studio
opro store [--updates]            # Launch Opro Store (Arch, AUR, Flatpak, Snap)
opro devices [--serial]           # Launch Opro Devices (Hardware & COM/Serial Monitor)
opro monitor [--services|--ports] # Launch Opro Monitor (Tasks, Telemetry, Services & Ports)
opro backup [--snapshots|--desktop|--sync] # Launch Opro Backup (Btrfs Snapshots, Config Archives & Rsync)
opro network [--wifi|--ethernet|--vpn|--firewall] # Launch Opro Network (Wi-Fi, DNS, VPN & UFW Firewall)
opro disks [--drives|--analyzer|--health|--flasher] # Launch Opro Disks (Partitions, Analyzer, SMART & USB Flasher)
opro audio [--apps|--devices|--profiles|--studio] # Launch Opro Audio (PipeWire Mixer, App Routing & BT Codecs)
opro welcome                      # Open the 4-step First-Run Welcome Wizard
opro update                       # Pull & update while keeping custom effects/themes
opro doctor                       # Validate plugins, JSON, binaries & Hyprland config
opro uninstall --restore-backup   # Cleanly uninstall & restore previous configs
```

## Desktop Presets

| Preset | Bar Position | Dock | Motion Feel |
|---|---|---|---|
| **Hybrid** *(default)* | Top (floating glassy) | Bottom, auto-hide (`first-app`) | Balanced fluid spring |
| **macOS** | Top (floating glassy) | Bottom, always visible | Smooth relaxed spring |
| **Windows 11** | Bottom (floating glassy taskbar) | Off (no double bar) | Crisp snappy spring |

## Themes

| Theme | Aesthetic | Mode | Accent |
|---|---|---|---|
| **Opro Glass Dark** | Frosted glass (`0.72` bar / `0.86` popup alpha) | Dark | Electric sapphire `#5e9eff` |
| **Opro Glass Light** | Frosted alpine white glass | Light | Refined cobalt `#1d63eb` |
| **Opro Minimal Dark** | Crisp matte charcoal (Linear/Raycast feel) | Dark | Violet-indigo `#8b85ff` |
| **Opro Minimal Light** | Warm porcelain matte with hairline borders | Light | Indigo `#4f46e5` |

## Familiar Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `Super + Space` | Open Opro Launcher (Apps, Windows, Commands, Math) |
| `Super + Alt + Space` | Open Omarchy System Menu |
| `Super + Tab` | Mission Control / Workspace Overview |
| `Super + N` | Open Notifications & Widgets Drawer |
| `Super + Z` | Open Snap Layouts HUD |
| `Super + Esc` | Open Power & Session HUD |
| `Super + Ctrl + V` / `Super + Shift + V` | Open Visual Clipboard Manager |
| `Alt + Tab` | Live Visual Window Switcher Carousel |
| `Super + I` / `Super + ,` | Open Opro Settings |
| `Super + E` | Open File Manager |
| `Super + L` | Lock Screen |
| `Super + Alt + L` | Cycle Workspace Layout (Tile / Float / Scroll) |
| `Super + Shift + S` / `Super + Shift + 5` | Open Capture & Screen-Recording Studio |
| `Super + /` / `Super + K` | Open Keyboard Shortcuts Cheatsheet |
| `Super + .` / `Super + Ctrl + E` | Open Emoji & Symbol Studio |
| `Super + Ctrl + T` / `Super + Ctrl + Space` | Open Frosted Themes / Wallpapers Gallery |
| Right-click desktop | Open Frosted Desktop Context Menu |
| `Super + M` | Minimize Active Window to Dock |
| `Super + Q` / `Super + W` | Close Active Window |
| `Super + T` | Toggle Floating / Tiling on Active Window |
| `Ctrl + Shift + Esc` | Open Opro Monitor (Tasks, Telemetry, Services & Ports) |

## Build & Test Standalone Apps (`opro-settings`, `opro-store`, `opro-devices`, `opro-monitor`, `opro-backup`, `opro-network`, `opro-disks`, `opro-audio`)

```bash
cd apps/opro-settings && ./bin/build && ./bin/test -V
cd ../opro-store && ./bin/build && ./bin/test -V
cd ../opro-devices && ./bin/build && ./bin/test -V
cd ../opro-monitor && ./bin/build && ./bin/test -V
cd ../opro-backup && ./bin/build && ./bin/test -V
cd ../opro-network && ./bin/build && ./bin/test -V
cd ../opro-disks && ./bin/build && ./bin/test -V
cd ../opro-audio && ./bin/build && ./bin/test -V
```

**Opro Store Keyboard Shortcuts:** `1`–`5` switch tabs (`Discover`, `Search`, `Installed`, `Updates`, `Sources`), `/` or `Ctrl+F` focuses search, `R` refreshes, `U` opens Updates, `L` toggles live build/task output log, `?` shows shortcuts, `Q` / `Ctrl+Q` quits.

**Opro Devices Keyboard Shortcuts:** `1`–`8` switch hardware views, `M` opens/closes the built-in COM/Serial Monitor, `/` or `Ctrl+F` focuses the filter bar, `R` refreshes all devices, `?` shows shortcuts, `Q` / `Ctrl+Q` quits.

**Opro Monitor Keyboard Shortcuts:** `1`–`5` switch views (`Performance`, `Processes`, `Services`, `Ports & Net`, `Startup`), `/` or `Ctrl+F` focuses the active filter bar, `Space` pauses/resumes live sampling, `R` refreshes telemetry and the active view, `Ctrl+E` exports a diagnostic snapshot, `?` shows shortcuts, `Q` / `Ctrl+Q` quits.

**Opro Backup Keyboard Shortcuts:** `1`–`4` switch views (`Overview`, `Snapshots`, `Desktop`, `Folder Sync`), `/` or `Ctrl+F` focuses the active search filter, `N` creates a desktop backup, `S` creates a system snapshot, `R` refreshes all views, `L` toggles live command output, `?` shows shortcuts, `Q` / `Ctrl+Q` quits.

**Opro Network Keyboard Shortcuts:** `1`–`5` switch views (`Overview`, `Wi-Fi & Hotspot`, `Interfaces & DNS`, `VPN & Tailscale`, `Firewall (UFW)`), `/` or `Ctrl+F` focuses the active filter field, `L` toggles the live command output drawer, `R` refreshes network, VPN, and firewall state, `?` shows shortcuts, `Q` / `Ctrl+Q` quits, `Esc` closes an active dialog, the log drawer, or clears field focus.

**Opro Disks Keyboard Shortcuts:** `1`–`5` switch views (`Overview`, `Drives & Partitions`, `Storage Analyzer`, `Health & SMART`, `USB Flasher`), `/` or `Ctrl+F` focuses drive or folder filters, `L` toggles the live command output drawer, `R` refreshes drives, usage, and health, `?` shows shortcuts, `Q` / `Ctrl+Q` quits, `Esc` closes an active dialog, the log drawer, or clears field focus.

**Opro Audio Keyboard Shortcuts:** `1`–`5` switch views (`Overview`, `App Mixer`, `Devices`, `Profiles & BT`, `Studio & Engine`), `/` or `Ctrl+F` focuses stream filters, `M` toggles mute on the default output device, `L` toggles the live command output drawer, `R` refreshes PipeWire devices and streams, `?` shows shortcuts, `Q` / `Ctrl+Q` quits, `Esc` closes an active dialog, the log drawer, or clears field focus.

## Release Packaging & Arch PKGBUILD

Create a reproducible tarball + `SHA256SUMS`:

```bash
bash scripts/package-release.sh v1.16.0 dist
```

Or build an Arch package using [packaging/PKGBUILD](packaging/PKGBUILD).

## Easy Uninstall & Rollback

From anywhere (even if you moved or deleted the git repo):

```bash
opro uninstall
# Or also restore your latest pre-install config backups:
opro uninstall --restore-backup
```

Or from the repo directory: `./uninstall.sh [--yes] [--restore-backup]`.

## Changelog & License

See [CHANGELOG.md](CHANGELOG.md) for release notes. Licensed under MIT — see [LICENSE](LICENSE).
