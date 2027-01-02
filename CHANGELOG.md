# Changelog

All notable changes to **opro** (formerly `omarchy-pro`) are documented in this file.

## [2.5.0] - 2027-01-02

### Added
- **Keyboard & AT-SPI2 accessibility pass (`apps/common/qml/OproUi/`, 8 native apps, 4 core shell popups):** Added `Accessible.*` roles/names/states, focusable navigation tabs, 2px focus rings, and keyboard controls across shared `OproUi` components, `opro-store`, `opro-files`, `opro-network`, `opro-disks`, `opro-audio`, `opro-monitor`, `opro-devices`, `opro-backup`, `opro.launcher`, `opro.control-center`, `opro.lock`, and `opro.power`, backed by offscreen `QAccessible` assertions.
- **Complete Danish (`da.json`) translation parity & CI gate (`apps/opro-settings/src/i18n/da.json`, `.github/workflows/ci.yml`):** Filled all 226 missing Danish keys in `opro-settings` (554/554, bringing all 10 native apps to 100% parity) and extended CI to enforce app and plugin i18n key/placeholder/plural parity.

### Changed
- **CI hygiene (`.github/workflows/ci.yml`, `.github/workflows/release.yml`):** Bumped `actions/checkout` (`@v7`), `actions/upload-artifact` (`@v7`), and `actions/download-artifact` (`@v8`) off Node 20 onto Node 24.

### Fixed
- **Opro Store non-Arch polish (`apps/opro-store`):** Automatically run `apt-get update` inside a single `pkexec` call before `apt-get install`/`--only-upgrade` when APT metadata is stale or missing; harden `dnf5` parsing (case-insensitive `Obsoleting packages` cutoff, repo-noise skipping, `parseDnfInfo` leading-line filtering, offline `-C` orphan queries, positional `m_dnfBin`) and `zypper` handling (package-name validation, exit code `106` resilience, `Repository` header preservation).

## [2.4.7] - 2027-01-02

### Fixed
- **Deferred shell restart during GUI updates (`install.sh`, `bin/opro`, `bin/opro-updates`, `opro-installer`):** Honor `OPRO_DEFER_SHELL_RESTART=1` in `install.sh` and release-update sub-installs to eliminate mid-update `qs` termination and double restarts, and emit/handle `@@OPRO_SHELL_RESTART_NEEDED` for both release and local-repo updates.
- **Detached `opro-shell` lifecycle (`bin/opro-shell`, `plugins/opro.updates/BarWidget.qml`):** Launch `qs` in its own session (`setsid -f`), add `restart --detached`, and auto-detach `opro-shell restart` when invoked from inside `qs` so even upgrades from older releases survive shell exit.
- **Atomic shell/plugin directory sync (`install.sh`):** Swap `plugins/opro.*` and `$LOCAL_SHARE/shell` via dot-prefixed staging directories (`atomic_sync_dir`) so the running shell never sees missing or half-copied files mid-update.

## [2.4.6] - 2027-01-02

### Fixed
- **Debian/Ubuntu Polkit, NetworkManager & XDG deps (`lib/opro-platform.sh`, `opro-installer`, `package-deb.sh`, `package-rpm.sh`):** Include `pkexec` (`pkexec | policykit-1` in `.deb`, `polkit` in `.rpm`), `network-manager`, and `xdg-utils` so Ubuntu 24.04+ and Fedora/openSUSE installs can run elevated Opro Store/Network/Disks/Backup actions out of the box.
- **Stale `/usr/bin/opro-*` upgrade guard (`install.sh`, `bin/opro`):** Only reuse preinstalled `/usr/bin/opro-*` binaries when `/usr/share/opro/VERSION` matches the installer version (or `OPRO_USE_SYSTEM_APPS=1` is explicitly set), rebuild/warn when mismatched, and report system-vs-user version skew in `opro doctor`.
- **DNF5 `repoquery` catalog filtering (`apps/opro-store`):** Pass `-q` to `dnf repoquery` calls and validate package names in `parseDnfRepoquery()` and orphan parsing so `dnf5` repository-progress lines containing `|` pipes cannot pollute the software catalog.
- **Standalone MIME defaults (`install.sh`):** Replace terminal `inode/directory` defaults (such as `kitty-open.desktop`) with `opro-files.desktop` while preserving real file managers, and populate unset `http`/`https` handlers when a browser `.desktop` is installed.

## [2.4.5] - 2027-01-02

### Fixed
- **Monitor settings persistence (`bin/opro-exec`, `presets/`, `bin/opro-preset`, `install.sh`, `uninstall.sh`, `opro-settings`):** Persist display scale, resolution, rotation, layout, mirror, and internal-panel state to `~/.config/hypr/opro-monitors.{json,lua,conf}`, load them in all Lua and Hyprlang presets, and include `opro-monitors.*` and `opro-gestures.*` in profile export/import so display settings survive updates, preset switches, `hyprctl reload`, and reboots.
- **Active wallpaper preservation (`bin/opro-theme`):** Add `--keep-bg` and use it in `opro-theme sync-current` so updates keep the user's current wallpaper instead of resetting to the theme's first background.
- **Managed user config preservation (`install.sh`):** Stop overwriting existing `hypridle.conf`, `ghostty/config`, `foot/foot.ini`, `starship.toml`, and `fastfetch/config.jsonc` on updates while migrating legacy bare `dpms` commands in-place and skipping no-op `hyprland.{lua,conf}` rewrites.
- **Local git-repo updates with `pull.rebase=true` (`bin/opro`):** Pass `--no-rebase` to `git pull --ff-only` so source-repo updates no longer exit `128` when global `pull.rebase=true` is enabled alongside unstaged changes.

## [2.4.4] - 2027-01-02

### Added
- **Wayland session launcher (`bin/opro-session`, `wayland-sessions/opro.desktop`):** Add a canonical `opro-session` launcher and standard Wayland session desktop entry, delegate `greeter/session` to it, and wire source/user/system install, uninstall, and Arch/deb/rpm packaging.
- **Native Opro Store providers (`apps/opro-store`):** Add native `apt`, `dnf`, and `zypper` package search, installed listing, updates, details, install, remove, and update support alongside Arch/AUR, Flatpak, Snap, and Mise.
- **Standalone desktop integration audit (`bin/opro`):** Add advisory checks in `opro doctor` for Polkit agents (with `x86_64-linux-gnu` and `aarch64-linux-gnu` lookup paths), XDG Desktop Portals, PipeWire/WirePlumber, NetworkManager, Bluetooth, default browser/file manager/terminal, and MIME associations.
- **Cross-distro artifact CI (`scripts/test-distro-artifacts.sh`):** Verify native package/bundle install, upgrade, config preservation, and uninstall for Arch (`opro-bin`), Ubuntu (`.deb`), Fedora (`.rpm`), and openSUSE (`.rpm`).

### Changed
- **Onboarding polish (`opro-settings`, `opro-installer`):** Add a live Display Language selector on Welcome Step 0 (with synced `currentIndex` and popup-safe keyboard shortcuts), complete the 10-App Suite grid (adding Opro Files and Opro Setup), tighten RTL-aware keyboard step navigation bounds, and add AT-SPI2 accessibility metadata (`checkable`/`checked`, `selectable`/`selected`, names, and descriptions).

### Fixed
- **Minimal-container file comparisons (`bin/opro`, `scripts/test-distro-artifacts.sh`):** Replace `cmp -s` with `sha256sum` helpers so Arch and other minimal containers without `diffutils` pass verification.

## [2.4.3] - 2027-01-02

### Fixed
- **Window controls on empty workspaces:** Only trust `Hyprland.activeToplevel` when it belongs to the active workspace (or an open special workspace), so Quickshell 0.3.2's stale active toplevel no longer keeps window controls visible after switching to an empty workspace; also track scratchpad/qconsole special workspaces correctly.

## [2.4.2] - 2027-01-02

### Changed
- **Bar updater workflow:** Run system and Opro updates directly from the Updates widget, with inline progress and administrator authentication, instead of opening the updater window.

### Fixed
- **Volume and brightness OSD:** Route argument-bearing shell IPC calls through Quickshell's compatible command path, render progress values alongside their labels, and configure the media keys in every preset.
- **Omarchy GUI updates:** Allow the updater's non-interactive Arch transaction through Omarchy's pacman guard and answer repeated PTY authentication prompts without hanging.

## [2.4.1] - 2027-01-02

### Fixed
- **Opro Updater hanging on interactive package-manager prompts (`bin/opro-updates`):** Use non-interactive flags (`yay -Syu --noconfirm --answerdiff None --answerclean None --answeredit None --answerupgrade None`, `paru -Syu --noconfirm --skipreview`, `pacman --noconfirm`, `dnf -y`, `DEBIAN_FRONTEND=noninteractive apt-get upgrade -y`, `zypper --non-interactive`, `xbps-install -Suy`, `flatpak update -y --noninteractive`) inside `--gui-stream` while keeping interactive CLI/terminal runs unchanged.
- **GUI updater PTY hygiene (`bin/opro-updates`):** Force `LC_ALL=C`, `LANG=C`, `PAGER=cat`, and `GIT_TERMINAL_PROMPT=0` in `--gui-stream` so localized prompts or pagers cannot stall auth detection, and clean up the child process group on cancel/exit.
- **CI & updater regression tests (`.github/workflows/ci.yml`, `scripts/test-arch-standalone.sh`, `scripts/test-opro-update.sh`):** Use a quoted heredoc for plugin JS model tests, use the current OS user in the greeter test, and isolate `OPRO_UPDATES_PATH` with dedicated mock `pacman` and `yay` `--gui-stream` tests.

## [2.4.0] - 2027-01-02

### Added
- **Clean keyboard shortcuts guide:** Shows one primary shortcut per action and separates distinct actions (for example, forward/backward window switching); removes redundant Opro shortcut aliases across the presets and lists Capture Studio `4`–`7` modes clearly as in-Studio keys.
- **AI Quota bar provider selection:** Choose one installed AI provider from the dropdown on the closed bar widget; its quota and logo appear on the bar, and the choice persists atomically across shell restarts and displays.
- **System health diagnostics:** `opro doctor` checks binaries, plugin manifests, PAM/greetd setup, Omarchy keybinding remnants, and all 32 installed themes.
- **Safer repair flow:** `opro repair [--greeter]` delegates greeter/PAM changes exclusively to `opro-greeter` and reports manual theme/keybinding issues safely without mutating user configs.
- **Live `shell.toml` overrides & OSD helpers:** `shell/Commons/Color.qml` now parses `mode` and `[bar]` / `[menu]` / `[popups]` / `[tooltip]` overrides live from `shell.toml`, and `opro-exec` adds native `osd-volume`, `osd-brightness`, and `osd-media` helpers.

### Changed
- **Unified responsive 54px icon-rail suite UI:** Lowered minimum window sizes across all 10 desktop apps, unified a scrollable 54px compact icon-rail sidebar with BMP glyphs and tooltips across the 7 tabbed apps (`opro-audio`, `opro-backup`, `opro-devices`, `opro-disks`, `opro-monitor`, `opro-network`, `opro-store`), added RTL mirroring to `opro-files` and `opro-installer`, clamped modal dialogs to viewport bounds, and fixed layout-positioning and clipping bugs.
- **Consolidated `PopupCard` & plugin hardening:** Consolidated duplicate `PopupCard.qml` into `shell/Ui/PopupCard.qml` with Escape handling across all bar widgets, gated background timers/IPC polling to the primary screen, switched `Util.qml` shells from `bash -lc` to `bash -c`, deferred heavy startup scans across `opro-monitor`, `opro-store`, `opro-installer`, and `opro-audio`, and restored asynchronous image decoding in `opro-files` and `opro-settings`.
- **Theme palette & gallery cleanup:** Removed 24 Omarchy/Omakub-branded wallpapers and `retro-82`'s `5-zen-boat.webp`, brought all 32 `colors.toml` palettes up to complete key parity and WCAG contrast (`muted`/`dark_foreground` `>= 3.5:1`, `red` `>= 4.5:1`), corrected light/dark surface polarity and non-red urgent colors, protected all 32 bundled slugs from deletion in `scan-themes.py`, and included all installed theme wallpapers in the Wallpapers Gallery.

### Fixed
- **Window controls on empty workspaces:** Hide macOS traffic-light controls and disable window actions unless the active window belongs to the workspace shown on that bar's monitor, restoring Wayland app-ID/title fallbacks.
- **CLI, installer, greeter & packaging hardening:** Fixed `opro-input-method` executable permissions and void D-Bus replies, `opro-exec` browser wrapper parsing / reminder subshell / window-capture rects / monitor & address validation, `opro-greeter` PAM `@include` and `/usr/lib/pam.d` lookup + temp cleanup, `install.sh` DNF5/openSUSE Leap detection / AppImage SHA-256 verification / `hypridle.conf` DPMS quoting / top-level `local` removal, `uninstall.sh` full cleanup (all 32 themes + `opro-input-method`/`opro-plymouth`/`opro-probe`), `get-opro.sh` strict checksum/semver validation, and updated packaging metadata and Qt dependencies.
- **Hyprland Lua presets & standalone parity:** Removed dead `hypr-preset.lua` files, fixed `opro-qconsole.lua` animation rule (`slide top`) and `update_state` hook, hardened `opro-monitor-workspaces.lua` atomic state writes and clamped swipe gestures, restored `SUPER + SHIFT + ,` / `XF86PowerOff`, and aligned `.conf` preset bindings.
- **Installer & Settings correctness:** Fixed `opro-installer` demo-mode probe and language write isolation, live preset retranslation on language switch, `opro-settings` stale `"Take Region Screenshot"` string, and `opro-store` `probeSourcesOnStart` constructor semantics.

