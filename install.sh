#!/bin/sh
# One-click installer for luci-app-tailscale-lua on OpenWrt 21.02 (Lua LuCI).
#
# Usage:
#   sh install.sh                        # install the main + zh-cn i18n ipk
#   sh install.sh --with-tailscale        # also install GuNanOvO Tailscale
#   sh install.sh --no-i18n               # install main package only
#   sh install.sh --version 1.0.0-10       # pin a version instead of latest release
#   sh install.sh --url <download-dir>    # mirror prefix for release assets
#   sh install.sh --local /tmp/dist        # offline: install local ipk files
#   sh install.sh --uninstall             # uninstall the LuCI app only
#   sh install.sh --uninstall --uninstall-tailscale   # also remove Tailscale
#
# Release assets are discovered through the GitHub releases API:
#   https://api.github.com/repos/crossgg/luci-app-tailscale/releases/latest
# and verified against SHA256SUMS when that file is available.

REPO_OWNER="crossgg"
REPO_NAME="luci-app-tailscale"
API_BASE="https://api.github.com/repos/${REPO_OWNER}/${REPO_NAME}"
GH_BASE="https://github.com/${REPO_OWNER}/${REPO_NAME}"

MAIN_PKG="luci-app-tailscale-lua"
I18N_PKG="luci-i18n-tailscale-lua-zh-cn"
TAILSCALE_INSTALL="/usr/libexec/tailscale-install"
WORKDIR="/tmp/ts-luci-install"

WITH_TAILSCALE=0
NO_I18N=0
PIN_VERSION=""
DL_URL=""
LOCAL_DIR=""
UNINSTALL=0
UNINSTALL_TAILSCALE=0

log()  { echo "==> $*"; }
warn() { echo "!!  $*"; }
die()  { echo "ERROR: $*" >&2; exit 1; }

usage() {
	cat <<EOF
Usage: sh install.sh [options]

  --with-tailscale         Also install/update GuNanOvO's Tailscale package
  --no-i18n                Skip the Chinese translation package
  --version <ver>          Install a specific version (e.g. 1.0.0-7)
  --url <dir>              Override the release asset download directory
  --local <dir>            Install ipk files from a local directory (offline)
  --uninstall              Uninstall the LuCI app
  --uninstall-tailscale    With --uninstall, also uninstall Tailscale
  -h, --help               Show this help
EOF
	exit 0
}

while [ $# -gt 0 ]; do
	case "$1" in
	--with-tailscale)     WITH_TAILSCALE=1; shift ;;
	--no-i18n)            NO_I18N=1; shift ;;
	--version)            PIN_VERSION="${2#v}"; shift 2 ;;
	--url)                DL_URL="$2"; shift 2 ;;
	--local)              LOCAL_DIR="$2"; shift 2 ;;
	--uninstall)          UNINSTALL=1; shift ;;
	--uninstall-tailscale) UNINSTALL_TAILSCALE=1; shift ;;
	-h|--help)            usage ;;
	*)                    die "unknown option: $1 (try --help)" ;;
	esac
done

[ "$(id -u)" = "0" ] || die "run as root"
command -v opkg >/dev/null 2>&1 || die "opkg not found"
[ -f /etc/openwrt_release ] || die "/etc/openwrt_release not found"

# json_get <json> <key> : extract the first string value for a key (jq or sed fallback)
json_get() {
	if command -v jq >/dev/null 2>&1; then
		printf '%s' "$1" | jq -r --arg k "$2" \
			'if type=="array" then .[] | select(.name==$k) | .browser_download_url // empty else .[$k] // empty end' \
			2>/dev/null | head -n 1
	else
		printf '%s' "$1" | sed -n "s/.*\"$2\"[ ]*:[ ]*\"\([^\"]*\)\".*/\1/p" | head -n 1
	fi
}

find_asset_url() {
	_json="$1"
	_name="$2"
	if command -v jq >/dev/null 2>&1; then
		printf '%s' "$_json" | jq -r --arg n "$_name" \
			'.assets[]? | select(.name==$n) | .browser_download_url' 2>/dev/null | head -n 1
	else
		printf '%s' "$_json" | grep -o "\"browser_download_url\"[ ]*:[ ]*\"[^\"]*/${_name}\"" | \
			sed -n 's/.*"browser_download_url"[ ]*:[ ]*"\([^"]*\)".*/\1/p' | head -n 1
	fi
}

