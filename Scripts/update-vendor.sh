#!/bin/sh
# Refresh the vendored copies of third-party libraries under Vendor/.
#
# Usage: Scripts/update-vendor.sh <library> [ref]
#   library: xadmaster | universaldetector | libpng
#   ref:     a commit, branch or tag; defaults to the tip of the default branch
#            for MacPaw's repositories and to the newest v1.6.* tag for libpng.
#
# Each library is exported from git (no .git directory) and copied over
# Vendor/<name>. The upstream URL and commit are written to
# Vendor/<name>/UPSTREAM, together with any local changes:
#
# - XADMaster, UniversalDetector: every target's minimum macOS is raised to at
#   least 10.13. Xcode 15 cannot link ARC-era Objective-C code for older targets
#   (libarclite is gone), and Xee's minimum is 10.13 anyway.
# - libpng: only the library sources and headers are copied (no build system,
#   tests or tools), plus scripts/pnglibconf.h.prebuilt as pnglibconf.h. The
#   arm/ and intel/ files are included; they compile to nothing unless that
#   architecture's optimizations are enabled.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# export_repo <name> <url> <ref>: export <ref> into $WORK/export-<name>, set $commit.
export_repo() {
	name=$1 url=$2 ref=$3
	echo "==> $name ($url @ $ref)"
	git clone --quiet "$url" "$WORK/$name"
	commit=$(git -C "$WORK/$name" rev-parse "$ref^{commit}")
	mkdir -p "$WORK/export-$name"
	git -C "$WORK/$name" archive "$commit" | tar -x -C "$WORK/export-$name"
}

write_upstream() {
	dest=$1 url=$2 changes=$3
	cat >"$dest/UPSTREAM" <<EOF
Vendored by Scripts/update-vendor.sh. Do not edit by hand; rerun the script.
url: $url
commit: $commit
local changes: $changes
EOF
	echo "    $commit"
}

vendor_xcode_lib() {
	name=$1 url=$2 ref=$3 project=$4
	export_repo "$name" "$url" "$ref"

	dest="$ROOT/Vendor/$name"
	rm -rf "$dest"
	mv "$WORK/export-$name" "$dest"

	# Raise every MACOSX_DEPLOYMENT_TARGET below 10.13 to 10.13.
	pbx="$dest/$project/project.pbxproj"
	sed -E -i '' \
		-e 's/(MACOSX_DEPLOYMENT_TARGET = )10\.([0-9]|1[0-2]);/\110.13;/' \
		"$pbx"
	if grep -E 'MACOSX_DEPLOYMENT_TARGET = 10\.([0-9]|1[0-2]);' "$pbx" >/dev/null; then
		echo "error: $pbx still has a deployment target below 10.13" >&2
		exit 1
	fi

	write_upstream "$dest" "$url" "MACOSX_DEPLOYMENT_TARGET raised to 10.13 in $project"
}

vendor_libpng() {
	url=https://github.com/pnggroup/libpng.git
	ref=${1:-}
	if [ -z "$ref" ]; then
		ref=$(git ls-remote --tags --refs "$url" 'v1.6.*' | sed 's#.*refs/tags/##' | sort -t. -k3,3n | tail -1)
	fi
	export_repo libpng "$url" "$ref"
	src="$WORK/export-libpng"

	dest="$ROOT/Vendor/libpng"
	rm -rf "$dest"
	mkdir -p "$dest/arm" "$dest/intel"
	cp "$src"/png.c "$src"/png*.c "$src"/png.h "$src"/pngconf.h "$src"/pngdebug.h \
		"$src"/pnginfo.h "$src"/pngpriv.h "$src"/pngstruct.h "$src"/LICENSE "$dest"/
	rm -f "$dest/pngtest.c"
	cp "$src"/scripts/pnglibconf.h.prebuilt "$dest/pnglibconf.h"
	cp "$src"/arm/*.c "$dest/arm/"
	cp "$src"/intel/*.c "$dest/intel/"

	write_upstream "$dest" "$url ($ref)" "library sources only; pnglibconf.h is scripts/pnglibconf.h.prebuilt"
}

case "${1:-}" in
xadmaster) vendor_xcode_lib XADMaster https://github.com/MacPaw/XADMaster.git "${2:-HEAD}" XADMaster.xcodeproj ;;
universaldetector) vendor_xcode_lib UniversalDetector https://github.com/MacPaw/universal-detector.git "${2:-HEAD}" UniversalDetector.xcodeproj ;;
libpng) vendor_libpng "${2:-}" ;;
*)
	echo "usage: $0 xadmaster|universaldetector|libpng [ref]" >&2
	exit 2
	;;
esac
