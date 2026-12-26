# omarchy-pro

A shareable, update-safe desktop override suite for [Omarchy](https://omarchy.org/) that transforms the bar, dock, widgets, themes, settings experience, and shortcuts into a cohesive, premium environment familiar to people coming from **Windows** and **macOS**.

> **Update-safe by design:** Every override lives strictly inside `~/.config/` and `~/.local/`. Nothing in `/usr/share/omarchy/` is ever modified.

## What's Included

- **3 Switchable Desktop Presets** (`omarchy-pro-preset apply <hybrid|macos|windows>`)
- **4 Curated Themes** (both **Frosted Glass** and **Minimal Pro** in Dark and Light modes) plus a global `themed/shell.toml.tpl` that upgrades typography, spacing, and hairline borders across stock themes too
- **5 Validated Quickshell Plugins**:
  - `pro.bar` — Floating glassy status bar / taskbar engine
  - `pro.system-menu` — Apple/Start-style menu with About, Settings, All Apps, layout switcher, Lock, Sleep, Restart, Shut Down
  - `pro.window-controls` — Active window title with clickable Minimize, Maximize, Float/Tile, and Close controls
  - `pro.workspace-pills` — Expanding pill workspace switcher with `+` new workspace button and clickable Tile/Float toggle
  - `pro.control-center` — Unified Control Center / Quick Settings card with 2×3 quick toggle grid, Volume & Brightness sliders, Power Profile strip, and footer actions
- **Standalone Qt Quick / C++ Settings App** (`prosettings`) — Visual two-pane desktop app with live Omarchy theme & language support, keyboard shortcuts, and atomic `shell.json` updates
- **Menu Extensions** (`extensions/omarchy-menu.jsonc`) — Adds Pro Settings and Desktop Layout entries to the built-in Omarchy menu

## Quick Install

```bash
git clone <your-repo-url> omarchy-pro
cd omarchy-pro
./install.sh --preset hybrid --theme pro-glass-dark
```

Options:
- `--preset <hybrid|macos|windows>` (default: `hybrid`)
- `--theme <pro-glass-dark|pro-glass-light|pro-minimal-dark|pro-minimal-light>` (default: `pro-glass-dark`)
- `--no-build` — skip building/installing the standalone `prosettings` app
- `--yes` — skip confirmation prompt

## Desktop Presets

| Preset | Bar Position | Dock | Philosophy |
|---|---|---|---|
| **Hybrid** *(default)* | Top (floating glassy) | Bottom, auto-hide (`first-app`) | Best of macOS clarity + Windows ergonomics |
| **macOS** | Top (floating glassy) | Bottom, always visible | Familiar macOS menu bar & dock workflow |
| **Windows 11** | Bottom (floating glassy taskbar) | Off (no double bar) | Unified Start taskbar with bottom-right clock |

Switch anytime from **Pro Settings**, the **System Menu** on the bar, or the CLI:

```bash
omarchy-pro-preset status
omarchy-pro-preset apply macos
omarchy-pro-preset apply windows
omarchy-pro-preset apply hybrid
```

## Themes

| Theme | Aesthetic | Mode | Accent |
|---|---|---|---|
| **Pro Glass Dark** | Frosted glass (`0.72` bar / `0.86` popup alpha) | Dark | Electric sapphire `#5e9eff` |
| **Pro Glass Light** | Frosted alpine white glass | Light | Refined cobalt `#1d63eb` |
| **Pro Minimal Dark** | Crisp matte charcoal (Linear/Raycast feel) | Dark | Violet-indigo `#8b85ff` |
| **Pro Minimal Light** | Warm porcelain matte with hairline borders | Light | Indigo `#4f46e5` |

Each theme ships with 3 curated high-resolution wallpapers (sourced from Omarchy's stock high-res photography collection so the repo stays offline-friendly and crisp at 4K/5K; swap them freely in `~/.config/omarchy/themes/<slug>/backgrounds/`).

## Familiar Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `Super + Space` | Open Apps & Launcher |
| `Super + I` / `Super + ,` | Open Pro Settings |
| `Super + E` | Open File Manager |
| `Super + L` | Lock Screen |
| `Super + Alt + L` | Cycle Workspace Layout (Tile / Float / Scroll) |
| `Super + Shift + S` | Take Region Screenshot |
| `Alt + Tab` | Switch Between Open Windows |
| `Super + M` | Minimize Active Window to Dock |
| `Super + Q` / `Super + W` | Close Active Window |
| `Super + T` | Toggle Floating / Tiling on Active Window |
| `Ctrl + Shift + Esc` | Open System Monitor (`btop`) |

## Pro Settings App Shortcuts

| Key | Action |
|---|---|
| `1` – `7` | Switch settings section |
| `Up` / `Down` | Navigate sidebar |
| `R` | Refresh desktop state |
| `?` | Show shortcuts dialog |
| `Q` | Quit |

## Build & Test `prosettings`

```bash
cd apps/prosettings
./bin/build
./bin/test -V
```

## Rollback / Uninstall

```bash
./uninstall.sh
```

Or revert individual components with standard Omarchy commands:

```bash
omarchy bar reset
omarchy refresh shell
```

Timestamped backups of any modified config (`shell.json`, `omarchy-menu.jsonc`, `hyprland.lua`) are saved alongside the originals before installing.

## License

MIT — see [LICENSE](LICENSE).
