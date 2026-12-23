#!/bin/sh
# Build, check and package a release into dist/.
#
# Usage: Scripts/release.sh [--test]
#   --test  package even though the app still has Xee's name and identifier, or the
#           working copy has uncommitted changes. Don't publish such a build.
#
# The result is signed "ad hoc", without an Apple Developer ID, and so isn't notarized:
# people approve it by hand the first time they open it (see README.md).
#
# When Config/App.xcconfig has an update feed and key, this also writes dist/appcast.xml,
# signed with the private key that Vendor/Sparkle/bin/generate_keys put in your keychain.
# Upload the zip and appcast.xml to the folder the feed address points to.
#
# Set XEE_BUILD_DIR to keep build products between runs.
set -eu
cd "$(dirname "$0")/.."

fail() { echo "error: $*" >&2; exit 1; }
test=
case "${1:-}" in
--test) test=1 ;;
"") ;;
*) sed -n '4,6s/^# \{0,1\}//p' "$0" >&2; exit 2 ;;
esac

if [ -n "${XEE_BUILD_DIR:-}" ]; then build=$XEE_BUILD_DIR; mkdir -p "$build"; else build=$(mktemp -d); trap 'rm -rf "$build"' EXIT; fi

if [ -z "$test" ]; then
	[ -z "$(git status --porcelain)" ] || fail "uncommitted changes (use --test for a trial build)"
	if grep -qE '^APP_NAME *= *Xee *$|^APP_BUNDLE_ID *= *cx\.c3\.xee *$' Config/App.xcconfig; then
		fail "choose your own APP_NAME and APP_BUNDLE_ID in Config/App.xcconfig first (or use --test)"
	fi
fi

echo "==> Building"
xcodebuild -scheme Xee -configuration Release -derivedDataPath "$build" \
	ARCHS="x86_64 arm64" ONLY_ACTIVE_ARCH=NO build >"$build/build.log" 2>&1 ||
	{ grep -E "error:" "$build/build.log" >&2; cp "$build/build.log" "${TMPDIR:-/tmp}/xee-release.log"; fail "build failed; log: ${TMPDIR:-/tmp}/xee-release.log"; }

app=$(find "$build/Build/Products/Release" -maxdepth 1 -name "*.app")
[ "$(printf '%s\n' "$app" | wc -l)" -eq 1 ] || fail "more than one app in $build; empty it first"
info() { plutil -extract "$1" raw -o - "$app/Contents/Info.plist"; }
name=$(info CFBundleName) version=$(info CFBundleShortVersionString) minimum=$(info LSMinimumSystemVersion)

echo "==> Checking $name $version"
codesign --verify --deep --strict "$app" || fail "the signature is broken"
[ -f "$app/Contents/Resources/Acknowledgements.txt" ] || fail "the license texts are missing"
find "$app" -type f -perm +111 | while read -r file; do
	file -b "$file" | grep -q "Mach-O" || continue
	short=${file#"$app"/Contents/}
	for arch in x86_64 arm64; do
		lipo "$file" -verify_arch $arch || fail "$short lacks $arch"
	done
	needs=$(otool -arch x86_64 -l "$file" | awk '/LC_VERSION_MIN_MACOSX/ { v = "version" } /LC_BUILD_VERSION/ { v = "minos" } v && $1 == v { print $2; exit }')
	[ "$(printf '%s\n%s\n' "$needs" "$minimum" | sort -V | tail -1)" = "$minimum" ] || fail "$short needs macOS $needs, the app promises $minimum"
	echo "    $short: Intel and Apple Silicon, macOS $needs"
done

mkdir -p dist
zip="dist/$(printf '%s' "$name" | tr ' ' '-')-$version.zip"
rm -f "$zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
(cd dist && shasum -a 256 "$(basename "$zip")" >"$(basename "$zip").sha256")
echo "==> $zip ($(du -h "$zip" | cut -f1 | tr -d ' ')), SHA-256 $(cut -d' ' -f1 "$zip.sha256")"

feed=$(info SUFeedURL) key=$(info SUPublicEDKey)
if [ -n "$feed" ] && [ -n "$key" ]; then
	Vendor/Sparkle/bin/generate_appcast --download-url-prefix "${feed%/*}/" -o dist/appcast.xml dist
	grep -q "sparkle:edSignature" dist/appcast.xml || fail "the update isn't signed; is the private key in your keychain?"
	echo "==> dist/appcast.xml for $feed"
else
	echo "    No update feed: this build won't look for updates."
fi
