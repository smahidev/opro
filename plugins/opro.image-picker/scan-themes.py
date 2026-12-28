#!/usr/bin/env python3
"""Scan Opro & Omarchy themes and desktop wallpapers as compact JSON."""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import struct
import sys
import tomllib

IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".webp"}
HERO_ORDER = {
    "opro-glass-dark": 0,
    "opro-glass-light": 1,
    "opro-aurora": 2,
    "opro-sunset": 3,
    "opro-minimal-dark": 4,
    "opro-minimal-light": 5,
    "opro-custom": 6,
}


def image_dimensions(path: pathlib.Path) -> tuple[int, int]:
    """Read pixel dimensions from PNG, JPEG, or WebP headers without external tools."""
    try:
        with path.open("rb") as fh:
            head = fh.read(32)
            if head[:8] == b"\x89PNG\r\n\x1a\n" and len(head) >= 24:
                w, h = struct.unpack(">II", head[16:24])
                return int(w), int(h)
            if head[:4] == b"RIFF" and head[8:12] == b"WEBP" and len(head) >= 30:
                chunk = head[12:16]
                if chunk == b"VP8 " and head[23:26] == b"\x9d\x01\x2a":
                    w, h = struct.unpack("<HH", head[26:30])
                    return int(w & 0x3FFF), int(h & 0x3FFF)
                if chunk == b"VP8L" and head[20:21] == b"\x2f":
                    bits = struct.unpack("<I", head[21:25])[0]
                    return int((bits & 0x3FFF) + 1), int(((bits >> 14) & 0x3FFF) + 1)
                if chunk == b"VP8X":
                    w = int.from_bytes(head[24:27], "little") + 1
                    h = int.from_bytes(head[27:30], "little") + 1
                    return int(w), int(h)
            if head[:2] == b"\xff\xd8":
                fh.seek(2)
                for _ in range(128):
                    byte = fh.read(1)
                    while byte == b"\xff":
                        byte = fh.read(1)
                    if not byte:
                        break
                    marker = byte[0]
                    if marker in (0xD8, 0xD9, 0x00) or (0xD0 <= marker <= 0xD7):
                        continue
                    seg_len_bytes = fh.read(2)
                    if len(seg_len_bytes) < 2:
                        break
                    seg_len = struct.unpack(">H", seg_len_bytes)[0]
                    if seg_len < 2:
                        break
                    if 0xC0 <= marker <= 0xCF and marker not in (0xC4, 0xC8, 0xCC):
                        sof = fh.read(5)
                        if len(sof) == 5:
                            h, w = struct.unpack(">HH", sof[1:5])
                            return int(w), int(h)
                        break
                    fh.seek(seg_len - 2, os.SEEK_CUR)
    except OSError:
        return 0, 0
    return 0, 0


def format_name(slug: str) -> str:
    parts = [p for p in re.split(r"[-_]+", slug.strip()) if p]
    return " ".join(p[0].upper() + p[1:] for p in parts)


def format_wallpaper_title(filename: str) -> str:
    stem = pathlib.Path(filename).stem
    stem = re.sub(r"^\d+[-_]+", "", stem)
    title = format_name(stem)
    return title or pathlib.Path(filename).stem


def normalize_hex(value: object, fallback: str) -> str:
    s = str(value or "").strip()
    if re.fullmatch(r"#[0-9a-fA-F]{6}", s):
        return s.lower()
    if re.fullmatch(r"[0-9a-fA-F]{6}", s):
        return "#" + s.lower()
    return fallback


def is_light_hex(hex_color: str) -> bool:
    s = hex_color.lstrip("#")
    if len(s) != 6:
        return False
    r = int(s[0:2], 16) / 255.0
    g = int(s[2:4], 16) / 255.0
    b = int(s[4:6], 16) / 255.0
    luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
    return luma > 0.45


def parse_colors_toml(path: pathlib.Path) -> dict[str, str]:
    raw = path.read_text(encoding="utf-8", errors="replace")
    try:
        data = tomllib.loads(raw)
        if isinstance(data, dict):
            return {str(k): str(v) for k, v in data.items()}
    except Exception:
        pass
    parsed: dict[str, str] = {}
    for line in raw.splitlines():
        m = re.match(r"^\s*([A-Za-z0-9_-]+)\s*=\s*['\"]?([^'\"#\s]+|#[0-9a-fA-F]{6})['\"]?", line)
        if m:
            parsed[m.group(1)] = m.group(2)
    return parsed