## [2.3.10] - 2026-12-31

### Changed
- **Faster app startup:** All tabbed apps (`opro-settings`, `opro-store`, `opro-devices`, `opro-monitor`, `opro-network`, `opro-disks`, `opro-audio`, `opro-backup`) now lazy-load pages with per-page `Loader`s; inactive pages are created only when first opened, while keeping visited pages alive to preserve state and shortcuts.
- **Deferred backend scans:** Initial refreshes for every app (including `opro-files` and `opro-installer`) now run after the window is loaded (`QTimer::singleShot(30, ...)`) instead of blocking app construction, so the first frame appears immediately.

## [2.3.9] - 2026-12-31

### Added
- **Ported Omarchy themes:** 24 Omarchy themes (`catppuccin`, `catppuccin-latte`, `gruvbox`, `tokyo-night`, `nord`, `rose-pine`, `everforest`, `kanagawa`, `retro-82`, `matte-black`, `vantablack`, `white`, and more) with their palettes and wallpapers, alongside the 8 Opro flagship themes (32 themes / 27 families).
- **Per-monitor workspace blocks:** Each monitor owns workspaces 1–10 (`11–20`, etc. for additional monitors), persisted by monitor identity and loaded at startup; workspace pills and `Super+1…0` follow the focused monitor.
- **Scratchpad & Quake console:** `Super+S` toggles scratchpad, `Super+Alt+S` moves a window there; `Super+\`` toggles the drop-down Quake console (auto-seeds a terminal), `Super+Shift+\`` moves a window there.
- **Window toggles:** `Super+Backspace` toggles active-window transparency, `Super+Shift+Backspace` toggles gaps/borders/rounding, `Super+Ctrl+Backspace` toggles single-window square aspect.
- **Lid policy:** Hyprland lid-switch bindings lock on undocked lid close and disable the internal display in clamshell mode with external monitors, restoring monitor state on lid open.
- **Input-method switching:** `opro-input-method` cycles Fcitx5 input methods and compositor keyboard layouts via `Super+Alt+I` / `Super+Alt+Shift+I`.

## [2.3.8] - 2026-12-31

### Fixed
- **Standalone keybindings:** Workspace switching/moving now uses layout-independent physical keycodes (`code:10`–`code:19`), fixing AZERTY/QWERTZ layouts; existing generated `hyprland.lua`/`hyprland.conf` files are migrated on update.
- **Browser shortcuts:** Added `Super+Shift+Return`, `Super+Shift+B`, and `Super+Shift+Alt+B` (private window); `opro-exec browser` now resolves Settings aliases (`chrome` → `google-chrome-stable`, etc.), reads default desktop entries, and passes the correct private flag per browser family.
- **Window shortcuts:** `Super+M` now minimizes to the dock instead of exiting Hyprland; `Super+Alt+F` maximizes; the Windows preset overrides focus-up with maximize; removed `Super+Shift+5` capture because it collided with moving a window to workspace 5.
- **Hyprland 0.57 compatibility:** Replaced legacy `hyprctl keyword`/string `hyprctl dispatch` calls with Lua dispatchers (`hl.monitor`, `hl.dsp.*`, `hl.workspace_rule`, `hl.window_rule`) in monitor settings, minimize, logout, lockscreen/Hypridle DPMS, and Opro Settings.
- **Workspace layouts:** Restored the 3-mode `dwindle`/`floating`/`scrolling` layout toggle with persisted per-workspace modes loaded at startup; fixed the monitor details lookup jq filter.
- **Clipboard shortcuts:** `Super+C`/`Super+V` forward native copy/paste chords with `hl.dsp.send_shortcut`, including terminal `Ctrl+Shift+C`/`V`.
- **Updater & greeter:** `opro update` fails loudly when root-owned greeter assets/PAM are stale, refreshes the greeter PAM stack on every standalone install, warns when booted from a Snapshot overlay root, and repairs legacy nightlight Lua.

## [2.3.7] - 2026-12-31