do_uninstall() {
	if [ "$UNINSTALL_TAILSCALE" = "1" ]; then
		if [ -x "$TAILSCALE_INSTALL" ]; then
			log "removing Tailscale package (via $TAILSCALE_INSTALL)"
			"$TAILSCALE_INSTALL" uninstall || warn "tailscale uninstall returned $?"
		else
			warn "$TAILSCALE_INSTALL not found; removing tailscale via opkg directly"
			/etc/init.d/tailscale stop >/dev/null 2>&1
			/etc/init.d/tailscale disable >/dev/null 2>&1
			opkg remove tailscale || warn "opkg remove tailscale failed"
		fi
	fi

	log "removing the LuCI packages"
	opkg remove "$I18N_PKG" 2>/dev/null
	opkg remove "$MAIN_PKG" || warn "opkg remove $MAIN_PKG failed"
	rm -f /tmp/luci-indexcache
	rm -rf /tmp/luci-modulecache/

	if [ -f /etc/tailscale-luci.state ]; then
		log "note: firewall changes are still recorded in /etc/tailscale-luci.state"
		log "      use the Firewall tab before uninstalling to revert them, or delete the file manually"
	fi
	log "done"
	exit 0
}

if [ "$UNINSTALL" = "1" ] || [ "$UNINSTALL_TAILSCALE" = "1" ]; then
	do_uninstall
fi

# --------------------------------------------------------------------------
# obtain the ipk files
# --------------------------------------------------------------------------

rm -rf "$WORKDIR"
mkdir -p "$WORKDIR"

if [ -n "$LOCAL_DIR" ]; then
	log "using local files from $LOCAL_DIR"
	cp "$LOCAL_DIR/${MAIN_PKG}_"*.ipk "$WORKDIR/" || die "main ipk not found in $LOCAL_DIR"
	if [ "$NO_I18N" != "1" ]; then
		cp "$LOCAL_DIR/${I18N_PKG}_"*.ipk "$WORKDIR/" || warn "i18n ipk not found, skipping"
	fi
	if [ -f "$LOCAL_DIR/SHA256SUMS" ]; then
		cp "$LOCAL_DIR/SHA256SUMS" "$WORKDIR/"
	fi
