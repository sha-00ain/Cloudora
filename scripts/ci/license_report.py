#!/usr/bin/env python3
"""Writes a licence report for every resolved Dart/Flutter package and fails
on strong-copyleft licences (GPL / AGPL / LGPL).

Heuristic keyword matching on each package's LICENSE file: it is a CI guard,
not legal advice. Unknown licences are listed so a human can review them.

usage: license_report.py [package_config.json] [output.md]
"""
import json
import re
import sys
from pathlib import Path
from urllib.parse import unquote, urlparse

CONFIG = Path(sys.argv[1] if len(sys.argv) > 1 else ".dart_tool/package_config.json")
OUTPUT = Path(sys.argv[2] if len(sys.argv) > 2 else "license-report.md")

RULES = [  # order matters: most specific first
    # MPL-2.0 first: its text names the GNU licences (secondary licences).
    ("MPL-2.0", re.compile(r"Mozilla Public License", re.I)),
    ("AGPL", re.compile(r"GNU AFFERO GENERAL PUBLIC", re.I)),
    ("LGPL", re.compile(r"GNU (LESSER|LIBRARY) GENERAL PUBLIC", re.I)),
    ("GPL", re.compile(r"GNU GENERAL PUBLIC LICENSE", re.I)),
    ("Apache-2.0", re.compile(r"Apache License", re.I)),
    ("BSD", re.compile(r"Redistribution and use in source and binary forms", re.I)),
    ("MIT", re.compile(r"Permission is hereby granted, free of charge|MIT License", re.I)),
    ("BSL-1.0", re.compile(r"Boost Software License", re.I)),
    ("ISC", re.compile(r"Permission to use, copy, modify, and/or distribute", re.I)),
]
COPYLEFT = {"GPL", "AGPL", "LGPL"}


def package_dir(config_dir: Path, root_uri: str) -> Path:
    parsed = urlparse(root_uri)
    if parsed.scheme == "file":
        path = unquote(parsed.path)
        # file:///C:/x -> /C:/x on Windows
        if re.match(r"^/[A-Za-z]:", path):
            path = path[1:]
        return Path(path)
    return (config_dir / unquote(root_uri)).resolve()


def classify(text: str) -> str:
    for name, rx in RULES:
        if rx.search(text):
            return name
    return "UNKNOWN"


def main() -> int:
    if not CONFIG.exists():
        print(f"{CONFIG} not found; run `flutter pub get` first.", file=sys.stderr)
        return 2
    data = json.loads(CONFIG.read_text(encoding="utf-8"))
    rows, bad, unknown = [], [], []
    for pkg in sorted(data["packages"], key=lambda p: p["name"]):
        if pkg["name"] == "cloudora":
            continue
        directory = package_dir(CONFIG.parent, pkg["rootUri"])
        files = [f for f in directory.glob("*") if re.match(r"(LICENSE|COPYING|UNLICENSE)", f.name, re.I)]
        if not files:
            rows.append((pkg["name"], "NO LICENSE FILE"))
            unknown.append(pkg["name"])
            continue
        text = files[0].read_text(encoding="utf-8", errors="replace")[:20000]
        kind = classify(text)
        rows.append((pkg["name"], kind))
        if kind in COPYLEFT:
            bad.append(f"{pkg['name']} ({kind})")
        if kind == "UNKNOWN":
            unknown.append(pkg["name"])

    lines = ["# Dependency licence report", "", "| Package | Licence (heuristic) |", "|---|---|"]
    lines += [f"| {n} | {k} |" for n, k in rows]
    lines += ["", f"Packages: {len(rows)}"]
    if unknown:
        lines += ["", "Needs manual review: " + ", ".join(unknown)]
    OUTPUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))

    if bad:
        print("::error::Copyleft licence detected: " + ", ".join(bad), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