### Fixed
- **Greeter login loop:** `opro-greeter` now ensures `pam_systemd.so` is loaded in `/etc/pam.d/opro-login` (Arch's `system-auth` omits it), sets `XDG_SESSION_CLASS=user`, and `greeter/session` falls back to `/run/user/<uid>` so `start-hyprland` no longer exits with "XDG_RUNTIME_DIR is not set" and loops back to the login screen after reboot.
- **Gesture config errors on Omarchy upgrades:** Standalone presets clear overlapping default 3/4-finger gestures before registering Opro's own when layered over an existing config that loaded Omarchy's gestures, eliminating Hyprland "Gesture will be overshadowed" errors from `~/.config/hypr/opro.lua`.
- **Isolated test installs:** Added `OPRO_NO_LIVE_SESSION=1` so fake-`HOME` installs and regression suites never launch a Quickshell or run `hyprctl reload` on the live desktop.

## [2.3.6] - 2026-12-31

### Changed
- **Fully standalone:** Removed the Omarchy mode, paths, commands, update hook, menu extension, and branding hooks. Opro now installs a unified standalone Hyprland desktop across Arch, Fedora, Debian/Ubuntu, and openSUSE, with an explicit apps-only mode and clean backup/restore of `~/.config/opro`.

### Removed
- Omarchy-specific configuration/state paths and `omarchy` CLI integrations, including legacy Omarchy-shell branding and menu extensions.

### Fixed
- Restored `hyprland.lua` and `hyprland.conf` to installer backup targets so standalone restores work reliably.

## [2.3.5] - 2026-12-31

### Fixed
- **Ubuntu installer dependencies:** apt waits for active package-manager locks, and Ubuntu PPAs with unusable package indexes are removed so optional desktop packages do not block installation.
- **Installer language picker:** Exposed `setSelectedLanguage` to QML so selecting a language no longer raises a `TypeError`.

## [2.3.4] - 2026-12-31

### Fixed
- **Popup dismissal across Omarchy and standalone:** Opro bar popup widgets now load an Opro-owned `PopupCard`; clicking another area of the bar or desktop dismisses the current popup without changing files under `/usr/share/omarchy`.
- **Notification drawer actions and badge:** Clear All routes through Opro notification IPC and clears both live and history records; the bar badge counts deduplicated live and historical notifications.
- **Ubuntu native package install:** The verified `.deb` is made accessible to apt's `_apt` sandbox, and package metadata now includes the Qt Quick Controls QML runtime modules used by Opro Setup.

## [2.3.3] - 2026-12-30

### Added
- **Live 5-Language Picker & Applied Summary (`opro-installer`):** Step 0 now includes a live language bar (`en`, `fr`, `es`, `da`, `ar` with instant retranslation and RTL mirroring), `install.sh` accepts `--language <code>`, standalone `shell/Commons/I18n.qml` watches `$OPRO_CONFIG_DIR/language` live, and Step 3 shows a verified **Applied configuration** card confirming Language, Layout, and Theme.
- **Automatic Quickshell Fallback for Ubuntu 24.04 LTS / Debian:** When native repos lack Qt 6.6+ `quickshell`, `install.sh` downloads and extracts the latest `Quickshell-AppImage` (`pkgforge-dev/Quickshell-AppImage`) into `/usr/local/lib/opro-quickshell` with symlinks at `/usr/local/bin/{quickshell,qs}` (zero FUSE required, works under `greetd`).

### Fixed
- **Spec-Compliant `greeter/greetd-login` IPC Helper:** Replaces Quickshell 0.2.1's partial-read socket framing bug in `Quickshell.Services.Greetd` with strict 4-byte length-prefixed `recv_exact` reads over `GREETD_SOCK` (password on stdin, never argv, plus a `12s` auth watchdog and fragmented-socket `--self-test`), fixing the stuck Fedora 45 login screen.
- **Greeter `PATH` & Read-Only Property Fix:** Exported `/usr/local/bin` in `greeter/launch-greeter` and removed the invalid read-only `authOut.text = ""` assignment in `greeter/greeter.qml`.

## [2.3.2] - 2026-12-30

### Added
- **`opro-probe` Fast Native Helper (`apps/opro-probe`):** Zero-dependency C++20 helper reading `/proc/stat`, `/proc/meminfo`, `statvfs("/")`, `/sys/class/backlight`, `/etc/ufw/ufw.conf`, backup manifests, store status, and serial ports via direct Linux syscalls (~4–5 ms) with parallel bounded-timeout (`1200 ms`) POSIX `fork`/`pipe`/`poll` daemon polling, packaged across `opro-bin`, `.deb`, `.rpm`, and AUR.
- **Async & Single-Batch Package Probing:** `lib/opro-platform.sh` now performs one batch query (`pacman -Qq` / `rpm -qa` / `dpkg-query -W`) instead of 35+ forks, and `opro-installer` probes packages asynchronously on a background `QProcess` for 0 ms UI blocking.
- **Reboot-to-Opro Completion Action:** Installing standalone Opro from a non-Hyprland desktop (XFCE, GNOME, KDE, X11) now shows a prominent **`Reboot to Opro`** CTA on Step 3.

### Changed
- **Parallel & Split Quickshell Polling:** `opro.control-center` now uses `opro-probe control-center` with non-scanning `nmcli connection show --active` (no active Wi-Fi scans on popup open), `opro.drawer` splits 2 s fast vitals from 10 s slow daemon checks, and `opro.desktop-widgets` uses `opro-probe desktop-vitals`.

### Fixed
- **Automatic Greeter Activation Across Existing Display Managers:** `opro-greeter enable --force` disables all competing DMs (`sddm`, `gdm`, `lightdm`, `lxdm`, `ly`), runs `systemctl enable --force greetd.service` to atomically update `display-manager.service`, and `install.sh` passes `--force` automatically in standalone installs so rebooting always lands on Opro's frosted login screen instead of a TTY.
- **Auto-Scrolling Details Log in `opro-installer`:** Replaced the reactive `TextArea.text` binding with incremental `logCleared` / `logLineAppended` signals and a `Flickable` viewer that follows new output automatically, pauses auto-scroll when scrolled up, and provides a **`Follow output`** button.

## [2.3.1] - 2026-12-30

### Added
- **Universal Full Standalone Desktop:** Auto-detects every supported non-Omarchy distribution (Arch/CachyOS/EndeavourOS/Manjaro, Fedora/Nobara/Bazzite, Ubuntu/Debian/Pop!_OS/Mint, openSUSE) and installs the complete standalone Opro desktop (Hyprland + `opro-shell`, greeter, 28 plugins, 8 themes, 10 apps) with zero mode flags, automatically enabling Fedora COPRs (`sdegler/hyprland`, `atim/starship`, `errornointernet/quickshell`), Ubuntu PPAs (`ppa:duxlabs/dux-repo`, `ppa:cppiber/hyprland`), and openSUSE OBS (`home:AvengeMedia:danklinux`).
- **Automatic Nerd Font & Papirus Icon Defaults:** `install.sh` downloads and installs `JetBrainsMono Nerd Font` (user + system-wide for `greetd`) when missing, sets `Papirus-Dark` defaults for GTK 3/4 and `gsettings`, and adds a Nerd Font check to `opro doctor`.
- **Zero-Compile Native `.rpm` / `.deb` Web Installer:** `scripts/get-opro.sh` downloads and verifies the native `opro-apps` `.rpm` / `.deb` package on Fedora, openSUSE, and Ubuntu/Debian `x86_64`, launches `/usr/bin/opro-installer` directly in GUI sessions without pre-running `install.sh`, and `install.sh` skips recompiling apps already installed in `/usr/bin/`.

### Fixed
- **Cross-Distro `opro-greeter` Login Screen:** Auto-detects the distro's greeter user (`greeter` → `greetd` → `_greetd`, falling back to `systemd-sysusers` / `useradd`), adds it to `video`/`input`/`render`, uses distro-aware PAM services (`greetd`/`login`, `system-auth`/`common-auth`, `system-local-login`/`common-account`), applies SELinux `restorecon` and `bin_t` labels on Fedora/RHEL, mirrors Nerd Fonts system-wide for `greetd`, and switches `multi-user.target` to `graphical.target` when `greetd.service` is only wired under `graphical.target`.
- **Deprecated Ubuntu Quickshell PPA:** Switched from `ppa:avengemedia/danklinux` to `ppa:duxlabs/dux-repo`.

## [2.3.0] - 2026-12-30

### Added
- **Opro Files (`opro-files`):** Native frosted-glass Qt 6 file manager with List/Grid views, image thumbnails, breadcrumbs, path edit bar (`Ctrl+L`), search (`Ctrl+F`), bookmarks, mounted drives, copy/cut/paste/rename/trash, and **Spacebar Quick Look** (images, UTF-8 text/code, directories, and metadata with Up/Down arrow stepping).
- **Desktop Widgets (`opro.desktop-widgets`, 28th plugin):** Optional frosted-glass wallpaper layer (`WlrLayer.Bottom`) showing clock & date, cached live weather, CPU/RAM vitals (click opens `opro-monitor`), and quick note preview (click opens `opro.drawer`), toggled live from `Opro Settings → Desktop & Presets` (`Top Right` / `Top Left`).
- **Fedora & openSUSE Full Desktop Mode:** Added `--full-desktop` flag and automatic detection when Hyprland/Quickshell is present, installing standalone Hyprland desktop dependencies via `dnf` (with COPR hint for `quickshell`) and `zypper`.
- **Touchpad Gestures & Custom Shortcuts Editor:** Visual customization card in `Opro Settings → Input & Shortcuts` writing `~/.config/hypr/opro-gestures.{json,lua}` with live `hyprctl reload`.
- **Live Weather Strip (`opro.clock`):** Open-Meteo + `ipwho.is` cached weather strip with `°C`/`°F` toggle and refresh button inside the calendar popup (hidden when offline).
- **Native Fingerprint UI (`opro.polkit`):** Watches `/etc/pam.d/polkit-1` and displays a pulsing `Touch fingerprint sensor` badge when `pam_fprintd.so` is enabled.
- **Plymouth Boot Splash:** Added `plymouth/opro/` theme and `bin/opro-plymouth` (`opro boot-splash status|enable|disable`).
- **Native `.deb` & `.rpm` Release Packaging:** Added `scripts/package-deb.sh`, `scripts/package-rpm.sh`, and `build-deb` / `build-rpm` CI release jobs.

### Changed
- Routed `opro-exec files`, `SUPER + E`, dock Downloads/Trash actions, launcher (`cmd:opro-files`), and default preset dock pins to prefer `opro-files`.
- Updated standalone helper parity (`opro-exec dnd`, `opro.drawer` reminders, `opro.clock` DND), `uninstall.sh`, `bin/opro`, `packaging/`, and CI to 28 plugins and 10 Qt 6 apps.

## [2.2.0] - 2026-12-30

### Added
- **Native Standalone Shell Suite (27 Plugins):**
  - Added `opro.tray` — frosted-glass system tray with HiDPI symbolic icon tinting, Nerd Font fallback, and nested submenu drill-down.
  - Added `opro.notifications` — native `org.freedesktop.Notifications` daemon with frosted toast stacks, urgency rails, hover-to-pause timers, inline actions, Clear All, fullscreen direct-scanout compliance, and atomic sync with `opro.drawer`.
  - Added `opro.polkit` — native frosted-glass PolicyKit authentication dialog (`omarchy.polkit` IPC compatible) with program badges, password toggle, shake feedback, and zero password retention.
- **Touchpad Gestures & Complete Keybinding Ownership:**
  - Replaced stock Omarchy gestures across all 3 presets (`3 up` → Overview, `3 down` → Launcher, `4 up` → Drawer) and added full standalone parity.
  - Overrode all remaining stock Omarchy system hotkeys (`SUPER + ALT + SPACE`, `XF86PowerOff`, `SUPER + CTRL + A/B/D/N/P/C/O/H/E/T/SPACE/W`, `SUPER + SHIFT + T`) and disabled `omarchy.menu`, `omarchy.notifications`, and `omarchy.polkit`.

### Changed
- Routed Control Center Bluetooth to `opro-devices --bluetooth`, Settings quick panels to `opro-monitor` / `opro.power`, Backup snapshot restore to in-GUI `pkexec` (`snapper` + `limine-snapper-sync`), and AI Quota desktop app launches (`antigravity` / `cursor`) directly without terminals.
- Removed `mako` autostart from standalone presets and updated `uninstall.sh`, `bin/opro`, `packaging/`, `README.md`, `opro-installer`, and CI to 27 plugins.

## [2.1.10] - 2026-12-30

### Added
- **Opro Updater & Opro AI Installer GUIs:**
  - Replaced terminal-based system updates with the native frosted-glass `Opro Updater` (`opro-installer --update-system`) and inline `Opro Settings` updater powered by `opro-updates --gui-stream` (PTY + live progress + password modal + reboot banner).
  - Added `opro-installer --install-ai <id>` and `opro-ai-quota --install-stream <id>` for in-GUI AI provider installation with `--cli` preserved for terminal users.
- **Unified Opro Branding:**
  - Replaced the Omarchy logo glyph (`\ue900`) on the top-left bar widget and popup hero card with the crisp vector `OproEmblem`.
  - Routed **About This Computer** (`opro.system-menu` & `opro-exec about`) to `opro-settings --about`.
  - Unified update action labels across widgets, menus, and apps to **Update System & Opro**.

### Fixed
- Atomic `bin/opro` self-overwrite via `atomic_install_bin()` and `opro_main()` wrapper, preventing bash mid-read errors during in-place self-updates.

## [2.1.9] - 2026-12-30

### Fixed
- Silently accept legacy `--mode <val>` flags in `install.sh` and `scripts/get-opro.sh` so older installs (`<= v2.1.7`) upgrade smoothly.

## [2.1.8] - 2026-12-29

### Added
- Zero-option distro auto-detection (`lib/opro-platform.sh`, `get-opro.sh`, `install.sh`, `opro-installer`).
- Context-aware `Opro Setup`: 4-step Fresh Install vs 3-step Already-Installed Update flow.
- Merged `omarchy update` post-update hook (`50-opro-update`) and polished `@@OPRO_PROGRESS` telemetry.

## [2.1.7] - 2026-12-29

### Fixed
- **Single-Line Floating Terminal Update Launcher (`bin/opro-updates`)**:
  - Replaced multiline script invocation inside `omarchy-launch-floating-terminal-with-presentation` (which expands `$*` unquoted in `bash -c` and failed silently on newlines/semicolons) with a clean single-line `--inline` command (`--print-launch <all|system|opro>`).
- **Live Shell Cache Flush on Omarchy Upgrades (`install.sh`, `bin/opro`, `bin/opro-updates`)**:
  - Automatically runs `omarchy-restart-shell` after Omarchy plugin upgrades/updates so fresh QML/JS plugin bytecode loads immediately (working around Qt 6 lacking `Qt.clearComponentCache()`).
- **Official 4-Color Antigravity Gradient Logo (`plugins/opro.ai-quota/assets/antigravity*.svg`)**:
  - Upgraded the Antigravity SVG mark from monochrome white to the official blue/green/yellow/red gradient arch (no `<mask>` or `<clipPath>`).

## [2.1.6] - 2026-12-29

### Added
- **Real AI Provider Vector Logos (`plugins/opro.ai-quota/assets/`, `AiQuotaModel.js`, `BarWidget.qml`)**:
  - Bundled 14 self-contained SVG logo assets (dark and light variants, zero dependency on `/usr/share/omarchy`) for all 8 supported AI providers: **Antigravity**, **Claude**, **OpenAI Codex**, **Gemini**, **OpenCode**, **GitHub Copilot**, **Cursor**, and **Aider**.
  - Added `ProviderLogo` component with automatic dark/light surface detection (`Util.luminance`) and glyph fallback in both the bar pill and every popup provider card.
- **Unified Cross-Distro System + Opro Updates (`bin/opro-updates`, `plugins/opro.updates/`, `bin/opro`, `apps/opro-settings`)**:
  - Added `bin/opro-updates` to detect and update system packages alongside Opro Suite releases across **Omarchy** (`omarchy-update-available` + `checkupdates`/`pacman` + `paru`/`yay` + `flatpak` + `snap`), **Arch** & derivatives, **Fedora** (`dnf` exit code `100` & `rpm-ostree`), **Debian/Ubuntu** (`apt`), **openSUSE** (`zypper dup`/`up`), plus `apk`/`xbps` fallback.
  - Added the 24th Quickshell plugin `plugins/opro.updates` (`manifest.json`, `UpdatesModel.js`, `BarWidget.qml`, `i18n/{en,fr,es,ar}.json`) with a compact bar pill, **Update All** banner, **Opro Suite** card, scrollable **System Packages** list with source badges (`repo`/`aur`/`flatpak`/`snap`), and **Open Store** shortcut.
  - Replaced `omarchy.system-update` with `opro.updates` (and added it to `disabledPlugins`) across all 3 presets (`hybrid`, `macos`, `windows`), added the standalone alias in `shell/shell.qml`, and added `opro updates`, `opro update --all`, `opro update --system`, and `opro.updates` doctor validation in `bin/opro`.
  - Merged `Run System Update` and `Opro Updates` into one unified **`System & Opro Updates`** card in **Opro Settings** (`apps/opro-settings`) across all 5 language catalogs (`en`/`da`/`fr`/`es`/`ar`).

### Fixed
- **Upgrade Layout Preservation for New Bar Widgets (`bin/opro-preset`, `scripts/test-config-preservation.sh`)**:
  - Updated `--keep-layout` so upgrades automatically restore missing `opro.ai-quota` right before `opro.control-center` and migrate `omarchy.system-update` → `opro.updates` in place (or restore it in `centerEnd`) while respecting `disabledPlugins` opt-outs.

## [2.1.5] - 2026-12-29

### Added
- **Built-In Self-Updater (`bin/opro`, `apps/opro-settings`, `apps/opro-installer`, `scripts/test-opro-update.sh`)**:
  - Upgraded `opro update` with `--check [--json]`, `--version <tag>`, `--force`, and `--from-release`, GitHub Releases semver detection, SHA-256 checksum verification, preset/theme/mode preservation, standalone `opro-shell` restart, and desktop notification.
  - Added **Opro Updates** card in Opro Settings (`System & Reset`) with auto-check, live progress log, Release Notes link, one-click upgrade, and **Restart Opro Settings** button (and hid the Omarchy-only rollback card on standalone Linux).
  - Added online release check and **Download & Update** button on Step 0 of Opro Setup (`opro-installer`).
- **Standalone Visual Clipboard, Emoji Picker & Desktop Shims (`plugins/opro.clipboard/*`, `plugins/opro.emojis/*`, `bin/opro-exec`, `bin/opro-shell-ipc`, `shell/*`)**:
  - Bundled standalone `capture.sh`/`persist.sh`/`sweep.sh`/`paste.sh` for `opro.clipboard` and a 260+ curated `emojis.json` fallback + `wl-copy`/`wtype` insert for `opro.emojis`.
  - Added `system`, `minimize`, `about`, `nightlight`, `idle`, `dnd`, `dock`, and `reminder` standalone actions to `bin/opro-exec`, plus `notifications` IPC routing in `bin/opro-shell-ipc` and complete shims in `shell/Commons/Util.qml` and `shell/shell.qml`.
  - Suppressed Hyprland's first-run update/donation popup (`ecosystem.no_update_news` / `no_donation_nag`) in standalone configs (`install.sh`).
- **First-Boot & Runtime QWERTY / AZERTY Keyboard Layout Switching (`bin/opro-greeter`, `greeter/*`, `install.sh`, `plugins/opro.lock/LockView.qml`)**:
  - Added `--layout <csv>` and automatic `resolve_kb_layouts()` detection (explicit `--layout` → `~/.config/hypr/opro-effects.json` → `/etc/vconsole.conf`) that always guarantees both **`us` (QWERTY)** and **`fr` (AZERTY)** are available on first boot (putting `us` first when a non-Latin primary layout is detected so passwords remain typeable).
  - Writes `/usr/share/opro/greeter/keyboard.env`, reports `kb-layouts:` in `opro greeter status`, and enables `grp:alt_shift_toggle` in `greeter/greeter.lua`, `greeter/greeter.conf`, and fresh standalone `hyprland.lua` / `hyprland.conf`.
  - Added a frosted-glass bottom-left segmented **`⌨ US · QWERTY | FR · AZERTY`** switcher on the `greetd` login screen (`Shift+Tab`, `Alt+Shift`, or click) synced live with `hyprctl -j devices`.
  - Added a clickable frosted-glass keyboard layout chip in the top-right corner of `opro.lock` (plus `Shift+Tab` support inside the password box).
- **Hyprland `< 0.57` Compatibility Fallback for Manjaro Stable (`greeter/greeter.conf`, `greeter/launch-greeter`, `install.sh`)**:
  - Added `greeter/greeter.conf` Hyprlang fallback and automatic `Hyprland --version` `< 0.57` detection in `greeter/launch-greeter` and `install.sh`, generating minimal `hyprland.conf` when needed while keeping `hyprland.lua` for Hyprland 0.57+.
- **Post-Install Session Tip in `opro-installer` (`apps/opro-installer`)**:
  - Added a localized (`en`, `da`, `fr`, `es`, `ar`) Step 4 notice for desktop users on KDE/GNOME/XFCE (Manjaro, CachyOS, EndeavourOS) explaining how to switch to the Hyprland session or enable `opro-greeter --force`.

### Fixed
- **Shared Human-Friendly Errors, Standalone App Paths & Version Hygiene (`apps/common/*`, all 9 Qt 6 apps)**:
  - Added shared `OproErrors::humanizeCommandError()` / `friendlyToolHint()` across all apps (replacing raw exit codes, `pkexec` dumps, and raw `org.bluez` tokens with clear plain-English guidance, synced across `en`/`da`/`fr`/`es`/`ar`).
  - Fixed standalone `OPRO_CONFIG_DIR` / `OPRO_STATE_DIR` resolution in `apps/common/translator.cpp`, `opro-backup`, `opro-audio`, `opro-store`, `opro-devices`, `opro-settings` (`Platform: Arch Linux` instead of hardcoded `Omarchy 4.6`), `opro-network` (`Unavailable / Install NetworkManager`), `opro-monitor` (past-tense service confirmations), and `apps/common/CMakeLists.txt` (`CMAKE_CONFIGURE_DEPENDS` on `VERSION`).
- **Standalone Theme & Wallpaper Picker GUIs + Opro Settings Routing (`plugins/opro.image-picker/*`, `bin/opro-theme-helper`, `shell/Commons/Util.qml`, `apps/opro-settings/src/backend.cpp`)**:
  - Updated `scan-themes.py` and `bin/opro-theme-helper` to resolve `OPRO_CONFIG_DIR` / `OPRO_STATE_DIR` and `~/.config/opro` automatically on standalone Arch (restoring all 8 flagship themes, 4 Dark/Light families, and 24 wallpapers in the frosted Theme & Wallpaper Picker GUIs), and added `opro-theme` fallback in `switch-mode`, `ImagePicker.qml`, and `shell/Commons/Util.qml` (`omarchy-theme-set`, `omarchy-theme-bg-set`).
  - Added standalone command translation in `opro-settings` (`Backend::runCommand()`) so theme/wallpaper switching, visual picker summoning, shell reload, bar/dock `shell.json` updates, brightness, nightlight, and power profile actions work natively without Omarchy binaries.
- **Arch Derivatives & GUI Installer Hardening (`apps/opro-installer`, `bin/opro-greeter`)**:
  - Synced `InstallerBackend::requiredPackagesFor("arch", "standalone")` 1-to-1 with all 32 standalone packages in `lib/opro-platform.sh` (fixing skipped dependency installs on CachyOS/EndeavourOS Hyprland systems) and added Manjaro/EndeavourOS/Garuda assertions in `opro_installer_tests`.
  - Switched `bin/opro-greeter` to single-prompt self-elevation (`pkexec` in GUI mode without TTY, `sudo` in TTY mode) while preserving `target_user`, `--layout`, and `--force`.

## [2.1.4] - 2026-12-29

### Added
- **Native Frosted-Glass GUI Login Screen (`bin/opro-greeter`, `greeter/*`, `opro greeter`)**:
  - Added a `greetd` + Hyprland + Quickshell frosted-glass login greeter (`greeter/greeter.qml`, `greeter/greeter.lua`, `greeter/launch-greeter`, `greeter/session`) matching the active wallpaper, clock/date, glowing Opro emblem, user pill, password visibility toggle, error/info display, progress bar, and Reboot/Power Off pills.
  - Exposed `opro greeter enable [user] [--force] | disable | status` (`bin/opro`) and wired into `install.sh`, `uninstall.sh`, `packaging/*`, and `scripts/package-binaries.sh`.
  - Automatically resolves target user/home via `getent passwd` (safe under `sudo`), creates the `greeter` user when absent (`systemd-sysusers`), installs `/usr/share/opro/greeter/login-session.env`, `/etc/pam.d/opro-login`, and `/etc/pam.d/opro-lock-password`, writes `[general] service = "opro-login"` + `text_mode = false` in `/etc/greetd/config.toml`, and routes logs cleanly to journald via `systemd-cat`.
  - Preserves real `greetd` auth/faillock messages on failed login (preventing Quickshell's follow-up `cancel_session` error from overwriting `"Incorrect password."`), enforces reliable keyboard focus, and exits cleanly on `onLaunched`.
- **Full Omarchy-Parity Standalone Arch Experience (`lib/opro-platform.sh`, `install.sh`, `uninstall.sh`, `bin/opro-theme`, `presets/*/hypr-standalone.lua`)**:
  - Replaces stock `AUTOGENERATED HYPRLAND CONFIG` `hyprland.lua` cleanly (backed up to `.pre-opro`), removing conflicting `kitty`/`dolphin`/`hyprlauncher` binds.
  - Adds full Omarchy-parity window/app bindings (`SUPER+W/Q`, `SUPER+F`, `SUPER+T`, `SUPER+J`, `SUPER+SHIFT+F`, `SUPER+SHIFT+B`, `SUPER+SHIFT+arrows`) plus `hypridle` and `mako` autostart across `hybrid`, `macos`, and `windows` presets.
  - Generates frosted translucent terminal themes (`ghostty.conf`, Foot 1.29 `[colors-dark]` + `blur=yes` `foot.ini`, `alacritty.toml`) with live Ghostty reload and `sync-current`, plus managed `ghostty`, `foot`, `starship`, `hypridle`, and guarded `~/.bashrc` setup.
  - Completes Arch `standalone` package set with `ghostty`, `starship`, `fastfetch`, `nautilus`, `hypridle`, `greetd`, `brightnessctl`, `wireplumber`, `pipewire`, `pipewire-pulse`, `pipewire-alsa`, `playerctl`, `upower`, `xdg-desktop-portal-gtk`, `mako`, `adwaita-icon-theme`, `papirus-icon-theme`, `noto-fonts`, and `noto-fonts-emoji`.

### Fixed
- **Standalone Overlays, Dock, Lockscreen & Bar Emblem (`shell/`, `plugins/`, `bin/opro-exec`)**:
  - Replaced non-functional `Repeater` inside `ShellRoot` with a hidden `Item` host and dynamic `Qt.createComponent(...).createObject(...)` in `shell/shell.qml`, fixing all 15 overlays/dock/lockscreen returning `not-found`.
  - Switched `shell/Commons/Translations.qml` to synchronous `FileView` reads and added `tn(key, count, fallback)` to eliminate missing-argument warnings.
  - Added `BackgroundMedia.ready` (enabling lockscreen wallpaper blur), string `I18n.formatLocale` + integer `formatNumber` + built-in `"lock.authenticationFailed"` fallback, and `/etc/pam.d/opro-lock-password` / `/etc/pam.d/login` fallback + `OPRO_CONFIG_DIR` + `dpms` guards in `opro.lock`.
  - Fixed `bin/opro-exec lock` to call `lock lock` and inspect the last output line (`tail -n1`) so Qt locale warnings don't fall through to `hyprlock`, and added `layout-current` fallback used by `opro.dock` and `opro.workspace-pills`.
  - Added crisp vector Opro ring + accent-dot emblem fallback in `plugins/opro.system-menu/BarWidget.qml` when the Omarchy icon font isn't installed.

## [2.1.3] - 2026-12-29

### Fixed
- **Hyprland 0.57+ Pure Lua Standalone Support (`presets/*/hypr-standalone.lua`, `install.sh`, `uninstall.sh`, `bin/opro-preset`, `bin/opro-theme`, `bin/opro`, `apps/opro-settings`)**:
  - Added pure `hl.*` Lua standalone presets for `hybrid`, `macos`, and `windows` (no Omarchy `o.*` helpers), prepending `~/.local/bin` to `PATH`, autostarting `opro-shell` + active wallpaper, binding all Opro shortcuts, and loading `opro-colors`, `opro-effects`, and `opro-nightlight`.
  - Updated `install.sh` to create or hook `~/.config/hypr/hyprland.lua` (removing `autogenerated = true` from stock Hyprland configs so the yellow warning and welcome screen disappear), keep legacy `hyprland.conf` support when present, and immediately reload/restart `opro-shell` + wallpaper if run inside an active Hyprland session.
  - Updated `bin/opro-theme` to generate `opro-colors.lua` alongside `opro-colors.conf`, added `apply-current`, and added `swaybg` to Arch standalone packages (`lib/opro-platform.sh`) for zero-config Wayland wallpaper restoration.
  - Updated `opro-nightlight.lua` generation in `bin/opro` and `opro-settings` to work cleanly on both Omarchy and Vanilla Hyprland.
  - Updated `scripts/test-arch-standalone.sh` to verify all 3 presets and fresh `hyprland.lua` with `Hyprland --verify-config`.
- **Standalone `opro-shell` Quickshell Host & Plugin Compatibility (`shell/`, `plugins/`)**:
  - Fixed `shell/shell.qml` to compile `barWidget` entries into `Component` objects, load `service`/`panel` entrypoints (dock, OSD, lock, desktop menu), add `shell.summon` IPC & `omarchy.*` plugin ID aliases, and avoid writing to read-only `configDir` properties.
  - Aligned `shell/Commons/Style.qml`, `shell/Commons/Util.qml` (real `execArgv` execution + standalone command translation shims), `shell/Ui/BarWidget.qml`, `shell/Ui/PopupCard.qml`, and `shell/Ui/OverlayWindow.qml` with Omarchy's plugin contract.
  - Updated 11 plugins to read `OPRO_CONFIG_DIR` / `OPRO_STATE_DIR` before falling back to `omarchy` paths, verified with a 23/23 Wayland compile probe.

## [2.1.2] - 2026-12-29

### Added & Fixed
- **Minimal TTY & Desktop Compatibility Across Arch, Debian/Ubuntu, Fedora & openSUSE (`lib/opro-platform.sh`, `install.sh`, `scripts/get-opro.sh`, `apps/opro-installer`)**:
  - Auto-selects **`standalone`** mode on Minimal TTY Vanilla Arch (no desktop session yet) while keeping **`apps-only`** as the default on Arch KDE/GNOME/XFCE without Hyprland.
  - Auto-bootstraps **`yay-bin`** from the AUR (when running as a regular user with no AUR helper yet) to install **`quickshell`** automatically on Vanilla Arch.
  - Adds missing runtime packages across all 4 distro families: `qt6-wayland`, `make`, `foot`, `xdg-desktop-portal-hyprland`, and `hyprpolkitagent` on Arch; `qt6-qtwayland` on Fedora; `qt6-wayland` and `fonts-dejavu-core` on Debian/Ubuntu; `qt6-wayland` on openSUSE.
  - Generates a complete minimal `hyprland.conf` (`monitor=,preferred,auto,1`, `$terminal = foot`, `hyprpolkitagent` autostart) and prints a clear launch hint on Minimal TTY.
  - Updates `scripts/get-opro.sh` so Fedora, Ubuntu/Debian, and openSUSE **Desktop** users also build & open the native **Opro Setup** GUI wizard directly from source, while **Minimal TTY** users get a clean headless install.
- **Full Qt 6.4 QML Compatibility Across All 8 Desktop Apps**:
  - Removed 100 redundant `Material.roundedScale: theme.radius` lines from `apps/opro-*/src/Main.qml` (Qt 6.5+ property) and added `opro-settings` QtTest verification inside the Ubuntu 24.04 (Qt 6.4.2) CI container.

## [2.1.1] - 2026-12-29

### Added
- **AI Quota Bar Widget (`plugins/opro.ai-quota`, `bin/opro-ai-quota`, 23rd plugin)**:
  - Enabled by default in `bar.layout.right` across `hybrid`, `macos`, and `windows` presets with 4-language i18n (`en`, `fr`, `es`, `ar`) and `AiQuotaModel.js` unit tests.
  - Strict real-binary detection for 8 AI CLIs (**Antigravity**, **Claude Code**, **OpenAI Codex**, **Gemini CLI**, **OpenCode**, **GitHub Copilot**, **Cursor**, **Aider**), skipping `mise` lazy shims and bare precreated config directories.
  - Live remaining quota % & reset countdown tracking (`agy usage --json`, Anthropic OAuth usage, Codex `rate_limits`, GitHub Copilot monthly allowance, and Omarchy usage collectors), with zero token/secret logging.
  - Visible-terminal 1-click installer preferring `omarchy install ai cli` on Omarchy and falling back to `npm`/`curl`/AUR elsewhere.

### Fixed
- **Multi-Distro Installer & Clean Container Compatibility (`scripts/get-opro.sh`, `install.sh`, `lib/opro-platform.sh`, `apps/*/bin/build`, `scripts/test-distros-docker.sh`)**:
  - Split official Arch repository packages from AUR packages (such as `quickshell`) so `pacman -S` no longer aborts on Vanilla Arch.
  - Replaced `swww` with `hyprpaper` (available in Arch `extra`), added `make` alongside `ninja`, and added `awww` wallpaper support in `bin/opro-theme`.
  - Auto-selected `-G Ninja` in all 9 `apps/*/bin/build` scripts when `ninja` is present.
  - Fixed non-TTY privilege escalation (`pkexec` on GUI / `sudo </dev/tty`) and added `apt-get update` + `DEBIAN_FRONTEND=noninteractive` on Debian/Ubuntu.
  - Updated `scripts/get-opro.sh` to download source tarballs on non-Arch distros, install minimal Qt 6 GUI runtime on fresh Arch when a display is present, and launch **Opro Setup** cleanly.
  - Added `scripts/test-distros-docker.sh` and real 4-distro E2E installer CI (`Vanilla Arch`, `Fedora`, `Ubuntu 24.04`, `openSUSE Tumbleweed`).

## [2.1.0] - 2026-12-28

### Added
- **Standalone Arch Linux Compatibility Layer (`lib/opro-platform.sh`, `shell/`, `bin/opro-{theme,exec,shell,shell-ipc}`, `presets/*/hypr-preset.conf`)**:
  - Full standalone mode for Vanilla Arch, CachyOS, EndeavourOS, Garuda, Manjaro, ArcoLinux, and Artix without requiring Omarchy.
  - Standalone `opro-shell` Quickshell host implementing the `qs.Commons` & `qs.Ui` plugin contract for all 22 plugins.
  - Standalone `opro-theme` engine (`colors.toml`, wallpaper application via `swww`/`hyprpaper`/`swaybg`, Hyprland accent borders), `opro-exec` Wayland/XDG helper shim, `opro-shell-ipc` dual-mode IPC dispatcher, and standard `hyprland.conf` presets.
  - Dual-mode `install.sh` / `uninstall.sh` / `opro` / `opro-preset` supporting `--mode <auto|omarchy|standalone|apps-only>` and `--install-deps`, plus `opro platform [--json]` and `opro shell [start|stop|restart|status]`.
- **Native Qt 6 GUI Installer (`apps/opro-installer`, `opro setup`)**:
  - 5-step frosted-glass setup & maintenance wizard with automatic OS/session/package detection, mode recommendation, visual preset diagrams, 8 theme swatch cards, transparent command preview, live streaming progress/logs, and one-click update/uninstall with backup restore.
  - Full 5-language i18n (`en`, `da`, `fr`, `es`, `ar`) and QtTest suite.
- **Zero-Compile Distribution (`scripts/package-binaries.sh`, `scripts/get-opro.sh`, `install.sh --prebuilt`, `packaging/opro-{bin,git}/PKGBUILD`)**:
  - Prebuilt `opro-bin-<ver>-x86_64.tar.gz` bundling all 9 Qt 6 apps + shell/presets/themes/plugins/scripts for zero-compile installation.
  - SHA-256 verified web launcher (`scripts/get-opro.sh`) supporting GUI launch or headless `--cli` mode, plus upgraded `release.yml` workflow and AUR `opro-bin` / `opro-git` PKGBUILDs.
- **Multi-Distro Apps-Only Support (`lib/opro-platform.sh`, `apps/opro-installer`, `.github/workflows/ci.yml`)**:
  - Native package maps & installed-package detection for **Fedora** (`dnf`/`rpm`), **Debian/Ubuntu** (`apt`/`dpkg`), and **openSUSE** (`zypper`/`rpm`), cleanly coercing non-Arch installs to `apps-only` mode.
  - Added multi-distro CI matrix (`fedora:latest`, `ubuntu:24.04`) and expanded `scripts/test-arch-standalone.sh` to cover all 5 scenarios (`omarchy`, `standalone`, `apps-only`, `prebuilt`, multi-distro coercion).
  - *Store note:* `opro-store` supports **Arch**, **AUR**, **Flatpak/Flathub**, **Snap**, and **Mise**; native `apt` and `dnf` store providers are planned.

## [2.0.0] - 2026-12-28

### Fixed
- **Live Shell IPC Calls (`presets/`, `opro.shortcuts`, `opro.drawer`, `opro.launcher`)**: Removed erroneous `ipc call` arguments from all 10 `omarchy-shell` invocations so `Alt + Tab` window switcher, Notification Drawer **Do Not Disturb** / **Clear All**, and Launcher calculator OSD toasts work live.
- **Control Center Night Light Schedule (`plugins/opro.control-center`)**: Added missing `import Quickshell` so `opro-nightlight.json` loads without `ReferenceError: Quickshell is not defined`.
- **Opro Settings Display Grid Canvas (`apps/opro-settings`)**: Fixed `ReferenceError: parent is not defined` inside `Connections` on theme changes using explicit `displayGridCanvas.requestPaint()`.
- **Non-Destructive Uninstaller Rollback (`uninstall.sh`)**: Preserved restored `shell.json` on `--restore-backup` instead of running `omarchy bar reset` / `omarchy refresh shell`, updated confirmation prompt to list all 8 apps, and removed orphaned license directories on uninstall.
- **XDG & System Package Compatibility (`apps/common/theme.cpp`, `bin/opro`, `bin/opro-preset`, `packaging/PKGBUILD`)**: Honored `XDG_STATE_HOME` across all 8 Qt apps, resolved `/usr/bin` and `/usr/share/opro` paths cleanly for system packages, added missing `python` dependency and updated `22 Quickshell plugins` description in `PKGBUILD`, and eliminated double theme switches in `opro update`.

### Added & Improved
- **Single `VERSION` Source of Truth (`2.0.0`)**: Added root `VERSION` read dynamically by `CMakeLists.txt`, `bin/opro`, `scripts/package-release.sh` (also excluding `__pycache__`/`*.pyc`), and CI.
- **Disk-Cached Thumbnails & Single-Decode Galleries (`plugins/opro.image-picker`)**: Added best-effort atomic `vipsthumbnail` caching under `~/.cache/opro/thumbs/` and avoided duplicate 5K decoding on single-variant split cards.
- **Unified Branding & Completeness**: Renamed all 6 `"Pro ..."` manifests and 5 unprefixed bar widget manifests to `"Opro ..."`, added **Mise** to `opro-store.desktop` and menu metadata, added **Opro Network**, **Opro Disks**, and **Opro Audio** to `opro.shortcuts` (`en/fr/es/ar`), and added `omarchy.system-update` to `macos` and `windows` presets.
- **UI Polish**: Fixed `opro-settings` Welcome modal dark scrim, per-step height, and hex accent field alignment; added offline `PipeWire unavailable` / muted state in `opro-audio`; aligned `Audio & Input` counts in `opro-devices`; labeled `0 B` removable readers as `Empty Slot` in `opro-disks`; added mode-aware option dimming and divider clarity in `opro.capture`.
- **Deep Live-Data App Audit Fixes (`opro-devices`, `opro-network`, `opro-store`, `opro-monitor`, `opro-disks`, `opro-audio`, `opro-settings`)**:
  - `opro-devices`: Fixed compact `lspci -nnk` parsing (all 26 real PCI devices & drivers now appear), replaced broken LUKS `Mount` actions with `Manage in Opro Disks`, added `Open Opro Disks` / `Open Opro Audio` / `Open Opro Network` handoffs, removed duplicate COM `Refresh`, and disabled/muted Bluetooth `Scan` while off.
  - `opro-network`: Fixed `Connectivity: Online` (`nmcli -t -f CONNECTIVITY g` + `connected` fallback) and `Primary IP` (`ip -j addr` + family inference), filtered virtual `wifi-p2p` interfaces, added non-privileged `/etc/ufw/ufw.conf` status detection (`Active (Locked)`), and made `Disable Wi-Fi` a neutral `OutlineButton`.
  - `opro-store`: Enabled progressive search result streaming with an `8s` timeout for quick searches so fast Arch/Snap/AUR/Mise results never block behind stalled providers; removed duplicate search bars on `Installed` and hid search/provider bars on `Sources`.
  - `opro-monitor`: Fixed headless `--help` crash (`SIGABRT`) by handling `-h/--help` before `QGuiApplication`, widened `All Protocols` dropdown, balanced CPU cores into a 4+4 grid, hid unloaded `0` sidebar badges, removed duplicate per-tab `Refresh` buttons, renamed `Startup` to `Boot Units` with a `Login Apps` handoff, and labeled `@.service` template units as `Template`.
  - `opro-disks`: Auto-selected the system/non-empty NVMe drive instead of `0 B` `/dev/sda`, protected top-level `$HOME` dotdirs from one-click `Trash`, disabled `Inspect SMART` when `smartctl` is unavailable or drive is `0 B`, and unwrapped the Drives subtitle.
  - `opro-audio`: Hid unavailable HDMI profiles behind a `Show unavailable (N)` toggle so Latency Offsets fit above the fold, and switched `stopLiveProcesses()` to synchronous kill/reap/delete.
  - `opro-settings`: Fixed `Power HUD Confirmation` overlap (`192px`), moved `Opro Audio` onto the Volume row, compacted the Language `ComboBox` (`280×36`), wired `Wi-Fi & Network` / `Bluetooth` / `Opro Audio` directly to Opro Suite apps, and added `Open Opro Backup` in System & Reset.
- **CI Hardening (`.github/workflows/ci.yml`)**: Added `VERSION` parity, `omarchy-shell` IPC syntax, `Quickshell` import, and fake-`$HOME` install → uninstall round-trip checks.

## [1.23.0] - 2026-12-28

### Added
- Unified Opro About/Screensaver branding (`branding/about.txt`, `screensaver.txt`, `fastfetch.jsonc`), 4 paired Dark/Light flagship theme families (`opro-aurora-light`, `opro-sunset-light`), split theme family cards, follow-current Auto Day/Night switching (`bin/opro-theme-helper`), scheduled Night Light, and end-to-end config preservation (`scripts/test-config-preservation.sh`).

## [1.22.0] - 2026-12-28

### Added
- **Mise Provider in `opro-store` (`apps/opro-store`)**:
  - Added full `mise` backend support (`search`, `ls --installed --json`, `outdated --json`, `tool --json`, global `use`, `unuse`/`uninstall`, `upgrade`, `updateAll`, and 1-click `Install Mise` bootstrap), sidebar status dot, `Mise` source filter, **Runtimes (mise)** Discover category with curated tools (`Node.js`, `Python`, `Go`, `Rust`, `Bun`, `Deno`, `Java`, `Flutter`, `Ruby`, `Zig`, `uv`, `kubectl`, `terraform`, `ripgrep`), and `mise` source alternatives on developer tools.
- **One-Click Flatpak, Flathub & Snap Bootstrap Everywhere in `opro-store`**:
  - Added prominent 1-click **Install Flatpak & Flathub** / **Add Flathub Repo**, **Install Snap (`snapd`)** / **Start snapd Service**, and **Install Mise** controls directly in the Discover hero card, Search filter callout, Package Details dialog footer, and Sources tab.
- **Real Desktop, Theme & Cached Brand App Icons (`AppIconResolver`, `AppIconProvider`)**:
  - Added thread-safe local `.desktop` / `hicolor` / theme / Flatpak / Snap / cached SVG+PNG icon resolver with bounded async CDN fetching (`dashboard-icons`, `devicon`, Flathub AppStream) and source-tinted monogram fallback badges across Discover, Search, Installed, Updates, and Details (`en/da/fr/es/ar`).

## [1.21.0] - 2026-12-28

### Added
- **Login Startup Apps & Default File Associations (`apps/opro-settings`)**:
  - Added **Default File Associations** (`files`, `images`, `video`, `audio`, `pdf`, `markdown`, `text`, `email`) in **Input & Shortcuts** (`--defaults` / `--startup`), reading system & user `mimeapps.list`, discovering installed `.desktop` handlers by `MimeType`, and atomically updating `~/.config/mimeapps.list` plus `xdg-mime default` without touching `hyprland-mimeapps.list`.
  - Added **Login Startup Apps** scanning `/etc/xdg/autostart` and `~/.config/autostart`, supporting non-destructive system overrides (`Hidden`/`X-GNOME-Autostart-enabled`), quick-adding installed apps, creating custom startup commands, and deleting user entries cleanly with full `en/da/fr/es/ar` localization.
- **Interactive Bluetooth Scan, Pair, Trust & Forget (`apps/opro-devices`)**:
  - Upgraded **Network & BT** (`--bluetooth`) with controller detection (`bluetoothctl show`), adapter power switch, timed **Scan for Devices** / **Stop Scan** live countdown & discovery polling, one-click **Pair & Connect** (`pair` -> `trust` -> `connect`), **Trust / Untrust**, and **Forget** (`remove`) actions with clean ANSI stripping and stdout/stderr error surfacing (`en/da/fr/es/ar`).

## [1.20.0] - 2026-12-28

### Added
- **Frosted Capture & Screen-Recording Studio (`plugins/opro.capture` `1.0.0`)**:
  - Added a centered frosted-glass Capture Studio HUD (`Super + Shift + S` / `Super + Shift + 5` / `opro capture`) with 7 keyboard-driven modes (`1`–`7` / `R`/`W`/`F`/`V`/`T`/`Q`/`C`), quick screenshot output target toggles (`Default` / `Clipboard` / `Save`), recording options (`Fullscreen`, `Desktop Audio`, `Mic`, `Webcam`), live `omarchy-capture-screenrecording --stop-recording` detection, OCR text capture, QR scan, and `hyprpicker` color sampling.
- **Frosted Desktop Context Menu (`plugins/opro.desktop-menu` `1.0.0`)**:
  - Added a compositor-aware `WlrLayer.Bottom` right-click desktop catcher paired with a clamped frosted-glass context menu (`Wallpapers`, `Next Wallpaper`, `Themes`, `Capture Studio`, `Terminal`, `Files`, `Display Settings`, `Opro Settings`, `Keyboard Shortcuts`, `Lock Screen`), keyboard navigation, and IPC control (`desktop-menu open|close|toggle`) while preserving left double-click wallpaper gallery switching.
- **Interactive Keyboard Shortcuts Cheatsheet (`plugins/opro.shortcuts` `1.0.0`)**:
  - Added a searchable, preset-aware (`hybrid` / `macos` / `windows`) frosted-glass cheatsheet (`Super + K` / `opro shortcuts`) with category filter pills (`All`, `Essentials`, `Windows & Snap`, `Workspaces`, `Capture & Appearance`, `Opro Suite`), keycap badges, and direct `Enter`/click launch for runnable bindings.
- **Frosted Emoji & Symbol Studio (`plugins/opro.emojis` `1.0.0`)**:
  - Replaced stock `omarchy.emojis` cleanly via `"clonedFrom": "omarchy.emojis"` (`Super + .`, `Super + Ctrl + E`, `opro emojis`) with Unicode category tabs (`Recent`, `All`, `Smileys`, `People`, `Nature`, `Objects`, `Symbols & Math`), curated technical/arrow/macOS/math/currency glyphs, persistent recents (`~/.local/state/omarchy/opro-emoji-recents.json`), `Enter` insert via `omarchy-menu-emoji-insert`, and `Ctrl+C` copy.
- **Presets, Launcher, System Menu, CLI & CI Integration**:
  - Wired all 4 Phase 1 plugins into `presets/{hybrid,macos,windows}/shell.json` & `hypr-preset.lua`, bumped `opro.launcher` (`1.6.0`) and `opro.system-menu` (`1.5.0`) with localized `en/fr/es/ar` entries, added `opro capture|shortcuts|emojis` + 22-plugin `opro doctor` validation, updated `uninstall.sh` & `README.md`, and added JS model tests to `.github/workflows/ci.yml`.

## [1.19.0] - 2026-12-28

### Added
- **Frosted-Glass Theme & Wallpaper Studio (`plugins/opro.image-picker` `1.0.0`)**:
  - Replaced Omarchy's slanted stock `omarchy.image-picker` cleanly via `"clonedFrom": "omarchy.image-picker"` (covering `Super + Ctrl + T`, `Super + Ctrl + Space`, `Super + Ctrl + W`, desktop left/right double-click, Omarchy Menu, and `omarchy-menu-images` without modifying `/usr/share/omarchy/`).
  - Designed a responsive frosted-glass gallery with a segmented **Themes | Wallpapers** switcher (`Tab`), search input, category filters (`All` / `Opro` / `Omarchy` / `Dark` / `Light`, `Current Theme` / `All Opro Wallpapers`), resolution tier pills (`5K` / `4K` / `QHD`), live miniature Opro desktop mockup previewing each theme's real palette, 5-swatch color strip, shortcut tooltips, custom-theme deletion modal, and full `en/fr/es/ar` RTL localization.
- **Upgraded `Opro Settings -> Appearance & Themes`**:
  - Transformed theme cards into visual preview cards with live wallpaper banners, mini top-bar strips, active badges, 4-dot palette swatches, and wallpaper counts.
  - Upgraded the Wallpapers section to a full multi-row gallery (removing the 4-item limit) with active badges, pixel resolution pills, **Fullscreen Gallery** triggers, and native **Add Wallpaper…** file-picker import (`en/da/fr/es/ar`).
- **System Menu, Launcher, Presets & CLI Shortcuts**:
  - Added shortcut-badged **All Themes (`Super + Ctrl + T`)** and **Wallpapers (`Super + Ctrl + Space`)** gallery pills to `opro.system-menu` (`1.4.0`), added `Browse Themes Gallery` / `Browse Wallpapers Gallery` / `Next Wallpaper` commands to `opro.launcher` (`1.5.0`), wired `opro.image-picker` into all 3 presets (`hybrid`, `macos`, `windows`), added `opro themes` / `opro wallpapers` CLI commands + 18-plugin `opro doctor` check, and added CI tests (`scan-themes.py`, `PickerModel.js`).

## [1.18.0] - 2026-12-27

### Added
- **Universal Opro Glass Harmony Across All 29 Themes (`themed/shell.toml.tpl`)**:
  - Upgraded `themed/shell.toml.tpl` to Opro's frosted glass translucency (`0.74` bar / `0.86` popups / `0.96` tooltips), crisp hairline borders (`0.22` popups / `0.24` tooltips), and airy spacing (`1.08`), automatically styling all **23 stock Omarchy themes** identically to Opro while keeping `/usr/share/omarchy/themes/` completely untouched.
- **6 Flagship Opro Themes + Paired & Curated 2.5K/4K Wallpapers**:
  - **Added `Opro Aurora` (`themes/opro-aurora`)**: Nordic obsidian glass palette (`#2ee6a6` emerald + `#38d9f0` cyan) with 3 crisp 2560×1440 wallpapers (`1-opro-aurora-glass.jpg`, `2-nordic-fjord.jpg`, `3-emerald-prism.jpg`).
  - **Added `Opro Sunset` (`themes/opro-sunset`)**: Warm obsidian glass palette (`#ff8c61` coral-amber + `#e388d9` plum-rose) with 3 crisp 2560×1440 wallpapers (`1-opro-sunset-glass.jpg`, `2-alpine-dusk.jpg`, `3-amber-horizon.jpg`).
  - **Refreshed `Opro Glass Dark`, `Opro Glass Light`, `Opro Minimal Dark`, and `Opro Minimal Light`**: Paired Day/Night crystal glass-wave hero wallpapers (`1-opro-glass-night.jpg` & `1-opro-glass-day.jpg`), refined surface/accent contrast, and replaced all weak/off-brand stock images (`3-city-view.webp`, `3-mojave.jpg`, `2-orb.webp`, `2-sea.jpg`, `3-moon.jpg`, `1-porcelain.webp`, `2-studio.webp`) with curated clean 2560×1440 / 4K wallpapers (`3` per theme).
- **UI, Launcher & Tooling Integration**:
  - Organized **Opro Settings** (`apps/opro-settings`) Themes view into **Opro Flagship Themes** (6 themes, hero-sorted with `Opro` badges) and **Omarchy Themes** (all 23 stock themes styled with Opro Glass), expanded **Auto Day / Night Theme** night picks with `Opro Aurora` and `Opro Sunset`, and expanded Welcome Wizard Step 2 to a 3×2 grid covering all 6 Opro themes (`en/da/fr/es/ar`).
  - Upgraded `opro.system-menu` (`1.3.0`) Appearance card to a 2×2 Flagship Mood Grid (`Glass Dark`, `Glass Light`, `Aurora`, `Sunset`) with live theme highlight and updated `opro.launcher` (`1.4.0`), `install.sh`, `uninstall.sh`, `bin/opro`, `README.md`, and CI validation.

## [1.17.0] - 2026-12-27

### Added
- **Universal Shortcut-Aware Frosted Tooltip Engine (`opro.bar` `1.1.0`, `opro.dock` `1.5.0`)**:
  - Added `splitShortcutKeys` & `parseTooltipSpec` helpers in `plugins/opro.bar/BarModel.js` and `shortcutForApp` & `splitShortcutKeys` in `plugins/opro.dock/DockModel.js` with full CI regression coverage.
  - Upgraded `Bar.qml` `showTooltip(target, text, shortcut)` with frosted `1px` top specular sheen, smooth micro-scale/opacity motion (`Style.duration(130)`), all-4-edge (`top`/`bottom`/`left`/`right`) positioning, and tactile `<kbd>` keycap chips inside the tooltip pill.
  - Upgraded `DockShelf.qml` `hoverTip` and added local `popoverTip` inside Dock popovers (`+ New Window`, `Refresh`, `Open Folder`, close buttons), wiring exact verified Hyprland keybindings (`Super + Space`, `Super + E`, `Super + Shift + B`, `Super + Return`, `Super + I`, `Ctrl + Shift + Esc`).
- **Redesigned System Menu & First-Use Hero Experience (`opro.system-menu` `1.2.0`)**:
  - Reorganized Hybrid & macOS System Menu with a frosted **Opro Hero Header** (live active preset badge + **Welcome Tour** and **About** icon buttons), keycap-badged core rows (**All Applications**, **Opro Settings**, **Opro Monitor**), a clean **3×2 Opro Suite Grid** (**Store**, **Devices**, **Backup**, **Network**, **Disks**, **Audio**), a **Quick Overlays Strip** (**Overview** `Super + Tab`, **Snap** `Super + Z`, **Clipboard** `Super + Shift + V`), a unified **Layout & Appearance** card with active theme detection, and a compact **4-button Session Footer** (`Lock` `Super + L`, `Sleep`, `Restart`, `Power` `Super + Esc`).
  - Upgraded the Windows 11 Start Menu with a `Super + Space` search pill badge, fixed dead `omacalc` slot (`Opro Backup` + `omarchy-launch-terminal`), added Welcome Tour trigger, and added inline hover tooltips with keycaps on every interactive control (`en/fr/es/ar`).
- **100% Interactive Bar & Drawer Tooltip Coverage**:
  - Upgraded `opro.workspace-pills` (`1.2.0`, including vertical-bar tooltips), `opro.window-controls` (`1.2.0`, keycap-badged close/min/max/float + empty-desktop & double-click hints), `opro.clock` (`1.2.0`, Dynamic Island recording `Alt + Print`/reminder/media + Calendar popup tooltips), `opro.taskbar-apps` (`1.2.0`, pinned shortcuts + keycap-badged context menu), `opro.control-center` (`1.2.0`, `26px` Hybrid capsule height parity + live status summary + inline tooltips/keycaps across all tiles, media, sliders, power profiles & footer actions), and `opro.drawer` (`1.4.0`, `Super + N` header badge + inline tooltips on DND, Focus 25m, all 6 Suite pills, Scratchpad, Reminders, Notifications, and close `Esc`).
- **Theme Tooltip Contrast & First-Run Guided Setup**:
  - Refined `[tooltip]` contrast/border opacity in `opro-glass-dark`, `opro-glass-light`, and `themed/shell.toml.tpl`, and offered launching the 4-step Opro Welcome Tour at the end of interactive `install.sh` setup.

## [1.16.0] - 2026-12-27

### Added
- **Shared `OproUi 1.0` Primitives & Unified Suite Version (`apps/common/`)**: Added `OproSectionHeader`, `OproStatusBanner`, and `OproEmptyState` QML components (zero `qsTr()` coupling inside shared kit, `Text.PlainText` default, full RTL mirroring support) plus `OPRO_SUITE_VERSION` (`1.16.0`) adopted uniformly across all 8 standalone Opro applications (`opro-settings`, `opro-store`, `opro-devices`, `opro-monitor`, `opro-backup`, `opro-network`, `opro-disks`, `opro-audio`) and `opro-store` / `opro-devices` `--version` / `--help` CLI handlers.
- **`opro.control-center` Quick VPN & UFW Firewall Controls (`1.1.0`)**: Added `ControlCenterModel.js`, top-bar active VPN indicator, expandable **VPN** quick toggle tile & drawer (NetworkManager WireGuard/OpenVPN or Tailscale), and live **Firewall (UFW)** tile reading `/etc/ufw/ufw.conf` without root prompts across `en/fr/es/ar`.
- **`opro.drawer` Suite Status Strip 2.0 (`1.3.0`)**: Expanded the live Opro Suite Status strip from 3 pills to a 3×2 grid covering **Store updates**, **Backup age**, **Serial/Devices**, **Root Disk %**, **VPN / UFW state**, and **Live Audio volume / Muted state**, each clicking directly into the matching Opro app (`en/fr/es/ar`).
- **`opro-settings` 4-Step Welcome Wizard & Suite Hub**: Added Step 3 (**Safety & Suite**) introducing all 8 native Opro utilities with one-click launching plus quick **Automatic Desktop Backup** (`Off`/`Daily`/`Weekly`) and **UFW Firewall Safety Profile** setup (`en/da/fr/es/ar`).

### Fixed
- Fixed typo `oopro-preset` -> `opro-preset` in `opro-settings` `Backend::defaultPaths()`.

## [1.15.0] - 2026-12-27

### Added
- **Opro Audio Mixer & Studio (`apps/opro-audio`, `opro audio`)**: Native Qt Quick / C++ PipeWire mixer, per-app stream router, live microphone meter, Bluetooth codec switcher, and studio clock controller built on `OproUi 1.0`:
  - **Overview**: Default output/mic cards, active stream & PipeWire clock/latency summary, master & microphone faders with live `parec` peak meter (auto-pauses when window inactive), and quick output device switcher.
  - **App Mixer**: Search-filterable playback & capture streams (`pactl -f json`), `150%` over-amplification persisted via `QSaveFile`, and one-click `move-sink-input` / `move-source-output` device routing.
  - **Devices**: Sink & source management, physical port switching, optional `.monitor` source visibility toggle, and stereo/left/right chime test generator via `paplay`.
  - **Profiles & BT**: ALSA/HDMI hardware profile switcher, Bluetooth codec badge detection (`LDAC`, `aptX HD`, `aptX`, `AAC`, `SBC-XQ`, `HFP`/`mSBC`), and per-port A/V lip-sync latency offset steppers (`-500..+1000 ms`).
  - **Studio & Engine**: Event-driven `pactl subscribe` auto-refresh, runtime `pw-metadata` sample rate & buffer quantum controls, EasyEffects DSP launcher, and confirmation-guarded PipeWire/WirePlumber restart (`--apps`, `--devices`, `--profiles`, `--studio`, `--status`, `--demo`).
  - **Localization & Keyboard Control**: Full `en/da/fr/es/ar` catalogs (with CLDR plurals and RTL mirroring) and keyboard shortcuts (`1–5`, `/` / `Ctrl+F`, `M`, `L`, `R`, `?`, `Q` / `Ctrl+Q`, `Esc`).
- **Ecosystem Wiring**: Wired `opro audio`, `opro status` / `opro doctor` (29 checks), `opro.control-center` Sound slider `Mixer` button (`opro-audio`), `opro.system-menu`, `extensions/omarchy-menu.jsonc` (`setup.opro-audio`), `opro.launcher` (`cmd:opro-audio`, `cmd:opro-audio-mixer`, `cmd:opro-audio-profiles` across `en/fr/es/ar`, `cmdCap` raised to `24`), `opro.window-controls`, `opro.dock`, `install.sh`, `uninstall.sh`, Arch `PKGBUILD`, CI, and release scripts (`v1.15.0`).

## [1.14.0] - 2026-12-27

### Added
- **Opro Disks & Storage Analyzer (`apps/opro-disks`, `opro disks`)**: Native Qt Quick / C++ block storage, partition, LUKS, folder usage analyzer, SMART telemetry, and USB ISO flasher built on `OproUi 1.0` and `PortalFilePicker`:
  - **Overview**: Root volume capacity %, physical drive & mounted volume counters, NVMe/hwmon thermal summary, removable USB readiness, and connected drive cards.
  - **Drives & Partitions**: Proportional partition map strip, nested LUKS `crypt` hierarchy support (`lsblk -J`), unprivileged `udisksctl` mount/unmount/eject & stdin-safe LUKS unlock/lock (passphrases never in argv or logs), and typed-name-confirmed formatting (`ext4`/`btrfs`/`exfat`/`vfat`) blocking mounted/system partitions.
  - **Storage Analyzer**: Async cancellable `du -x -B1 -d 1` folder usage explorer with breadcrumb bar, filter, user/package cache insight strip, and protected move-to-Trash cleanup (`~/.config`, `~/.local`, `~/.ssh`, `~/.gnupg` blocked).
  - **Health & SMART**: Sysfs NVMe firmware/scheduler/TRIM/temperature telemetry (`hwmon`), on-demand `pkexec smartctl -j -a` inspection (never auto-elevates on launch), SSD TRIM (`fstrim -av`), and Btrfs filesystem usage inspector.
  - **USB Flasher**: Strict removable USB target guard filtering out NVMe/system disks and zero-media card readers, async `QThread` SHA-256 verification, and typed-name-confirmed `dd` ISO/IMG writing with live progress/speed tracking (`--drives`, `--analyzer`, `--health`, `--flasher`, `--path <dir>`, `--status`, `--demo`).
  - **Localization & Keyboard Control**: Full `en/da/fr/es/ar` catalogs (including CLDR plurals and RTL mirroring) and keyboard shortcuts (`1–5`, `/` / `Ctrl+F`, `L`, `R`, `?`, `Q` / `Ctrl+Q`, `Esc`).
- **Ecosystem Wiring**: Wired `opro disks`, `opro status` / `opro doctor` (28 checks), `opro.system-menu`, `extensions/omarchy-menu.jsonc` (`setup.opro-disks`), `opro.launcher` (`cmd:opro-disks`, `cmd:opro-disks-analyzer`, `cmd:opro-disks-flasher` across `en/fr/es/ar`, `cmdCap` raised to `20`), `opro.window-controls`, `opro.dock`, `install.sh`, `uninstall.sh`, Arch `PKGBUILD`, CI, and release scripts (`v1.14.0`).

## [1.13.0] - 2026-12-27

### Added
- **Opro Network, VPN & Firewall Manager (`apps/opro-network`, `opro network`)**: Native Qt Quick / C++ connectivity, VPN tunnel, Tailscale, DNS, IPv4, & UFW firewall manager built on `OproUi 1.0` and `PortalFilePicker`:
  - **Overview & Quick Controls**: Live connectivity badge, primary interface/IPv4/Wi-Fi signal card, active VPN and firewall status summaries, quick jump actions, and collapsible live command output drawer (`--wifi`, `--ethernet`, `--vpn`, `--firewall`, `--status`, `--demo`).
  - **Wi-Fi & Hotspot**: Async NetworkManager Wi-Fi scanner with signal/security indicators, saved profile switching/removal, hidden network connection, WPA2 Wi-Fi hotspot creation, and automatic secret redaction in live logs.
  - **Interfaces & DNS**: Device & IPv4 inspector paired with one-click DNS presets (Auto DHCP, Cloudflare, Quad9, Google, or validated custom list) and Static CIDR IPv4 configuration.
  - **VPN & Tailscale**: Native desktop portal chooser for WireGuard (`.conf`) and OpenVPN (`.ovpn`/`.conf`) profile import via `nmcli`, tunnel connect/disconnect/delete controls, and optional Tailscale tailnet status, exit-node awareness, and peer table.
  - **Firewall (UFW)**: Polkit unlock guard that never auto-elevates on startup, confirmed Home/Office/Strict security profiles, live rule filter & deletion, and validated port/protocol/CIDR rule builder.
  - **Localization & Keyboard Control**: Full `en/da/fr/es/ar` catalogs (including CLDR plurals and RTL mirroring) and keyboard shortcuts (`1–5`, `/` / `Ctrl+F`, `L`, `R`, `?`, `Q` / `Ctrl+Q`, `Esc`).
- **Ecosystem Wiring**: Wired `opro network`, `opro status` / `opro doctor` (27 checks), `opro.control-center` Wi-Fi drawer action (`opro-network --wifi`), `opro.system-menu`, `extensions/omarchy-menu.jsonc` (`setup.opro-network`), `opro.launcher` (`cmd:opro-network`, `cmd:opro-network-vpn`, `cmd:opro-network-firewall` across `en/fr/es/ar`), `opro.window-controls`, `opro.dock`, `install.sh`, `uninstall.sh`, Arch `PKGBUILD`, CI, and release scripts (`v1.13.0`).

## [1.12.0] - 2026-12-27

### Added
- **Unified `OproUi` Design System (`apps/common/qml/OproUi`)**: Shared QML control kit (`OproOutlineButton`, `OproAccentButton`, `OproPillBadge`, `OproCard`, `OproDialogHeader`) compiled into `opro_common` via `opro_common.qrc` and adopted across all 5 native apps (`opro-settings`, `opro-store`, `opro-devices`, `opro-monitor`, `opro-backup`) for consistent dark/light contrast, focus rings, and Hyprland corner rounding.
- **Native Portal File & Folder Pickers (`PortalFilePicker`)**: Async `org.freedesktop.portal.FileChooser` (`OpenFile`, `SaveFile`) D-Bus integration wired into:
  - `opro-backup` Folder Sync (`Browse` source & destination folder buttons)
  - `opro-settings` Profile Portability (`Export To…` destination picker & `Browse…` `.tar.gz` importer)
  - `opro-devices` (`Save Hardware Report` path chooser)
  - `opro-monitor` (`Save Monitor Snapshot` path chooser from both button and `Ctrl+E`)
- **Automated Backup Notifications (`--notify`)**: `opro-backup --create-config-backup --notify` dispatches `notify-send` alerts on scheduled completion or failure (`opro-backup-auto.service`).
- **Smarter `opro.launcher`**:
  - Instant unit conversions (`km/mi`, `MiB/MB`, `°C/°F/K`, `km/h/mph`, mass, time, volume) rendered cleanly in the inline result banner.
  - Debounced local file search tab (`Files` / `f <query>`, powered by `fd` with safe `find` fallback) opening results with `xdg-open`.
- **Live Suite Status Strip (`opro.drawer`)**: Compact 3-pill strip showing cached `opro-store` pending updates (`opro-store-status.json`), latest `opro-backup` archive age, and active COM/serial port count with one-click deep links into each app.

## [1.11.0] - 2026-12-27

### Added
- **Opro Backup & Snapshot Manager (`apps/opro-backup`, `opro backup`)**: Native Qt Quick / C++ Btrfs Snapshot, Desktop Config Backup, & Folder Sync suite linked against `apps/common/` (`opro_common`):
  - **Overview & Quick Protection**: Unified health summary showing root Btrfs/Snapper readiness, latest system snapshot age, latest config archive, automated schedule status, and saved `rsync` job count.
  - **Btrfs System Snapshots (`snapper`)**: Lists `root` (and configured subvolumes) snapshots via unprivileged query or Polkit unlock (`pkexec`), creates numbered checkpoints, previews `snapper status` diffs, deletes user-created snapshots, and restores via `limine-snapper-restore` or `snapper undochange` + `omarchy-boot-sync` (and automatically invokes `omarchy-boot-sync` for `systemd-boot` or `limine` boot configurations when needed).
  - **Desktop & Config Backups (`.tar.zst` / `.tar.gz`)**: Atomic archives under `~/.local/share/opro/backups/` with `.manifest.json` metadata, SHA-256 verification, pre-restore safety snapshot before overwriting `~/.config/{omarchy,hypr}`, terminal configs (`foot`/`alacritty`/`kitty`/`ghostty`), and shell rc files (`~/.bashrc`/`~/.zshrc`), retention pruning (`keep`), headless CLI (`opro backup --create-config-backup [--label X] [--keep N]`, `--list-config-backups`), and `systemd --user` `opro-backup-auto.{service,timer}` scheduling.
  - **Folder Sync (`rsync`)**: Saved mirror/archive jobs with exclusion patterns, optional `--delete` confirmation guard, `--dry-run` simulation, and collapsible live streaming command log drawer.
  - **Localization & Keyboard Control**: Full `en/da/fr/es/ar` catalogs (with CLDR plurals and RTL mirroring) and keyboard shortcuts (`1–4`, `/` / `Ctrl+F`, `N`, `S`, `R`, `L`, `?`, `Q`).
- **Ecosystem Wiring**: Wired `opro backup`, `opro status` / `opro doctor` (26 checks), `opro.system-menu`, `extensions/omarchy-menu.jsonc` (`setup.opro-backup`), `opro.launcher` (`cmd:opro-backup` & `cmd:opro-backup-desktop` across `en/fr/es/ar`), `opro.window-controls`, `opro.dock`, `install.sh`, `uninstall.sh`, Arch `PKGBUILD`, CI, and release scripts (`v1.11.0`).

## [1.10.0] - 2026-12-27

### Added
- **Interactive Visual Multi-Monitor & Display Arrangement Studio** in **Opro Settings (`apps/opro-settings`, `opro displays`, `--displays`)**:
  - **Drag-to-Arrange Display Canvas**: Visual coordinate-proportional canvas (`LayoutMirroring.enabled: false` to preserve physical Left/Right geometry under RTL) with magnetic edge snapping (`40px`), automatic overlap de-piling, `Side-by-Side`, `Stack`, and `Identify` actions.
  - **Per-Display Resolution, Refresh Rate, Scale & Orientation**: Live selector across all connected outputs (including disabled outputs), deduplicated high-refresh mode selector (`omarchy hyprland monitor resolution`), crisp `1×`–`2×` scaling buttons, `0°`/`90°`/`180°`/`270°` orientation toggles, laptop panel enable/disable guard, and internal-to-external mirror mode toggle.
  - **15-Second Safe Auto-Revert Countdown**: Every mode, scale, rotation, layout, or profile change snapshots previous display state and opens a modal confirmation dialog with Escape/countdown automatic rollback so misconfigured outputs recover safely.
  - **Named Display Profiles**: Save, apply, and delete multi-monitor configurations atomically via `QSaveFile` (`~/.config/omarchy/opro-display-profiles.json`).
- **Ecosystem Wiring**: Added `opro displays` CLI subcommand, `omarchy-menu.jsonc` (`setup.opro-displays`), `opro.launcher` (`cmd:opro-displays` across `en/fr/es/ar`), `opro-settings --displays` / `--section <name>`, Arch `PKGBUILD`, CI/release scripts, and documentation (`v1.10.0`).

## [1.9.0] - 2026-12-27

### Added
- **Opro Monitor (`apps/opro-monitor`, `opro monitor`, `Ctrl + Shift + Esc`)**: Native Qt Quick / C++ Task Manager, Telemetry Dashboard, `systemd` Unit Manager, & Socket Inspector linked against `apps/common/` (`opro_common`):
  - **Performance Telemetry**: Live scrolling 60-sample charts (`PerfGraph`) with configurable polling (`1s` / `1.5s` / `3s`, auto-pausing cleanly when window is inactive), per-core CPU bars, Memory & Swap utilization, physical Disk R/W throughput, Network RX/TX rates, GPU sysfs clock/busy telemetry (Intel/AMD), `hwmon` thermal sensor badges, and atomic `QSaveFile` diagnostic snapshot export.
  - **Task Manager & Processes**: Full `/proc` scan handling process names with spaces and nested parentheses, filter by name/command/user/PID, `My Tasks` filter, sortable columns (`CPU %`, `Memory`, `PID`, `Name`), Process Inspector with `nice` `-20..19` reprioritization, and confirmation-guarded `SIGTERM` / `SIGKILL` (elevating via `pkexec` when needed while blocking protected PIDs `<= 1`).
  - **Systemd Services, Journal Logs, Listening Ports & Startup**: Combined user + system `systemctl` service control (`Start` / `Stop` / `Restart`), live `journalctl -u <unit>` viewer, `ss -tulnp` listening port inspector with quick jump to owning process, systemd unit-file boot auto-start toggling (`Enable` / `Disable`), full `en/da/fr/es/ar` localization + RTL support, and keyboard shortcuts (`1–5`, `/` / `Ctrl+F`, `Space`, `R`, `Ctrl+E`, `?`, `Q`).
- **Ecosystem Wiring**: Rebound `Ctrl + Shift + Esc` across `hybrid`, `macos`, and `windows` presets to launch `opro-monitor`, wired System Menu Monitor tile, `opro.launcher`, `opro.window-controls`, `opro.dock`, `omarchy-menu.jsonc`, `opro monitor`, `opro status` / `opro doctor` (25 checks), `install.sh`, `uninstall.sh`, Arch `PKGBUILD`, CI, and release scripts.

## [1.8.0] - 2026-12-27

### Added
- **Opro Devices (`apps/opro-devices`, `opro devices`)**: Native Qt Quick / C++ Hardware, Drivers, & COM/Serial Manager linked against `apps/common/` (`opro_common`):
  - **COM & Serial Ports + Built-in POSIX Serial Monitor**: Enumerates `/dev/ttyUSB*`, `/dev/ttyACM*`, `/dev/ttyS*` (filtering phantom UARTs with `type == 0`), `/dev/serial/by-id/*`, USB VID:PID chip decoders (FTDI, Silicon Labs CP210x, WCH CH340/CH9102, Prolific PL2303, Espressif ESP32, Arduino, ST-Link, Raspberry Pi Pico, Samsung CDC), Arch `uucp` permission fixer & single-port ACL unlocker, busy-PID checker (`lsof`/`fuser`), and integrated `termios` + `QSocketNotifier` Serial Console supporting `9600–921600` baud, `8N1/8E1/8O1/7E1/8N2`, LF/CRLF/CR/None, Hex View & Hex TX, timestamps, live DTR/RTS modem toggles, `Reset Pulse`, and live RX/TX byte counters.
  - **USB, Storage, PCI, Audio/Input, Network/BT, Firmware & Sensors**: Live `udevadm` hotplug stream, USB bus inspector & port re-authorization reset, `lsblk` drive & partition mounter/unmounter/eject, `lspci -nnk` driver & module filter, PipeWire Audio node default switcher + cameras + HID inputs, Network/`rfkill`/Bluetooth toggles, `hwmon` thermals/fans, `fwupd` metadata, Markdown diagnostics export (`QSaveFile`), full `en/da/fr/es/ar` RTL localization, and keyboard shortcuts (`1–8`, `M`, `/`, `R`, `?`, `Q`).
- **Ecosystem Wiring**: Added `opro devices`, `opro status` / `opro doctor` checks (24/24), `install.sh` / `uninstall.sh`, `omarchy-menu.jsonc`, `opro.launcher`, `opro.system-menu`, `opro.window-controls`, `opro.dock`, Arch `PKGBUILD`, CI, and release scripts.

## [1.7.0] - 2026-12-27

### Added
- **Shared App Core (`apps/common/`)**: Extracted shared live Omarchy `Theme` and `Translator` C++ components into reusable `opro_common` static CMake library linked by both `opro-settings` and `opro-store`.
- **Opro Store (`apps/opro-store`, `opro store`)**: Native Qt Quick / C++ multi-source Software Center supporting **Arch Repositories (`pacman`)**, **AUR (`yay`/`paru` + AUR RPC v5 + PKGBUILD Review sheet)**, **Flatpak & Flathub** (with 1-click enablement), and **Snap (`snapd`)** (with 1-click enablement), featuring Curated Discover categories, unified multi-source search & source switcher, installed packages manager, Update All + Orphan/Cache cleanup, collapsible live streaming task output drawer, full `en/da/fr/es/ar` localization + RTL support, and keyboard shortcuts (`1–5`, `/`, `Ctrl+F`, `R`, `U`, `L`, `?`, `Q`).
- **Ecosystem Wiring**: Added `opro store`, `opro status` / `opro doctor` binary checks, `install.sh` / `uninstall.sh` support, `omarchy-menu.jsonc` entry, `opro.launcher`, `opro.system-menu`, `opro.window-controls`, `opro.dock`, Arch `PKGBUILD`, and CI/release pipeline updates.

### Changed
- **Project-Wide Rename to `opro`**: Renamed repository (`~/Work/opro`), CLI tools (`opro`, `opro-preset`), settings app (`opro-settings`), all 17 plugins (`opro.*`), themes (`opro-*`), config/state paths (`opro-*`, `hypr/opro.lua`), Arch `PKGBUILD`, release archives (`opro-*.tar.gz`), and added automatic legacy `omarchy-pro` -> `opro` migration in `install.sh`.
- **Unified Bar & Center Dynamic Island**: Fixed workspace clicks/3-mode layout (`dwindle`/`floating`/`scrolling`), Lua window actions, merged active app identity badge (`WindowControlsModel.js`) with suppressed duplicate floating `hyprbars`, merged center media into `opro.clock`, and collapsed hidden slots/phantom center spacing in `opro.bar`.

## [1.6.0] - 2026-12-27

### Added
- **Deep Feature Controls (`prosettings` `1.6.0` & `~/.config/omarchy/pro-features.json`)**:
  - Live `FileView` integration across `pro.dock` (parabolic hover magnification strength `1.0×`–`1.5×`), `pro.snap` (work-area outer gap `4–36 px`), `pro.clock` (Dynamic Island toggles for Media Equalizer, Reminder Countdown, and Recording Indicator), `pro.lock` (Lock Screen Media Controls toggle), and `pro.power` (Power HUD destructive confirmation countdown `0–15 s`, including immediate execution when `0`).
  - Added GUI controls in Pro Settings (`Bar & Dock` + `Network & Power`), persistence, profile Export/Import support, `uninstall.sh` cleanup, and `backendPhaseFFeatures` CTest coverage.
- **Full Multi-Language & RTL Localization (`fr`, `es`, `ar`)**:
  - Added French (`fr`), Spanish (`es`), and Arabic RTL (`ar`) translation catalogs across **Pro Settings** (`apps/prosettings/src/i18n/`) and all **17 Quickshell plugins** (with full CLDR plural forms and RTL physical monitor zone preservation in `SnapCard.qml`).
- **Distribution & Release Packaging**:
  - Added Arch Linux [packaging/PKGBUILD](packaging/PKGBUILD), reproducible tarball + SHA-256 generator [scripts/package-release.sh](scripts/package-release.sh), GitHub tag release workflow [.github/workflows/release.yml](.github/workflows/release.yml), CI i18n parity & tarball checks, and updated docs.

## [1.5.0] - 2026-12-26

### Added
- **Visual Clipboard Manager (`pro.clipboard`, replaces `omarchy.clipboard`, `Super + Ctrl + V` / `Super + Shift + V`)**: Split master-detail frosted-glass overlay with category pills (`All`, `Pinned`, `Text`, `Images`, `Links`), persistent pinned clips, live `#RGB`/`#RRGGBB` color swatch & RGB preview cards, image previews, 1-click `Paste` / `Copy` / `Pin` / `Open` / `Delete`, inline Clear unpinned confirmation, and full preservation of Omarchy's `wl-paste` watcher, `0600` private storage, and orphan image sweep.
- **Adaptive Appearance (`prosettings` `1.5.0` & `omarchy-pro auto-theme`)**:
  - **Match Wallpaper Accent**: Extracts a contrast-calibrated dominant accent hue from the active wallpaper (`Backend::computeAccentFromImage()`) straight into Theme Studio.
  - **Auto Day / Night Theme Schedule**: Configures a persistent `$XDG_CONFIG_HOME/omarchy/pro-auto-theme.json` schedule and 15-minute `systemd --user` timer (`omarchy-pro auto-theme <enable|disable|apply|status>`) alongside full UI controls in Pro Settings.
- **Presets, Launcher, CLI & CI Wiring**: Disabled `omarchy.clipboard` and enabled `pro.clipboard` across all 3 presets, added `Visual Clipboard Manager` in `pro.launcher`, updated `omarchy-pro doctor` (21 checks), `uninstall.sh`, `README.md`, and CI unit tests (`ClipboardModel.js` + `backendPhaseEFeatures`).

## [1.4.0] - 2026-12-26

### Added
- **Frosted Glass Lock Screen (`pro.lock`, replaces `omarchy.lock`)**: Styled lock view over full stock PAM password + fingerprint `WlSessionLock` and suspend/lid recovery (`Service.qml`), adding a blurred wallpaper legibility scrim, top-right battery and user status chips, upper-center hero clock and date typography, circular user monogram card with auto-shrinking password dots, shake feedback, inline submit button, and interactive floating MPRIS Now-Playing media pill.
- **Power & Session HUD (`pro.power`, `Super + Esc`)**: Centered frosted 5-action overlay (`Lock`, `Suspend`, `Log Out`, `Restart`, `Shut Down`) with live system uptime and battery chips, single-key shortcuts (`L / S / O / R / P`), arrow navigation, and a cancelable 5-second countdown confirmation banner for destructive session actions.
- **Presets, Control Center, Launcher, CLI & Settings Wiring**: Disabled `omarchy.lock` and enabled `pro.lock` + `pro.power` across `Hybrid`, `macOS`, and `Windows 11`, routed Control Center's Power action and `Super + Esc` to `pro.power`, added `Power & Session HUD` in `pro.launcher`, bumped `prosettings` to `1.4.0`, and extended `omarchy-pro doctor` (20 checks), uninstaller, and CI.

## [1.3.0] - 2026-12-26

### Added
- **Living Glass Dock (`pro.dock`)**: Custom frosted-glass dock service replacing stock `omarchy.dock` with parabolic hover magnification (`1.0×` -> `1.36×`), live hover window thumbnail popovers (`ScreencopyView` with crisp app-icon fallback), running indicators, multi-window count badges, right-click Pin/Focus/New Window/Quit actions, and a lazy Downloads & Screenshots recent-files stack.
- **Frosted Snap Layouts HUD (`pro.snap`, `Super + Z`)**: Visual 3×2 Snap Layouts overlay (`50/50 Split`, `70/30 Focus`, `Three Columns`, `Quadrant Grid`, `Centered Stage`, `Maximize & Restore Tile`) with live work-area bar clearance calculation, one-click or keyboard (`1–6`, arrows, `Enter`) snapping via atomic Hyprland dispatch, and blur/scrim integration.
- **Preset, Launcher, CLI & Settings Wiring**: Disabled stock `omarchy.dock` and enabled `pro.dock` + `pro.snap` across `Hybrid`, `macOS`, and `Windows 11` presets, bound `Super + Z` in Hyprland, added `Snap Layouts HUD` to `pro.launcher`, bumped `prosettings` to `1.3.0`, and extended `omarchy-pro doctor` (18 checks), uninstaller, and CI.

## [1.2.0] - 2026-12-26

### Added
- **Morphing Dynamic Island (`pro.clock`)**: Upgraded Hybrid top-center pill dynamically expands for live screen recording (`REC` pulsing indicator + click-to-stop), active Omarchy reminder countdowns, and live MPRIS media playback (album art, animated equalizer bars, track title, and click play/pause) while preserving macOS and Windows 11 clock modes.
- **Slide-Out Notification & Glass Widgets Drawer (`pro.drawer`, `Super + N`)**: Right-edge frosted-glass overlay with greeting header, Do Not Disturb & Focus 25m quick mode pills, live System Vitals (CPU, Memory GB, Battery/Disk + sparkline), persistent Quick Scratchpad (`~/.local/state/omarchy/pro-drawer-notes.txt`), Active Reminders list, and live merged Notification feed (`live.json` + `history.json`).
- **Bar & Launcher Integration**: Added a Bell drawer button to `pro.control-center` across all 3 presets, added `omarchy-drawer` blur rules + `Super + N` binding, added `Notifications & Widgets Drawer` command in `pro.launcher`, updated `prosettings` (`1.2.0`) shortcuts, CLI `doctor` (16 checks), uninstaller, and CI.

## [1.1.0] - 2026-12-26

### Added
- **Live Visual `Alt+Tab` Carousel (`pro.switcher`)**: Frosted-glass window switcher overlay with real-time Wayland window thumbnails (`ScreencopyView` with crisp app-icon fallback cards), MRU focus ordering, workspace badges, hover/key `Q` close action, and hold-`Alt`-release selection.
- **Mission Control Overview (`pro.overview`, `Super + Tab`)**: Full-screen frosted workspace overview with desktop pills (`All`, `Desktop 1–N`, `+ New`), live search filter, grid navigation, move-window-between-workspaces controls (`[` / `]`), quick close, and bar Overview buttons across all 3 presets.
- **Unified Shortcut & Launcher Integration**: Rebound `Alt+Tab` / `Alt+Shift+Tab` to `pro.switcher`, `Super+Tab` to `pro.overview`, added `omarchy-switcher` / `omarchy-overview` blur rules, added `Mission Control Overview` command in `pro.launcher`, updated `prosettings` (v1.1.0), CLI `doctor` (15 checks), uninstaller, and CI.

## [1.0.0] - 2026-12-26

### Added
- **3 Distinct Switchable Desktop Presets** (`Hybrid`, `macOS`, `Windows 11`) with tuned Hyprland bezier motion curves, workspace sliding, shadows, rounding, and frosted-glass blur layer rules.
- **4 Curated Themes** (`pro-glass-dark`, `pro-glass-light`, `pro-minimal-dark`, `pro-minimal-light`) plus a global `themed/shell.toml.tpl` and real high-resolution wallpapers.
- **9 Validated Quickshell Plugins**:
  - `pro.bar` — Floating Dynamic Island bar (Hybrid), flush 30px menu bar (macOS), and centered 44px taskbar (Windows 11).
  - `pro.launcher` — Spotlight/Raycast-inspired frosted-glass overlay (`Super + Space`) with fuzzy app search, recents frecency, open-window switcher (`w `), safe recursive-descent calculator (`=`), command palette (`>`), and web fallback (`? `).
  - `pro.osd` — Frosted-glass pill overlay replacing stock `omarchy.osd` for volume, mute, brightness, mic, and media feedback (auto-positions top-center on bottom taskbar).
  - `pro.clock` — Preset-aware clock trigger with frosted-glass Calendar popup, quick reminders (`+15m`/`+30m`/`+1h`), `12h/24h` toggle, and DND pill.
  - `pro.taskbar-apps` — Windows 11 Search + pinned/live running windows with real desktop icons and right-click context menu (Focus / Minimize / Maximize / Float / Close), plus macOS Spotlight pill.
  - `pro.system-menu` — Apple/Windows Start-style menu with active preset highlight, quick Dark/Light toggle, search trigger, and power actions.
  - `pro.control-center` — Unified Control Center card with live MPRIS Now Playing media card, live UPower battery badge, expandable inline Wi-Fi & Bluetooth drawers, 2×3 quick toggles, Volume/Mute & Brightness sliders, and Power Mode selector.
  - `pro.window-controls` — macOS traffic-light dots with hover glyphs and Hybrid monochrome window controls.
  - `pro.workspace-pills` — Expanding workspace pills (Hybrid), minimalist dots (macOS), and `Desktop 1` Task View pill (Windows 11).
- **Standalone Qt Quick / C++ `prosettings` App (v1.0.0)**:
  - 8 sections covering Presets, Themes & **Custom Accent Theme Studio**, Effects & Motion, Bar & Dock + **Visual Pinned Dock App Editor**, Displays & Audio, Network & Power, **Display Language & Multi-Keyboard Layout Manager** + Touchpad/Defaults/Shortcuts, and System Health Check + **Backup / Export / Restore Profile (`.tar.gz`)**.
  - **3-step First-Run Welcome Wizard** (`prosettings --welcome` or press `W`) for Windows and macOS newcomers.
  - Full QtTest suite covering backend mutations, custom theme generation, dock pins, language/keyboard layouts, archive round-trip & path-traversal rejection, `en.json` translation completeness, and keyboard UI navigation.
- **Unified `omarchy-pro` CLI**:
  - `status`, `preset`, `theme`, `settings`, `welcome`, `update` (preserves custom effects & `pro-custom` theme), `doctor`, and `uninstall --restore-backup`.
- **Non-destructive Installer & Uninstaller**:
  - Guided interactive mode, immutable `*.pre-omarchy-pro` backups, optional `--welcome` launch flag, and clean rollback to stock Omarchy.
- **GitHub Actions CI** (`.github/workflows/ci.yml`):
  - Automated shell syntax, JSON validity, manifest integrity, `LauncherModel.js` unit tests, and full Arch Linux Qt 6 build + CTest suite.