def list_bg_images(bg_dir: pathlib.Path) -> list[pathlib.Path]:
    if not bg_dir.is_dir():
        return []
    files = []
    for p in sorted(bg_dir.iterdir(), key=lambda x: x.name.lower()):
        if not p.is_file():
            continue
        if p.name.lower() == "omarchy.webp":
            continue
        if p.suffix.lower() in IMAGE_EXTS:
            files.append(p)
    return files


def read_active_theme(state_dir: pathlib.Path) -> str:
    name_file = state_dir / "current" / "theme.name"
    if name_file.is_file():
        val = name_file.read_text(encoding="utf-8", errors="replace").strip()
        if val:
            return val
    link = state_dir / "current" / "theme"
    if link.exists():
        return link.resolve().name
    return ""


def scan_themes(user_dir: pathlib.Path, stock_dir: pathlib.Path, state_dir: pathlib.Path) -> dict[str, object]:
    active_theme = read_active_theme(state_dir)
    stock_slugs = {p.name for p in stock_dir.iterdir() if p.is_dir()} if stock_dir.is_dir() else set()
    user_real_slugs = {p.name for p in user_dir.iterdir() if p.is_dir() and not p.is_symlink()} if user_dir.is_dir() else set()

    seen: set[str] = set()
    themes: list[dict[str, object]] = []

    for base in (user_dir, stock_dir):
        if not base.is_dir():
            continue
        for entry in sorted(base.iterdir(), key=lambda p: p.name.lower()):
            if not entry.is_dir():
                continue
            slug = entry.name
            if slug in seen:
                continue
            colors_path = entry / "colors.toml"
            if not colors_path.is_file():
                continue
            seen.add(slug)

            colors = parse_colors_toml(colors_path)
            bg = normalize_hex(colors.get("background") or colors.get("color0"), "#11131a")
            fg = normalize_hex(colors.get("foreground") or colors.get("color7"), "#eef2fa")
            accent = normalize_hex(colors.get("accent") or colors.get("color4"), "#5e9eff")
            surface = normalize_hex(colors.get("lighter_background") or colors.get("color0"), bg)
            secondary = normalize_hex(colors.get("color2") or colors.get("color6") or colors.get("green"), accent)
            tertiary = normalize_hex(colors.get("color4") or colors.get("color5") or colors.get("magenta"), accent)
            red = normalize_hex(colors.get("red") or colors.get("color1"), "#ff6b7a")
            yellow = normalize_hex(colors.get("yellow") or colors.get("color3"), "#f5c451")
            green = normalize_hex(colors.get("green") or colors.get("color2"), "#34d399")

            mode_raw = str(colors.get("mode", "")).strip().lower()
            is_light = mode_raw == "light" if mode_raw in ("light", "dark") else is_light_hex(bg)

            bg_images = list_bg_images(entry / "backgrounds")
            preview_path = str(bg_images[0]) if bg_images else ""
            if not preview_path:
                for ext in (".png", ".jpg", ".jpeg", ".webp"):
                    cand = entry / f"preview{ext}"
                    if cand.is_file():
                        preview_path = str(cand)
                        break

            is_opro = slug.startswith("opro-")
            themes.append(
                {
                    "slug": slug,
                    "name": format_name(slug),
                    "isOpro": is_opro,
                    "isLight": is_light,
                    "modeLabel": "light" if is_light else "dark",
                    "isActive": slug == active_theme,
                    "isDeletable": (slug in user_real_slugs) and (slug not in stock_slugs),
                    "wallpaperPath": preview_path,
                    "wallpaperCount": len(bg_images),
                    "background": bg,
                    "surface": surface,
                    "foreground": fg,
                    "accent": accent,
                    "secondary": secondary,
                    "tertiary": tertiary,
                    "red": red,
                    "yellow": yellow,
                    "green": green,
                }
            )

    def sort_key(item: dict[str, object]) -> tuple[int, int, str]:
        slug = str(item["slug"])
        is_opro = bool(item["isOpro"])
        rank = HERO_ORDER.get(slug, 10 if is_opro else 50)
        return (0 if is_opro else 1, rank, str(item["name"]).lower())

    themes.sort(key=sort_key)
    return {"activeTheme": active_theme, "themes": themes}


