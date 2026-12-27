# omarchy-pro

A shareable, update-safe desktop override suite for [Omarchy](https://omarchy.org/) that transforms the bar, dock, widgets, themes, animations, frosted glass effects, settings experience, and shortcuts into a cohesive, premium environment familiar to people coming from **Windows** and **macOS**.

> **Update-safe by design:** Every override lives strictly inside `~/.config/` and `~/.local/`. Nothing in `/usr/share/omarchy/` is ever modified.

## What's Included

- **3 Switchable Desktop Presets** (`Hybrid`, `macOS`, `Windows 11`) with fluid bezier motion curves, workspace sliding, and frosted glass blur layer rules
- **4 Curated Themes** (both **Frosted Glass** and **Minimal Pro** in Dark and Light modes) plus a global `themed/shell.toml.tpl` that upgrades typography, spacing, and hairline borders across stock themes too
- **17 Validated Quickshell Plugins**:
  - `pro.bar` — Floating glassy status bar / taskbar with inner top-edge glass sheen and smooth transitions
  - `pro.clipboard` — Frosted visual clipboard manager (`Super + Ctrl + V` / `Super + Shift + V`) with pinned clips, image previews, live hex color swatches, and link/text filters
  - `pro.dock` — Living Glass Dock with parabolic hover magnification (`1.0×` -> `1.36×`), live hover window thumbnail popovers, and a Downloads & Captures recent-files stack
  - `pro.lock` — Frosted glass lock screen replacing stock `omarchy.lock` with hero clock, user monogram card, battery/media pills, and full PAM + fingerprint unlock
  - `pro.power` — Centered frosted Power & Session HUD (`Super + Esc`) with quick shortcuts (`L / S / O / R / P`) and 5-second destructive countdown confirmation
  - `pro.switcher` — Live visual `Alt + Tab` frosted-glass carousel with real-time Wayland `ScreencopyView` thumbnails and MRU ordering
  - `pro.overview` — Mission Control full-screen workspace & window overview (`Super + Tab`) with live filtering, workspace pills, and cross-desktop window movement
  - `pro.drawer` — Slide-out right-edge frosted Notification Center & Glass Widgets drawer (`Super + N`) with System Vitals sparkline, persistent Quick Scratchpad, Reminders, and live notifications
  - `pro.snap` — Frosted-glass Snap Layouts HUD (`Super + Z`) with 6 visual zones (`50/50`, `70/30`, `3-Col`, `Quadrants`, `Stage`, `Max/Tile`)
  - `pro.launcher` — Spotlight/Raycast-inspired frosted-glass overlay (`Super + Space`) with fuzzy app search, recents frecency, open window switcher (`w `), safe inline calculator (`=`), command palette (`>`), and web search fallback (`? `)
  - `pro.osd` — Frosted-glass pill overlay replacing stock `omarchy.osd` for volume, brightness, mic, and media feedback (auto-positions top-center on Windows 11 bottom taskbar)
  - `pro.clock` — Morphing Dynamic Island (Hybrid: live recording / reminder / media equalizer + clock) with frosted-glass Calendar popup, quick reminders (`+15m`, `+30m`, `+1h`), `12h/24h` toggle, and Do Not Disturb pill
  - `pro.taskbar-apps` — Windows 11 Search + Pinned/Live Open Windows with real desktop app icons and right-click context menu (Focus / Minimize / Maximize / Float / Close), or macOS Spotlight pill
  - `pro.system-menu` — Apple/Start-style menu with About, Pro Settings, All Apps, active preset highlight, quick Dark/Light toggle, Lock, Sleep, Restart, and Shut Down
  - `pro.window-controls` — Active window title with clickable Minimize, Maximize, Float/Tile, and Close controls
  - `pro.workspace-pills` — Expanding workspace pills with `+` new workspace button and clickable Tile/Float toggle
  - `pro.control-center` — Unified Control Center / Quick Settings card with live **MPRIS Now Playing** media card, live **UPower Battery** badge, expandable **Wi-Fi / Bluetooth** quick drawers, 2×3 toggle grid, Volume slider with Mute toggle, Brightness slider, Power Profile strip, and footer actions
- **Standalone Qt Quick / C++ Settings App** (`prosettings`) — 8-section desktop app with live Omarchy theme & language support:
  1. **Desktop & Presets** (Hybrid / macOS / Windows 11 + Workspace Behavior)
  2. **Appearance & Themes** (Color-swatch theme grid, **Custom Accent & Live Theme Studio** with **Match Wallpaper Accent**, **Auto Day / Night Theme Schedule**, Wallpaper gallery, Text Size)
  3. **Effects & Motion** (Animation Feel: Snappy/Fluid/Relaxed/Off, Frosted Glass Blur & Strength, Drop Shadows, Corner Radius, Window Gaps, Active/Inactive Opacity)
  4. **Bar & Dock** (Engine, Position, Background, Visibility, Shelf, **Dock Magnification**, **Visual Pinned Dock App Editor**, **Dynamic Island & Snap HUD** toggles)
  5. **Displays & Audio** (Connected Monitors, live Volume/Mute & Brightness sliders, Night Light)
  6. **Network & Power** (Power Mode, Stay Awake, Screensaver & Lock timeouts, **Lock Screen Media & Power Confirmation** controls, Quick Panels)
  7. **Input & Shortcuts** (**Display Language `en/fr/es/ar` + RTL Support & Multi-Keyboard Layout Manager**, Touchpad Natural Scroll & Speed, Default Browser/Terminal/Editor pickers, searchable shortcut table)
  8. **System & Reset** (Version, Update, live **Health Check / Doctor**, **Backup / Export / Restore Profile**, Reset to Defaults)
- **Unified `omarchy-pro` CLI** for status, preset switching, health checks, and one-command uninstall from anywhere

## Quick Install

Interactive guided setup:

```bash
cd ~/Work/omarchy-pro
./install.sh
```

Or one-line non-interactive install:

```bash
./install.sh --preset hybrid --theme pro-glass-dark --yes
```

Options:
- `--preset <hybrid|macos|windows>` (default: `hybrid`)
- `--theme <pro-glass-dark|pro-glass-light|pro-minimal-dark|pro-minimal-light>` (default: `pro-glass-dark`)
- `--no-build` — skip building/installing the standalone `prosettings` app
- `--welcome` — launch the 3-step First-Run Welcome Wizard after installing
- `--yes` — skip confirmation prompt

## Everyday CLI (`omarchy-pro`)

```bash
omarchy-pro status                       # Active preset, theme, effects & app status
omarchy-pro preset hybrid|macos|windows  # Switch desktop layout preset
omarchy-pro theme pro-glass-light        # Switch theme
omarchy-pro auto-theme enable --day pro-glass-light --night pro-glass-dark --day-hour 7 --night-hour 19
omarchy-pro settings                     # Launch Pro Settings
omarchy-pro welcome                      # Open the 3-step First-Run Welcome Wizard
omarchy-pro update                       # Pull & update while keeping custom effects/themes
omarchy-pro doctor                       # Validate plugins, JSON, binaries & Hyprland config
omarchy-pro uninstall --restore-backup   # Cleanly uninstall & restore previous configs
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
| **Pro Glass Dark** | Frosted glass (`0.72` bar / `0.86` popup alpha) | Dark | Electric sapphire `#5e9eff` |
| **Pro Glass Light** | Frosted alpine white glass | Light | Refined cobalt `#1d63eb` |
| **Pro Minimal Dark** | Crisp matte charcoal (Linear/Raycast feel) | Dark | Violet-indigo `#8b85ff` |
| **Pro Minimal Light** | Warm porcelain matte with hairline borders | Light | Indigo `#4f46e5` |

## Familiar Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `Super + Space` | Open Pro Launcher (Apps, Windows, Commands, Math) |
| `Super + Alt + Space` | Open Omarchy System Menu |
| `Super + Tab` | Mission Control / Workspace Overview |
| `Super + N` | Open Notifications & Widgets Drawer |
| `Super + Z` | Open Snap Layouts HUD |
| `Super + Esc` | Open Power & Session HUD |
| `Super + Ctrl + V` / `Super + Shift + V` | Open Visual Clipboard Manager |
| `Alt + Tab` | Live Visual Window Switcher Carousel |
| `Super + I` / `Super + ,` | Open Pro Settings |
| `Super + E` | Open File Manager |
| `Super + L` | Lock Screen |
| `Super + Alt + L` | Cycle Workspace Layout (Tile / Float / Scroll) |
| `Super + Shift + S` | Take Region Screenshot |
| `Super + M` | Minimize Active Window to Dock |
| `Super + Q` / `Super + W` | Close Active Window |
| `Super + T` | Toggle Floating / Tiling on Active Window |
| `Ctrl + Shift + Esc` | Open System Monitor (`btop`) |

## Build & Test `prosettings`

```bash
cd apps/prosettings
./bin/build
./bin/test -V
```

## Release Packaging & Arch PKGBUILD

Create a reproducible tarball + `SHA256SUMS`:

```bash
bash scripts/package-release.sh v1.6.0 dist
```

Or build an Arch package using [packaging/PKGBUILD](packaging/PKGBUILD).

## Easy Uninstall & Rollback

From anywhere (even if you moved or deleted the git repo):

```bash
omarchy-pro uninstall
# Or also restore your latest pre-install config backups:
omarchy-pro uninstall --restore-backup
```

Or from the repo directory: `./uninstall.sh [--yes] [--restore-backup]`.

## Changelog & License

See [CHANGELOG.md](CHANGELOG.md) for release notes. Licensed under MIT — see [LICENSE](LICENSE).
