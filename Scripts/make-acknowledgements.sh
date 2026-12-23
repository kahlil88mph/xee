#!/bin/sh
# Rebuild Resources/Acknowledgements.txt, the license texts shipped in the app.
# Run it after adding or updating a library under Vendor/.
#
# Texts come from the vendored copies, or from Licenses/ for libraries whose
# vendored copy lacks one.
set -eu
cd "$(dirname "$0")/.."
out=Resources/Acknowledgements.txt

section() { printf '\n\n%s\n%s\n\n' "$1" "$(echo "$1" | sed 's/./=/g')"; }
# The first comment in a source file, without its comment marks.
notice() {
	awk '/^[ \t]*\/\*/ { on = 1 }
		on { line = $0; done = (line ~ /\*\//)
			sub(/^[ \t]*\/\*+/, "", line); sub(/\*\/.*$/, "", line); sub(/^ \* ?/, "", line)
			print line; if (done) exit }' "$1"
}

{
	cat <<'INTRO'
This program is based on Xee 2, written in 2005-2010 by Dag Ågren and released into the
public domain, with later work by CocoaBob, vit9696, MaddTheSane and others.

It includes the libraries below. This software is based in part on the work of the
Independent JPEG Group.

XADMaster and UniversalDetector are used under the GNU Lesser General Public License 2.1.
They are separate frameworks inside the application (Contents/Frameworks) and can be
replaced with your own builds. Their source is in the application's source repository,
under Vendor, and at https://github.com/MacPaw/XADMaster and
https://github.com/MacPaw/universal-detector.
INTRO
	section "XADMaster"; cat Vendor/XADMaster/LICENSE
	section "UniversalDetector"; cat Vendor/UniversalDetector/LICENSE
	section "WavPack (part of XADMaster)"; cat Licenses/WavPack.txt
	section "AES by Brian Gladman (part of XADMaster)"; notice Vendor/XADMaster/Crypto/aescrypt.c
	section "HMAC and SHA by Aaron D. Gifford (part of XADMaster)"; notice Vendor/XADMaster/Crypto/hmac_sha1.c
	section "libjpeg"; cat Licenses/libjpeg.txt
	section "libpng"; cat Vendor/libpng/LICENSE
	section "libungif"; cat Licenses/libungif.txt
	section "exiftags"; notice Vendor/exiftags/exif.c
	section "libwebp"; cat Vendor/libwebp/COPYING; printf '\n'; cat Vendor/libwebp/PATENTS
	section "libavif, with libyuv"; cat Vendor/libavif/LICENSE
	section "dav1d"; cat Vendor/dav1d/COPYING
	section "Sparkle"; cat Vendor/Sparkle/LICENSE
	section "KFTypeSelectTableView"; sed -n '/Copyright (c)/,/^[^\/]/p' "External Sources/KFTypeSelectTableView.h" | sed -n 's|^// \{0,2\}||p'
} >"$out"

# Every vendored library must have a section.
for lib in Vendor/*/; do
	name=$(basename "$lib")
	grep -q "^$name" "$out" || { echo "error: no section for $name" >&2; exit 1; }
done
echo "$out: $(wc -l <"$out") lines"
