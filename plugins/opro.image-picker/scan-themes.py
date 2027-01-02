#!/usr/bin/env python3
"""Scan Opro themes (grouped into Dark/Light families) and wallpapers."""

from __future__ import annotations

import argparse
import colorsys
import hashlib
import json
import os
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import tomllib

IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".webp"}
HERO_ORDER = {
    "opro-glass-dark": 0,
    "opro-glass-light": 1,
    "opro-aurora": 2,
    "opro-aurora-light": 3,
    "opro-sunset": 4,
    "opro-sunset-light": 5,
    "opro-minimal-dark": 6,
    "opro-minimal-light": 7,
    "opro-custom": 8,
    "opro-custom-dark": 8,
    "opro-custom-light": 9,
}
FAMILY_ORDER = {
    "opro-glass": 0,
    "opro-aurora": 1,
    "opro-sunset": 2,
    "opro-minimal": 3,
    "opro-custom": 4,
}
BUNDLED_THEME_SLUGS: frozenset[str] = frozenset({
    "anduril-bluechip",
    "catppuccin",
    "catppuccin-latte",
    "ethereal",
    "everforest",
    "flexoki-light",
    "gruvbox",
    "hackerman",
    "jade-horse",
    "kanagawa",
    "last-horizon",
    "lumon",
    "lupine",
    "matte-black",
    "miasma",
    "nord",
    "opro-aurora",
    "opro-aurora-light",
    "opro-glass-dark",
    "opro-glass-light",
    "opro-minimal-dark",
    "opro-minimal-light",
    "opro-sunset",
    "opro-sunset-light",
    "retro-82",
    "ristretto",
    "rose-pine",
    "solitude",
    "starship",
    "tokyo-night",
    "vantablack",
    "white",
})


def family_id_for_slug(slug: str) -> str:
    clean = slug.strip().lower()
    if clean in ("catppuccin", "catppuccin-latte"):
        return "catppuccin"
    if clean.endswith("-dark"):
        return clean[:-5]
    if clean.endswith("-light"):
        return clean[:-6]
    return clean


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


def hex_to_rgb01(hx: str) -> tuple[float, float, float]:
    s = hx.lstrip("#")
    if len(s) != 6:
        return (0.37, 0.62, 1.0)
    return (int(s[0:2], 16) / 255.0, int(s[2:4], 16) / 255.0, int(s[4:6], 16) / 255.0)


def rgb01_to_hex(r: float, g: float, b: float) -> str:
    ri = max(0, min(255, round(r * 255.0)))
    gi = max(0, min(255, round(g * 255.0)))
    bi = max(0, min(255, round(b * 255.0)))
    return f"#{ri:02x}{gi:02x}{bi:02x}"


def adjust_hsl(hx: str, target_lightness: float, min_sat: float = 0.0, max_sat: float = 1.0) -> str:
    r, g, b = hex_to_rgb01(hx)
    h, _, s = colorsys.rgb_to_hls(r, g, b)
    s = max(min_sat, min(max_sat, s))
    l = max(0.02, min(0.98, target_lightness))
    nr, ng, nb = colorsys.hls_to_rgb(h, l, s)
    return rgb01_to_hex(nr, ng, nb)


def is_light_hex(hex_color: str) -> bool:
    r, g, b = hex_to_rgb01(hex_color)
    return (0.2126 * r + 0.7152 * g + 0.0722 * b) > 0.45


def synthesize_preview_variant(source: dict[str, object], target_mode: str, family_id: str) -> dict[str, object]:
    is_light = target_mode == "light"
    acc_src = str(source.get("accent") or "#5e9eff")
    ar, ag, ab = hex_to_rgb01(acc_src)
    h, _, s = colorsys.rgb_to_hls(ar, ag, ab)
    bg_s = min(0.22, s * 0.30)

    def tinted(luma: float) -> str:
        nr, ng, nb = colorsys.hls_to_rgb(h, luma, bg_s)
        return rgb01_to_hex(nr, ng, nb)

    return {
        "slug": f"{family_id}-{target_mode}",
        "exists": False,
        "wallpaperPath": str(source.get("wallpaperPath") or ""),
        "thumbnailPath": str(source.get("thumbnailPath") or source.get("wallpaperPath") or ""),
        "wallpaperCount": int(source.get("wallpaperCount") or 0),
        "background": tinted(0.965) if is_light else tinted(0.085),
        "surface": "#ffffff" if is_light else tinted(0.135),
        "foreground": adjust_hsl(acc_src, 0.14, 0.08, 0.25) if is_light else adjust_hsl(acc_src, 0.93, 0.06, 0.22),
        "accent": adjust_hsl(acc_src, 0.44, 0.55, 0.88) if is_light else adjust_hsl(acc_src, 0.64, 0.55, 0.92),
        "secondary": adjust_hsl(str(source.get("secondary") or acc_src), 0.38 if is_light else 0.64, 0.45, 0.90),
        "tertiary": adjust_hsl(str(source.get("tertiary") or acc_src), 0.46 if is_light else 0.68, 0.45, 0.90),
        "red": adjust_hsl(str(source.get("red") or "#e05263"), 0.46 if is_light else 0.66, 0.45, 0.90),
        "yellow": adjust_hsl(str(source.get("yellow") or "#d4a72c"), 0.36 if is_light else 0.68, 0.45, 0.90),
        "green": adjust_hsl(str(source.get("green") or "#2bb673"), 0.38 if is_light else 0.64, 0.45, 0.90),
    }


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


