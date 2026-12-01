#!/usr/bin/env python3
"""Fail when a non-test MoonBit source file produces a compiler warning.

Test files are allowed to keep warnings for now: the suite has existing
deprecation and implicit-import warnings that are noise rather than product
defects. Everything else must stay clean.

Usage:
    python3 scripts/check_production_warnings.py [PACKAGE...]

With no package arguments the script uses scripts/native_packages.sh, which
selects the desktop package for the current host and skips the other one.
"""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path
from typing import Any, Iterable

ROOT = Path(__file__).resolve().parent.parent
TEST_SUFFIXES = ("_test.mbt", "_wbtest.mbt")
WARNING_LEVELS = {"warning", "warn"}
ERROR_LEVELS = {"error"}


def native_packages() -> list[str]:
    if len(sys.argv) > 1:
        return sys.argv[1:]
    result = subprocess.run(
        ["bash", "scripts/native_packages.sh"],
        cwd=ROOT,
        check=False,
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        sys.stderr.write(result.stderr)
        raise SystemExit("native_packages.sh failed")
    packages = [line.strip() for line in result.stdout.splitlines() if line.strip()]
    if not packages:
        raise SystemExit("native_packages.sh returned no packages")
    return packages


def load_diagnostics(text: str) -> list[dict[str, Any]]:
    """Parse either a JSON document, JSON-lines, or a concatenated stream."""
    text = text.strip()
    if not text:
        return []

    try:
        document = json.loads(text)
    except json.JSONDecodeError:
        document = None
    if document is not None:
        return list(expand_diagnostics(document))

    diagnostics: list[dict[str, Any]] = []
    for line in text.splitlines():
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            value = json.loads(line)
        except json.JSONDecodeError:
            continue
        diagnostics.extend(expand_diagnostics(value))
    if diagnostics:
        return diagnostics

    # Last resort: decode a stream of adjacent JSON objects without newlines.
    decoder = json.JSONDecoder()
    index = 0
    while index < len(text):
        while index < len(text) and text[index].isspace():
            index += 1
        if index >= len(text):
            break
        try:
            value, index = decoder.raw_decode(text, index)
        except json.JSONDecodeError:
            break
        diagnostics.extend(expand_diagnostics(value))
    return diagnostics


def expand_diagnostics(value: Any) -> Iterable[dict[str, Any]]:
    if isinstance(value, list):
        for item in value:
            yield from expand_diagnostics(item)
        return
    if not isinstance(value, dict):
        return
    if isinstance(value.get("diagnostics"), list):
        for item in value["diagnostics"]:
            yield from expand_diagnostics(item)
        return
    if "level" in value or "error_code" in value or "message" in value:
        yield value


def is_test_path(path: str) -> bool:
    return Path(path).name.endswith(TEST_SUFFIXES)


def loc_string(loc: Any) -> str:
    if isinstance(loc, str):
        return ":" + loc.split("-", 1)[0]
    if not isinstance(loc, dict):
        return ""
    start = loc.get("start")
    if isinstance(start, dict):
        line = start.get("line")
        column = start.get("column")
        if line is not None and column is not None:
            return f":{line}:{column}"
        if line is not None:
            return f":{line}"
    return ""


def display_path(path: str) -> str:
    if not path:
        return "<unknown>"
    try:
        return str(Path(path).resolve().relative_to(ROOT))
    except ValueError:
        return path


def code_string(code: Any) -> str:
    if isinstance(code, int):
        return f"{code:04d}"
    return str(code)


def report(diagnostics: list[tuple[str, dict[str, Any]]], label: str) -> None:
    for path, diagnostic in diagnostics:
        message = diagnostic.get("message", "")
        sys.stderr.write(
            f"{display_path(path)}{loc_string(diagnostic.get('loc'))} "
            f"[{code_string(diagnostic.get('error_code', ''))}] {message}\n"
        )
    sys.stderr.write(f"check_production_warnings: {len(diagnostics)} {label}\n")


def main() -> int:
    packages = native_packages()
    command = [
        "moon",
        "check",
        "--target",
        "native",
        "--output-json",
        "--no-mbti",
        "--diagnostic-limit",
        "100000",
        *packages,
    ]
    completed = subprocess.run(
        command,
        cwd=ROOT,
        check=False,
        capture_output=True,
        text=True,
    )
    if completed.returncode != 0:
        sys.stderr.write(completed.stderr)
        sys.stderr.write(completed.stdout)
        return completed.returncode

    diagnostics = load_diagnostics(completed.stdout)
    if not diagnostics and completed.stdout.strip():
        sys.stderr.write(completed.stdout)
        sys.stderr.write(
            "check_production_warnings: could not parse moon check diagnostics\n"
        )
        return 1

    production: list[tuple[str, dict[str, Any]]] = []
    errors: list[tuple[str, dict[str, Any]]] = []
    for diagnostic in diagnostics:
        level = str(diagnostic.get("level", "")).lower()
        path = diagnostic.get("path") or diagnostic.get("file") or ""
        if not isinstance(path, str):
            path = str(path)
        if level in ERROR_LEVELS:
            errors.append((path, diagnostic))
        elif level in WARNING_LEVELS and not is_test_path(path):
            production.append((path, diagnostic))

    if errors:
        report(errors, "compiler error(s)")
        return 1

    if production:
        report(production, "production warning(s)")
        return 1

    print("production warnings: none")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
