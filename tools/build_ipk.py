#!/usr/bin/env python3
"""Pack luci-app-tailscale-lua into OpenWrt 21.02 ipk files without an SDK.

Everything in these packages is architecture independent (Lua + templates +
po/lmo), so luci.mk would only tar the trees and write control files.  The
outer format used here is the one OpenWrt 21.02's package.mk produces: a
gzip-compressed tar holding ./debian-binary, ./data.tar.gz and ./control.tar.gz.

Two packages are produced:
  * luci-app-tailscale-lua           - controller, views, CBI model, helper
  * luci-i18n-tailscale-lua-zh-cn    - compiled Chinese catalog + uci default

The i18n .lmo is compiled by tools/po2lmo.py (a Python port of luci's po2lmo.c),
so the GitHub Actions SDK build and this script produce the same files.
"""
import gzip
import io
import os
import pathlib
import shutil
import tarfile
import time

from po2lmo import compile_po

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent
PKG = ROOT / "luci-app-tailscale-lua"
OUT = ROOT / "dist"

NAME = "luci-app-tailscale-lua"
I18N_NAME = "luci-i18n-tailscale-lua-zh-cn"
# Version comes from LUCI_TAILSCALE_VERSION (CI injects it from the tag or
# workflow_dispatch input); no repository files need to be edited for a release.
_full_version = os.environ.get("LUCI_TAILSCALE_VERSION") or "1.0.0-10"
VERSION, RELEASE = _full_version.rsplit("-", 1)

# LuCI 21.02 caches the controller index in /tmp/luci-indexcache and only
# rebuilds it when a controller file is NEWER than the cache.  Files packed
# with an old mtime never invalidate that cache, so the new menu stays hidden
# until the cache is deleted by hand.  Default to the current time.
MTIME = int(os.environ.get("SOURCE_DATE_EPOCH", str(int(time.time()))))


def _tar_gz(members):
    """members: list of (arcname, bytes | None, mode); None = directory."""
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.GNU_FORMAT) as tar:
        for arcname, data, mode in members:
            ti = tarfile.TarInfo(arcname)
            ti.uid = ti.gid = 0
            ti.uname = ti.gname = "root"
            ti.mtime = MTIME
            if data is None:
                ti.type = tarfile.DIRTYPE
                ti.mode = 0o755
                tar.addfile(ti)
            else:
                ti.size = len(data)
                ti.mode = mode
                tar.addfile(ti, io.BytesIO(data))
    return gzip.compress(buf.getvalue(), mtime=0)


def _file_mode(rel):
    # the helper in /usr/libexec and the uci-defaults script must be executable
    s = "/" + rel
    if "/libexec/" in s or "/bin/" in s or "/sbin/" in s or "/uci-defaults/" in s:
        return 0o755
    return 0o644


def _tree(root_dir):
    """Return (files dict arcname->(bytes, mode), list of dir arcnames, size)."""
    root = pathlib.Path(root_dir)
    files = {}
    dirs = set()
    size = 0
    for p in sorted(root.rglob("*")):
        if not p.is_file():
            continue
        rel = p.relative_to(root).as_posix()
        parts = rel.split("/")
        for i in range(1, len(parts)):
            dirs.add("./" + "/".join(parts[:i]))
        blob = p.read_bytes()
        files["./" + rel] = (blob, _file_mode(rel))
        size += len(blob)
    return files, sorted(dirs), size


def _members(files, dirs):
    out = [(d, None, 0o755) for d in dirs]
    for name in sorted(files):
        blob, mode = files[name]
        out.append((name, blob, mode))
    return out


def _control(pkg, version, depends, installed_kb, description):
    ctrl = (
        f"Package: {pkg}\n"
        f"Version: {version}\n"
        f"Depends: {depends}\n"
        f"Section: luci\n"
        f"Architecture: all\n"
        f"Installed-Size: {installed_kb}\n"
        f"Maintainer: crossgg\n"
        f"SourceDateEpoch: {MTIME}\n"
        f"Description: {description}\n"
    )
    return ctrl


