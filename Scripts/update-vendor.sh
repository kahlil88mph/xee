#!/bin/sh
# Refresh the vendored copies of XADMaster and UniversalDetector from MacPaw.
#
# Usage: Scripts/update-vendor.sh [xadmaster-ref] [universal-detector-ref]
#   Refs default to the tip of each repository's default branch.
#
# Each library is exported from git (no .git directory), copied over
# Vendor/<name>, and patched so every target's minimum macOS is at least 10.13:
# Xcode 15 cannot link ARC-era Objective-C code for older targets (libarclite
# is gone), and Xee's minimum is 10.13 anyway. The upstream URL and commit are
# written to Vendor/<name>/UPSTREAM.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

vendor() {
	name=$1 url=$2 ref=$3 project=$4
	echo "==> $name ($url @ $ref)"
	git clone --quiet "$url" "$WORK/$name"
	commit=$(git -C "$WORK/$name" rev-parse "$ref^{commit}")
	mkdir -p "$WORK/export-$name"
	git -C "$WORK/$name" archive "$commit" | tar -x -C "$WORK/export-$name"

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

	cat >"$dest/UPSTREAM" <<EOF
Vendored by Scripts/update-vendor.sh. Do not edit by hand; rerun the script.
url: $url
commit: $commit
local changes: MACOSX_DEPLOYMENT_TARGET raised to 10.13 in $project
EOF
	echo "    $commit"
}

vendor XADMaster https://github.com/MacPaw/XADMaster.git "${1:-HEAD}" XADMaster.xcodeproj
vendor UniversalDetector https://github.com/MacPaw/universal-detector.git "${2:-HEAD}" UniversalDetector.xcodeproj
