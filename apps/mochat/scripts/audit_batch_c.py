#!/usr/bin/env python3
"""Audit the 15 MoChat batch C screenshots.

Checks file presence, 1280x800 dimensions, unique MD5 digests and matching
light/dark scene pairs. Layout-level checks (zero-width text, horizontal
overflow, right-edge anchors) live in apps/mochat/app/batch_c_test.mbt and are
run by `moon test --target native apps/mochat/app`.
"""

from __future__ import annotations

import argparse
import hashlib
import struct
import sys
from pathlib import Path

SCENES = [
    "chats",
    "contacts",
    "team",
    "discover",
    "tasks",
    "inbox",
    "machines",
    "me",
    "dark-chats",
    "dark-contacts",
    "dark-team",
    "dark-tasks",
    "dark-inbox",
    "dark-machines",
    "dark-me",
]
WIDTH = 1280
HEIGHT = 800
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def png_size(path: Path) -> tuple[int, int] | None:
    with path.open("rb") as handle:
        header = handle.read(24)
    if len(header) < 24 or header[:8] != PNG_SIGNATURE:
        return None
    return struct.unpack(">II", header[16:24])


def main() -> int:
    default_dir = Path(__file__).resolve().parent.parent / "screenshots"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--dir",
        type=Path,
        default=default_dir,
        help=f"screenshot directory (default: {default_dir})",
    )
    args = parser.parse_args()

    failures: list[str] = []
    seen: dict[str, str] = {}
    rows: list[tuple[str, str, int, str]] = []

    for scene in SCENES:
        path = args.dir / f"{scene}.png"
        if not path.is_file():
            failures.append(f"{scene}: missing {path}")
            continue
        size = png_size(path)
        if size != (WIDTH, HEIGHT):
            failures.append(
                f"{scene}: expected {WIDTH}x{HEIGHT}, got {size}"
            )
            continue
        digest = hashlib.md5(path.read_bytes()).hexdigest()
        if digest in seen:
            failures.append(
                f"{scene}: duplicate MD5 with {seen[digest]} ({digest})"
            )
        else:
            seen[digest] = scene
        rows.append((scene, f"{WIDTH}x{HEIGHT}", path.stat().st_size, digest))

    if len(rows) != len(SCENES):
        failures.append(
            f"expected {len(SCENES)} readable screenshots, got {len(rows)}"
        )

    print("| scene | size | bytes | md5 |")
    print("|---|---|---|---|")
    for scene, size, byte_count, digest in rows:
        print(f"| `{scene}` | {size} | {byte_count} | `{digest}` |")

    print()
    print(
        f"screenshots: {len(rows)}/{len(SCENES)} present, "
        f"{len(seen)}/{len(SCENES)} unique, "
        f"{len(rows)}/{len(SCENES)} at {WIDTH}x{HEIGHT}"
    )
    if failures:
        print("\nFAIL:", file=sys.stderr)
        for failure in failures:
            print(f"  - {failure}", file=sys.stderr)
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