def _write_ipk(dest, data_tar, control_tar):
    outer = io.BytesIO()
    with tarfile.open(fileobj=outer, mode="w", format=tarfile.GNU_FORMAT) as tar:
        for name, blob in (
            ("./debian-binary", b"2.0\n"),
            ("./data.tar.gz", data_tar),
            ("./control.tar.gz", control_tar),
        ):
            ti = tarfile.TarInfo(name)
            ti.size = len(blob)
            ti.mode = 0o644
            ti.uid = ti.gid = 0
            ti.uname = ti.gname = "root"
            ti.mtime = MTIME
            tar.addfile(ti, io.BytesIO(blob))
    with open(dest, "wb") as fh:
        fh.write(gzip.compress(outer.getvalue(), mtime=0))
    print(f"built {dest} ({dest.stat().st_size} bytes)")


def build_main():
    files, dirs, size = _tree(PKG / "root")
    data_tar = _tar_gz(_members(files, dirs))

    version = f"{VERSION}-{RELEASE}"
    ctrl = _control(
        NAME, version, "luci-base", size // 1024,
        "Lua LuCI interface for Tailscale on OpenWrt 21.02 (Lua LuCI, no ucode)")
    # Same postinst as the default one luci.mk adds for luci packages:
    # invalidate the index cache so the new controller/menu takes effect.
    postinst = (
        "#!/bin/sh\n"
        '[ -n "${IPKG_INSTROOT}" ] || {\n'
        "\trm -f /tmp/luci-indexcache\n"
        "\trm -rf /tmp/luci-modulecache/\n"
        "\tkillall -HUP rpcd 2>/dev/null\n"
        "\texit 0\n"
        "}\n"
    )
    control_tar = _tar_gz([
        ("./control", ctrl.encode(), 0o644),
        ("./postinst", postinst.encode(), 0o755),
    ])

    dest = OUT / f"{NAME}_{version}_all.ipk"
    _write_ipk(dest, data_tar, control_tar)
    return dest, files


def build_i18n():
    po = (PKG / "po" / "zh_Hans" / "tailscale.po").read_text(encoding="utf-8")
    lmo = compile_po(po)

    uci_defaults = (
        "uci set luci.languages.zh_cn='简体中文 (Chinese Simplified)'; uci commit luci\n"
    )
    files = {
        "./usr/lib/lua/luci/i18n/tailscale.zh-cn.lmo": (lmo, 0o644),
        "./etc/uci-defaults/luci-i18n-tailscale-lua-zh-cn": (uci_defaults.encode(), 0o755),
    }
    dirs = [
        "./usr", "./usr/lib", "./usr/lib/lua", "./usr/lib/lua/luci",
        "./usr/lib/lua/luci/i18n", "./etc", "./etc/uci-defaults",
    ]
    data_tar = _tar_gz(_members(files, dirs))

    version = f"{VERSION}-{RELEASE}"
    size = sum(len(b) for b, _ in files.values())
    ctrl = _control(
        I18N_NAME, version, NAME, size // 1024,
        "Simplified Chinese translation for luci-app-tailscale-lua")

    postinst = (
        "#!/bin/sh\n"
        '[ -n "${IPKG_INSTROOT}" ] || {\n'
        "\t( . /etc/uci-defaults/luci-i18n-tailscale-lua-zh-cn ) && "
        "rm -f /etc/uci-defaults/luci-i18n-tailscale-lua-zh-cn\n"
        "\texit 0\n"
        "}\n"
    )
    control_tar = _tar_gz([
        ("./control", ctrl.encode(), 0o644),
        ("./postinst", postinst.encode(), 0o755),
    ])

    dest = OUT / f"{I18N_NAME}_{version}_all.ipk"
    _write_ipk(dest, data_tar, control_tar)
    return dest


def write_checksums():
    """Write dist/SHA256SUMS for the current version's ipk files only."""
    import hashlib
    lines = []
    for pkg in (NAME, I18N_NAME):
        p = OUT / f"{pkg}_{VERSION}-{RELEASE}_all.ipk"
        if p.is_file():
            h = hashlib.sha256(p.read_bytes()).hexdigest()
            lines.append(f"{h}  {p.name}")
    (OUT / "SHA256SUMS").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print("wrote dist/SHA256SUMS")


def main():
    OUT.mkdir(exist_ok=True)
    build_main()
    build_i18n()
    write_checksums()


if __name__ == "__main__":
    main()