def get_thumbnail_path(src: pathlib.Path, thumb_dir: pathlib.Path | None, vips_bin: str | None) -> str:
    if not src.is_file():
        return ""
    if not thumb_dir or not vips_bin:
        return str(src)
    try:
        real = os.path.realpath(src)
        st = os.stat(real)
        if st.st_size < 180_000 and src.suffix.lower() in (".jpg", ".jpeg"):
            return str(src)
        key = hashlib.sha1(f"{real}|{st.st_mtime_ns}|{st.st_size}".encode("utf-8")).hexdigest()
        dst = thumb_dir / f"{key}.jpg"
        if dst.is_file() and dst.stat().st_size > 0:
            return str(dst)
        thumb_dir.mkdir(parents=True, exist_ok=True)
        tmp = thumb_dir / f".{key}.{os.getpid()}.tmp.jpg"
        res = subprocess.run(
            [vips_bin, real, "--size", "480x270", "-o", f"{tmp}[Q=82,strip]"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=5,
            check=False,
        )
        if res.returncode == 0 and tmp.is_file() and tmp.stat().st_size > 0:
            tmp.replace(dst)
            return str(dst)
        if tmp.exists():
            tmp.unlink()
    except Exception:
        pass
    return str(src)


def variant_payload(item: dict[str, object]) -> dict[str, object]:
    return {
        "slug": item["slug"],
        "exists": True,
        "wallpaperPath": item["wallpaperPath"],
        "thumbnailPath": item.get("thumbnailPath") or item["wallpaperPath"],
        "wallpaperCount": item["wallpaperCount"],
        "background": item["background"],
        "surface": item["surface"],
        "foreground": item["foreground"],
        "accent": item["accent"],
        "secondary": item["secondary"],
        "tertiary": item["tertiary"],
        "red": item["red"],
        "yellow": item["yellow"],
        "green": item["green"],
    }


def scan_themes(
    user_dir: pathlib.Path,
    stock_dir: pathlib.Path,
    state_dir: pathlib.Path,
    thumb_dir: pathlib.Path | None = None,
    vips_bin: str | None = None,
) -> dict[str, object]:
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
            if mode_raw in ("light", "dark"):
                is_light = mode_raw == "light"
            elif (entry / "light.mode").is_file():
                is_light = True
            else:
                is_light = is_light_hex(bg)

            bg_images = list_bg_images(entry / "backgrounds")
            preview_path = str(bg_images[0]) if bg_images else ""
            if not preview_path:
                for ext in (".png", ".jpg", ".jpeg", ".webp"):
                    cand = entry / f"preview{ext}"
                    if cand.is_file():
                        preview_path = str(cand)
                        break

            is_opro = slug.startswith("opro-")
            thumb_path = get_thumbnail_path(pathlib.Path(preview_path), thumb_dir, vips_bin) if preview_path else ""
            themes.append(
                {
                    "slug": slug,
                    "familyId": family_id_for_slug(slug),
                    "name": format_name(slug),
                    "isOpro": is_opro,
                    "isLight": is_light,
                    "modeLabel": "light" if is_light else "dark",
                    "isActive": slug == active_theme,
                    "isDeletable": (slug in user_real_slugs) and (slug not in stock_slugs) and (slug not in BUNDLED_THEME_SLUGS),
                    "wallpaperPath": preview_path,
                    "thumbnailPath": thumb_path,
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

    grouped: dict[str, dict[str, object]] = {}
    for item in themes:
        fid = str(item["familyId"])
        grp = grouped.setdefault(
            fid,
            {
                "familyId": fid,
                "name": format_name(fid),
                "isOpro": bool(item["isOpro"]),
                "isActive": False,
                "activeMode": "",
                "activeSlug": "",
                "isDeletable": False,
                "deleteSlug": "",
                "wallpaperCount": 0,
                "dark": None,
                "light": None,
            },
        )
        if item["isOpro"]:
            grp["isOpro"] = True
        if int(item["wallpaperCount"]) > int(grp["wallpaperCount"]):
            grp["wallpaperCount"] = int(item["wallpaperCount"])
        if item["isLight"]:
            if grp["light"] is None:
                grp["light"] = variant_payload(item)
        else:
            if grp["dark"] is None:
                grp["dark"] = variant_payload(item)
        if item["isActive"]:
            grp["isActive"] = True
            grp["activeMode"] = "light" if item["isLight"] else "dark"
            grp["activeSlug"] = str(item["slug"])
        if item["isDeletable"] and (not grp["deleteSlug"] or item["isActive"]):
            grp["isDeletable"] = True
            grp["deleteSlug"] = str(item["slug"])

    theme_families: list[dict[str, object]] = []
    for fid, grp in grouped.items():
        dark = grp["dark"]
        light = grp["light"]
        if dark is None and light is not None:
            dark = synthesize_preview_variant(light, "dark", fid)
        elif light is None and dark is not None:
            light = synthesize_preview_variant(dark, "light", fid)
        if dark is None or light is None:
            continue
        grp["dark"] = dark
        grp["light"] = light
        grp["sourceSlug"] = str(
            grp["activeSlug"]
            or (dark["slug"] if dark.get("exists") else light["slug"])
        )
        theme_families.append(grp)

    theme_families.sort(
        key=lambda g: (
            0 if g["isOpro"] else 1,
            FAMILY_ORDER.get(str(g["familyId"]), 10 if g["isOpro"] else 50),
            str(g["name"]).lower(),
        )
    )

    return {"activeTheme": active_theme, "themes": themes, "themeFamilies": theme_families}


def scan_wallpapers(
    user_dir: pathlib.Path,
    stock_dir: pathlib.Path,
    state_dir: pathlib.Path,
    user_bg_dir: pathlib.Path,
    thumb_dir: pathlib.Path | None = None,
    vips_bin: str | None = None,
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
        thumb_path = get_thumbnail_path(img_path, thumb_dir, vips_bin)
        wallpapers.append(
            {
                "filePath": str(img_path),
                "thumbnailPath": thumb_path,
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

    seen_slugs: set[str] = set()
    for base in (user_dir, stock_dir):
        if not base.is_dir():
            continue
        theme_dirs = [p for p in base.iterdir() if p.is_dir() and p.name not in seen_slugs]
        theme_dirs.sort(key=lambda p: (0 if p.name.startswith("opro-") else 1, HERO_ORDER.get(p.name, 99), p.name.lower()))
        for tdir in theme_dirs:
            seen_slugs.add(tdir.name)
            for p in list_bg_images(tdir / "backgrounds"):
                add_image(p, tdir.name, tdir.name == active_theme)

    return {
        "activeTheme": active_theme,
        "activeWallpaper": active_real,
        "wallpapers": wallpapers,
    }


def main() -> int:
    home = pathlib.Path.home()
    xdg_config = pathlib.Path(os.environ.get("XDG_CONFIG_HOME", home / ".config"))
    xdg_state = pathlib.Path(os.environ.get("XDG_STATE_HOME", home / ".local/state"))
    default_cfg = pathlib.Path(os.environ["OPRO_CONFIG_DIR"]) if os.environ.get("OPRO_CONFIG_DIR") else (xdg_config / "opro")
    default_state = pathlib.Path(os.environ["OPRO_STATE_DIR"]) if os.environ.get("OPRO_STATE_DIR") else (xdg_state / "opro")
    default_stock = pathlib.Path(os.environ.get("OPRO_STOCK_THEMES_DIR", "/usr/share/opro/themes"))

    parser = argparse.ArgumentParser(description="Scan Opro themes and wallpapers")
    parser.add_argument("--mode", choices=["themes", "wallpapers"], required=True)
    parser.add_argument("--user-themes", default=str(default_cfg / "themes"))
    parser.add_argument("--stock-themes", default=str(default_stock))
    parser.add_argument("--state-dir", default=str(default_state))
    parser.add_argument("--user-bg-dir", default=str(default_cfg / "backgrounds"))
    parser.add_argument("--no-thumbs", action="store_true")
    args = parser.parse_args()

    user_dir = pathlib.Path(args.user_themes)
    stock_dir = pathlib.Path(args.stock_themes)
    state_dir = pathlib.Path(args.state_dir)
    user_bg_dir = pathlib.Path(args.user_bg_dir)
    xdg_cache = pathlib.Path(os.environ.get("XDG_CACHE_HOME", home / ".cache"))
    thumb_dir = None if args.no_thumbs else (xdg_cache / "opro" / "thumbs")
    vips_bin = None if args.no_thumbs else shutil.which("vipsthumbnail")

    if args.mode == "themes":
        payload = scan_themes(user_dir, stock_dir, state_dir, thumb_dir=thumb_dir, vips_bin=vips_bin)
    else:
        payload = scan_wallpapers(user_dir, stock_dir, state_dir, user_bg_dir, thumb_dir=thumb_dir, vips_bin=vips_bin)

    json.dump(payload, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
