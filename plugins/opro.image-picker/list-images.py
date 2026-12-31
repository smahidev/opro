#!/usr/bin/env python3
"""List image files for Opro's generic image picker IPC."""

from __future__ import annotations

import os
import pathlib
import sys

IMAGE_EXTENSIONS = {".avif", ".bmp", ".gif", ".heic", ".jpeg", ".jpg", ".png", ".tif", ".tiff", ".webp"}


def main() -> int:
    raw = sys.argv[1] if len(sys.argv) > 1 else ""
    candidates = []
    for line in raw.splitlines():
        candidates.extend(part for part in line.split(os.pathsep) if part)
    seen: set[str] = set()
    paths: list[pathlib.Path] = []
    for value in candidates:
        base = pathlib.Path(value).expanduser()
        if base.is_file() and base.suffix.lower() in IMAGE_EXTENSIONS:
            found = [base]
        elif base.is_dir():
            try:
                found = (p for p in base.rglob("*") if p.is_file() and p.suffix.lower() in IMAGE_EXTENSIONS)
            except OSError:
                continue
        else:
            continue
        for path in found:
            try:
                clean = str(path.resolve())
            except OSError:
                continue
            if clean not in seen:
                seen.add(clean)
                paths.append(pathlib.Path(clean))
    paths.sort(key=lambda p: (p.name.casefold(), str(p).casefold()))
    for path in paths:
        print(f"{path}\t{path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
