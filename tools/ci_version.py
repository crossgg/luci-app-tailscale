#!/usr/bin/env python3
"""Resolve the CI build version and stamp it into the package Makefile and build script.

Priority: --input (workflow_dispatch) > --tag (tag push) > current Makefile version.

Usage:
    python tools/ci_version.py --tag v1.0.0-9
    python tools/ci_version.py --input 1.0.0-9
    python tools/ci_version.py

Prints `version=<version>-<release>` for GitHub Actions `$GITHUB_OUTPUT`.
"""
import argparse
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAKEFILE = ROOT / "luci-app-tailscale-lua" / "Makefile"
BUILD_SCRIPT = ROOT / "tools" / "build_ipk.py"


def read_makefile_version():
    t = MAKEFILE.read_text(encoding="utf-8")
    v = re.search(r"^PKG_VERSION:=(\S+)", t, re.M)
    r = re.search(r"^PKG_RELEASE:=(\S+)", t, re.M)
    if not (v and r):
        raise SystemExit("cannot read PKG_VERSION/PKG_RELEASE from Makefile")
    return v.group(1), r.group(1)


def parse_version(s):
    s = s.strip()
    if s.startswith("v"):
        s = s[1:]
    m = re.match(r"^(\d+\.\d+\.\d+)-(\d+)$", s)
    if not m:
        raise SystemExit(f"invalid version {s!r}; expected e.g. 1.0.0-9 or v1.0.0-9")
    return m.group(1), m.group(2)


def stamp(version, release):
    t = MAKEFILE.read_text(encoding="utf-8")
    t = re.sub(r"^PKG_VERSION:=.*$", f"PKG_VERSION:={version}", t, count=1, flags=re.M)
    t = re.sub(r"^PKG_RELEASE:=.*$", f"PKG_RELEASE:={release}", t, count=1, flags=re.M)
    MAKEFILE.write_text(t, encoding="utf-8", newline="\n")

    b = BUILD_SCRIPT.read_text(encoding="utf-8")
    b = re.sub(r'^VERSION = ".*"$', f'VERSION = "{version}"', b, count=1, flags=re.M)
    b = re.sub(r'^RELEASE = ".*"$', f'RELEASE = "{release}"', b, count=1, flags=re.M)
    BUILD_SCRIPT.write_text(b, encoding="utf-8", newline="\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", default="", help="tag name, e.g. v1.0.0-9")
    ap.add_argument("--input", default="", help="manual workflow_dispatch version")
    args = ap.parse_args()

    raw = args.input.strip() or args.tag.strip()
    version, release = parse_version(raw) if raw else read_makefile_version()
    stamp(version, release)
    print(f"version={version}-{release}")


if __name__ == "__main__":
    main()