def scan_wallpapers(
    user_dir: pathlib.Path,
    stock_dir: pathlib.Path,
    state_dir: pathlib.Path,
    user_bg_dir: pathlib.Path,
) -> dict[str, object]:
    active_theme = read_active_theme(state_dir)
    bg_link = state_dir / "current" / "background"
    active_real = os.path.realpath(bg_link) if bg_link.exists() else ""

    seen_real: set[str] = set()
    seen_theme_files: set[tuple[str, str]] = set()
    wallpapers: list[dict[str, object]] = []

    def add_image(img_path: pathlib.Path, theme_slug: str, is_current: bool) -> None:
        real = os.path.realpath(img_path)
        key = (theme_slug, img_path.name)
        if real in seen_real or (theme_slug and key in seen_theme_files):
            return
        seen_real.add(real)
        if theme_slug:
            seen_theme_files.add(key)
        w, h = image_dimensions(img_path)
        wallpapers.append(
            {
                "filePath": str(img_path),
                "fileName": img_path.name,
                "title": format_wallpaper_title(img_path.name),
                "themeSlug": theme_slug,
                "themeName": format_name(theme_slug) if theme_slug else "",
                "isCurrentTheme": is_current,
                "isActive": bool(active_real and real == active_real),
                "width": w,
                "height": h,
            }
        )

    # 1. Current active theme backgrounds + user custom backgrounds/<active_theme>
    current_candidates = [state_dir / "current" / "theme" / "backgrounds"]
    if active_theme:
        current_candidates.extend(
            [
                user_dir / active_theme / "backgrounds",
                stock_dir / active_theme / "backgrounds",
            ]
        )
    for cand in current_candidates:
        imgs = list_bg_images(cand)
        if imgs:
            for p in imgs:
                add_image(p, active_theme, True)
            break

    if active_theme:
        for p in list_bg_images(user_bg_dir / active_theme):
            add_image(p, active_theme, True)

    # 2. All curated Opro flagship wallpapers (sorted in hero order)
    if user_dir.is_dir():
        opro_dirs = [p for p in user_dir.iterdir() if p.is_dir() and p.name.startswith("opro-")]
        opro_dirs.sort(key=lambda p: (HERO_ORDER.get(p.name, 99), p.name))
        for tdir in opro_dirs:
            for p in list_bg_images(tdir / "backgrounds"):
                add_image(p, tdir.name, tdir.name == active_theme)

    return {
        "activeTheme": active_theme,
        "activeWallpaper": active_real,
        "wallpapers": wallpapers,
    }


def main() -> int:
    omarchy_path = os.environ.get("OMARCHY_PATH", "/usr/share/omarchy")
    home = pathlib.Path.home()
    xdg_config = pathlib.Path(os.environ.get("XDG_CONFIG_HOME", home / ".config"))
    xdg_state = pathlib.Path(os.environ.get("XDG_STATE_HOME", home / ".local/state"))

    parser = argparse.ArgumentParser(description="Scan Opro themes and wallpapers")
    parser.add_argument("--mode", choices=["themes", "wallpapers"], required=True)
    parser.add_argument("--user-themes", default=str(xdg_config / "omarchy" / "themes"))
    parser.add_argument("--stock-themes", default=str(pathlib.Path(omarchy_path) / "themes"))
    parser.add_argument("--state-dir", default=str(xdg_state / "omarchy"))
    parser.add_argument("--user-bg-dir", default=str(xdg_config / "omarchy" / "backgrounds"))
    args = parser.parse_args()

    user_dir = pathlib.Path(args.user_themes)
    stock_dir = pathlib.Path(args.stock_themes)
    state_dir = pathlib.Path(args.state_dir)
    user_bg_dir = pathlib.Path(args.user_bg_dir)

    if args.mode == "themes":
        payload = scan_themes(user_dir, stock_dir, state_dir)
    else:
        payload = scan_wallpapers(user_dir, stock_dir, state_dir, user_bg_dir)

    json.dump(payload, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
