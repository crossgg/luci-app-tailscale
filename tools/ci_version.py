#!/usr/bin/env python3
"""Resolve the CI build version without modifying any repository file.

Priority:
  1. workflow_dispatch `version` input (when manually triggered and non-empty)
  2. `v*` tag name (strip leading 'v')
  3. default version from tools/build_ipk.py / Makefile

Prints `version=<version>-<release>` for GitHub Actions `$GITHUB_OUTPUT`.
"""
import argparse
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_VERSION = "1.0.0-10"


def parse_version(s):
    s = s.strip()
    if s.startswith("v"):
        s = s[1:]
    m = re.match(r"^(\d+\.\d+\.\d+)-(\d+)$", s)
    if not m:
        raise SystemExit(f"invalid version {s!r}; expected e.g. 1.0.0-10 or v1.0.0-10")
    return f"{m.group(1)}-{m.group(2)}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", default="", help="tag name, e.g. v1.0.0-10")
    ap.add_argument("--input", default="", help="manual workflow_dispatch version")
    ap.add_argument("--default", default=DEFAULT_VERSION, help="fallback version")
    args = ap.parse_args()

    raw = args.input.strip() or (args.tag.strip() if args.tag.strip().startswith("v") else "")
    version = parse_version(raw) if raw else parse_version(args.default)
    print(f"version={version}")


if __name__ == "__main__":
    main()
