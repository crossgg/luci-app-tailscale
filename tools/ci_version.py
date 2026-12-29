#!/usr/bin/env python3
"""Resolve the CI build version and stamp it into the package Makefile and build script.

Priority: --input (workflow_dispatch) > --tag (tag push) > current Makefile version.

Note: luci.mk uses PKG_VERSION directly as the ipk version and ignores
PKG_RELEASE, so the full version (e.g. 1.0.0-10) must go into PKG_VERSION.
The local Python packer builds the same full version from VERSION + RELEASE.

Usage:
    python tools/ci_version.py --tag v1.0.0-10
    python tools/ci_version.py --input 1.0.0-10
    python tools/ci_version.py

Prints `version=<version>-<release>` for GitHub Actions `$GITHUB_OUTPUT`.
"""
import argparse
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAKEFILE = ROOT / "luci-app-tailscale-lua" / "Makefile"
BUILD_SCRIPT = ROOT / "tools" / "build_ipk.py"


def parse_version(s):
    s = s.strip()
    if s.startswith("v"):
        s = s[1:]
    m = re.match(r"^(\d+\.\d+\.\d+)-(\d+)$", s)
    if not m:
        raise SystemExit(f"invalid version {s!r}; expected e.g. 1.0.0-10 or v1.0.0-10")
    return m.group(1), m.group(2)


def read_makefile_version():
    t = MAKEFILE.read_text(encoding="utf-8")
    m = re.search(r"^PKG_VERSION:=(\d+\.\d+\.\d+-\d+)\s*$", t, re.M)
    if not m:
        raise SystemExit("cannot parse PKG_VERSION from Makefile (expected X.Y.Z-N)")
    return parse_version(m.group(1))


def stamp(version, release):
    t = MAKEFILE.read_text(encoding="utf-8")
    t = re.sub(r"^PKG_VERSION:=.*$", f"PKG_VERSION:={version}-{release}", t, count=1, flags=re.M)
    t = re.sub(r"^PKG_RELEASE:=.*$", "PKG_RELEASE:=1", t, count=1, flags=re.M)
    MAKEFILE.write_text(t, encoding="utf-8", newline="\n")

    b = BUILD_SCRIPT.read_text(encoding="utf-8")
    b = re.sub(r'^VERSION = ".*"$', f'VERSION = "{version}"', b, count=1, flags=re.M)
    b = re.sub(r'^RELEASE = ".*"$', f'RELEASE = "{release}"', b, count=1, flags=re.M)
    BUILD_SCRIPT.write_text(b, encoding="utf-8", newline="\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", default="", help="tag name, e.g. v1.0.0-10 (ignored unless it starts with v)")
    ap.add_argument("--input", default="", help="manual workflow_dispatch version")
    args = ap.parse_args()

    raw = args.input.strip() or (args.tag.strip() if args.tag.strip().startswith("v") else "")
    version, release = parse_version(raw) if raw else read_makefile_version()
    stamp(version, release)
    print(f"version={version}-{release}")


if __name__ == "__main__":
    main()