else
	I18N_NAME=""
	if [ -n "$DL_URL" ] && [ -n "$PIN_VERSION" ]; then
		BASE_DIR="${DL_URL%/}"
		MAIN_NAME="${MAIN_PKG}_${PIN_VERSION}_all.ipk"
		if [ "$NO_I18N" != "1" ]; then
			I18N_NAME="${I18N_PKG}_${PIN_VERSION}_all.ipk"
		fi
		log "using direct URL $BASE_DIR for version $PIN_VERSION"
	else
		log "querying GitHub API for the ${PIN_VERSION:-latest} release"
		API_URL="${API_BASE}/releases/latest"
		[ -n "$PIN_VERSION" ] && API_URL="${API_BASE}/releases/tags/v${PIN_VERSION}"

		META="$(wget -q -O - --timeout=20 "$API_URL")" || die "cannot reach GitHub API; pass --url with --version, or use --local"
		[ -n "$META" ] || die "empty response from GitHub API"

		if [ -n "$DL_URL" ]; then
			BASE_DIR="${DL_URL%/}"
		else
			TAG="$(json_get "$META" tag_name)"
			[ -n "$TAG" ] || die "cannot parse tag_name from GitHub API response"
			BASE_DIR="${GH_BASE}/releases/download/${TAG}"
			log "release tag: $TAG"
		fi

		if [ -n "$PIN_VERSION" ]; then
			MAIN_NAME="$(find_asset_url "$META" "${MAIN_PKG}_${PIN_VERSION}_all.ipk")"
			MAIN_NAME="${MAIN_NAME:+$(basename "$MAIN_NAME")}"
			[ -n "$MAIN_NAME" ] || MAIN_NAME="${MAIN_PKG}_${PIN_VERSION}_all.ipk"
		else
			MAIN_NAME="$(printf '%s' "$META" | tr ',' '\n' | grep -o "${MAIN_PKG}_[0-9][^\"]*_all\.ipk" | head -n 1)"
		fi
		[ -n "$MAIN_NAME" ] || die "cannot find the ${MAIN_PKG} asset"

		if [ "$NO_I18N" != "1" ]; then
			if [ -n "$PIN_VERSION" ]; then
				I18N_NAME="$(find_asset_url "$META" "${I18N_PKG}_${PIN_VERSION}_all.ipk")"
				I18N_NAME="${I18N_NAME:+$(basename "$I18N_NAME")}"
				[ -n "$I18N_NAME" ] || I18N_NAME="${I18N_PKG}_${PIN_VERSION}_all.ipk"
			else
				I18N_NAME="$(printf '%s' "$META" | tr ',' '\n' | grep -o "${I18N_PKG}_[0-9][^\"]*_all\.ipk" | head -n 1)"
			fi
		fi
	fi

	log "downloading $MAIN_NAME"
	wget -q -O "$WORKDIR/$MAIN_NAME" --timeout=120 "$BASE_DIR/$MAIN_NAME" || die "download failed: $MAIN_NAME"
	if [ -n "$I18N_NAME" ]; then
		log "downloading $I18N_NAME"
		wget -q -O "$WORKDIR/$I18N_NAME" --timeout=120 "$BASE_DIR/$I18N_NAME" || die "download failed: $I18N_NAME"
	fi
	if ! wget -q -O "$WORKDIR/SHA256SUMS" --timeout=30 "$BASE_DIR/SHA256SUMS" 2>/dev/null; then
		rm -f "$WORKDIR/SHA256SUMS"
		warn "SHA256SUMS not available, skipping checksum verification"
	fi
fi

if [ -s "$WORKDIR/SHA256SUMS" ]; then
	log "verifying SHA256SUMS"
	: > "$WORKDIR/SHA256SUMS.check"
	for f in "$WORKDIR"/*.ipk; do
		[ -f "$f" ] || continue
		bn="$(basename "$f")"
		awk -v f="$bn" '$2 == f || $2 == "*" f' "$WORKDIR/SHA256SUMS" >> "$WORKDIR/SHA256SUMS.check"
	done
	if [ -s "$WORKDIR/SHA256SUMS.check" ]; then
		(cd "$WORKDIR" && sha256sum -c SHA256SUMS.check) || die "checksum verification failed"
	else
		warn "no matching entries in SHA256SUMS, skipping checksum verification"
	fi
fi

# --------------------------------------------------------------------------
# install
# --------------------------------------------------------------------------

MAIN_IPK="$(ls "$WORKDIR"/${MAIN_PKG}_*.ipk 2>/dev/null | head -n 1)"
[ -n "$MAIN_IPK" ] || die "no main ipk found"

log "installing $MAIN_IPK"
opkg install "$MAIN_IPK" || die "opkg install failed"

if [ "$NO_I18N" != "1" ]; then
	I18N_IPK="$(ls "$WORKDIR"/${I18N_PKG}_*.ipk 2>/dev/null | head -n 1)"
	if [ -n "$I18N_IPK" ]; then
		log "installing $I18N_IPK"
		opkg install "$I18N_IPK" || warn "opkg install i18n failed"
	fi
fi

rm -f /tmp/luci-indexcache
rm -rf /tmp/luci-modulecache/

if [ "$WITH_TAILSCALE" = "1" ]; then
	if [ -x "$TAILSCALE_INSTALL" ]; then
		log "installing Tailscale (GuNanOvO build)"
		"$TAILSCALE_INSTALL" install
	else
		die "$TAILSCALE_INSTALL not found"
	fi
fi

rm -rf "$WORKDIR"
log "installed. Open LuCI -> 网络 -> VPN -> Tailscale"
log "if Tailscale is not installed yet, run: sh $TAILSCALE_INSTALL install"
