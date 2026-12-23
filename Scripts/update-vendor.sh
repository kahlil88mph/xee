#!/bin/sh
# Refresh the vendored copies of third-party libraries under Vendor/.
#
# Usage: Scripts/update-vendor.sh <library> [ref]
#   library: xadmaster | universaldetector | libpng | libwebp | dav1d | libavif | sparkle
#   ref:     a commit, branch or tag; defaults to the tip of the default branch
#            for MacPaw's repositories and to the newest v1.6.* tag for libpng.
#            libwebp, dav1d, libavif and sparkle are pinned release tarballs (version and
#            SHA-256 below) and take no ref: edit the pins to update them.
#
# Tarballs are downloaded unless XEE_VENDOR_CACHE names a folder that already
# holds them; either way their SHA-256 must match the pin.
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
# - sparkle: the prebuilt framework and the tools that make update keys and
#   feeds. 2.9 is the last series that runs on macOS 10.13; 2.10 needs 12.
# - libwebp: the decoder and demuxer only (src/dec, src/demux, and the decoding
#   parts of src/dsp and src/utils). SSE2 and NEON code is used where the
#   compiler targets it; SSE4.1/AVX2 files compile to nothing without those
#   flags. MIPS files are left out.
# - dav1d: the library as portable C (no assembly: meson and nasm aren't part
#   of Xee's build). config.h and vcs_version.h, which meson would generate,
#   are written here, and each *_tmpl.c gets an 8-bit and a 16-bit wrapper in
#   bitdepth/, since meson compiles those files once per bit depth.
# - libavif: the library sources with only the dav1d decoder (codec_dav1d.c);
#   no encoder or libsharpyuv, and libavif's own trimmed libyuv (third_party/)
#   for scaling instead of the full library.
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

# fetch_tarball <url> <sha256>: put the verified tarball at $WORK/<its name>, set $tarball.
fetch_tarball() {
	url=$1 sha=$2
	tarball="$WORK/$(basename "$url")"
	if [ -n "${XEE_VENDOR_CACHE:-}" ] && [ -f "$XEE_VENDOR_CACHE/$(basename "$url")" ]; then
		cp "$XEE_VENDOR_CACHE/$(basename "$url")" "$tarball"
	else
		echo "    downloading $url"
		curl -sSfL --max-time 600 -o "$tarball" "$url"
	fi
	actual=$(shasum -a 256 "$tarball" | cut -d' ' -f1)
	if [ "$actual" != "$sha" ]; then
		echo "error: $(basename "$url") has SHA-256 $actual, expected $sha" >&2
		exit 1
	fi
	commit="release tarball $(basename "$url"), SHA-256 $sha"
}

# unpack <name>: unpack $tarball into $WORK/src-<name>, set $src to its top folder.
unpack() {
	mkdir -p "$WORK/src-$1"
	tar -xf "$tarball" -C "$WORK/src-$1"
	src=$(find "$WORK/src-$1" -mindepth 1 -maxdepth 1 -type d)
}

vendor_libwebp() {
	version=1.6.0
	url=https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-$version.tar.gz
	echo "==> libwebp $version"
	fetch_tarball "$url" e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564
	unpack libwebp

	dest="$ROOT/Vendor/libwebp"
	rm -rf "$dest"
	mkdir -p "$dest/src"
	cp "$src"/COPYING "$src"/PATENTS "$dest"/
	for dir in dec demux dsp utils webp; do
		mkdir -p "$dest/src/$dir"
		for h in "$src/src/$dir"/*.h; do [ -e "$h" ] && cp "$h" "$dest/src/$dir/"; done
	done
	cp "$src"/src/dec/*.c "$dest/src/dec/"
	cp "$src"/src/demux/anim_decode.c "$src"/src/demux/demux.c "$dest/src/demux/"
	for f in "$src"/src/dsp/*.c; do
		case $(basename "$f") in
		cost*.c | enc*.c | lossless_enc*.c | ssim*.c | *_mips*.c | *_msa.c) ;;
		*) cp "$f" "$dest/src/dsp/" ;;
		esac
	done
	for f in "$src"/src/utils/*.c; do
		case $(basename "$f") in
		bit_writer_utils.c | huffman_encode_utils.c | quant_levels_utils.c) ;;
		*) cp "$f" "$dest/src/utils/" ;;
		esac
	done
	rm -f "$dest/src/dsp/msa_macro.h" "$dest/src/dsp/mips_macro.h"

	write_upstream "$dest" "$url" "decoder and demuxer sources only (see Scripts/update-vendor.sh)"
}

vendor_dav1d() {
	version=1.5.4
	url=https://downloads.videolan.org/pub/videolan/dav1d/$version/dav1d-$version.tar.xz
	echo "==> dav1d $version"
	fetch_tarball "$url" 686616b7c69eb88d44459391ab25cac13b6647a3b288835c5784e71c1514a5c5
	unpack dav1d

	dest="$ROOT/Vendor/dav1d"
	rm -rf "$dest"
	mkdir -p "$dest/src" "$dest/include/dav1d" "$dest/include/common" "$dest/bitdepth"
	cp "$src"/COPYING "$dest"/
	cp "$src"/include/dav1d/*.h "$dest/include/dav1d/"
	cp "$src"/include/common/*.h "$dest/include/common/"
	cp "$src"/src/*.c "$src"/src/*.h "$dest/src/"

	# Each template is built once per bit depth.
	for f in "$dest"/src/*_tmpl.c; do
		name=$(basename "$f" .c)
		for depth in 8 16; do
			printf '/* Generated by Scripts/update-vendor.sh: %s.c for %s-bit samples. */\n#define BITDEPTH %s\n#include "src/%s.c"\n' \
				"$name" "$depth" "$depth" "$name" >"$dest/bitdepth/${name}_$depth.c"
		done
	done

	printf '/* auto-generated by Scripts/update-vendor.sh */\n#define DAV1D_VERSION "%s"\n' "$version" >"$dest/include/vcs_version.h"

	cat >"$dest/config.h" <<'CONFIG'
/* Written by Scripts/update-vendor.sh in place of meson's config.h:
 * portable C for every architecture, on macOS 10.13 and later. */
#define ARCH_AARCH64 0
#define ARCH_ARM 0
#define ARCH_LOONGARCH 0
#define ARCH_LOONGARCH32 0
#define ARCH_LOONGARCH64 0
#define ARCH_PPC64LE 0
#define ARCH_RISCV 0
#define ARCH_RV32 0
#define ARCH_RV64 0
#define ARCH_X86 0
#define ARCH_X86_32 0
#define ARCH_X86_64 0
#define CONFIG_8BPC 1
#define CONFIG_16BPC 1
#define CONFIG_LOG 0
#define ENDIANNESS_BIG 0
#define HAVE_ASM 0
#define HAVE_C11_GENERIC 1
#define HAVE_CLOCK_GETTIME 1
#define HAVE_DLSYM 1
#define HAVE_POSIX_MEMALIGN 1
#define HAVE_MEMALIGN 0
#define HAVE_ALIGNED_ALLOC 0 /* macOS 10.15 and later */
#define HAVE_UNISTD_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_IO_H 0
#define HAVE_PTHREAD_NP_H 0
#define HAVE_PTHREAD_GETAFFINITY_NP 0
#define HAVE_PTHREAD_SETAFFINITY_NP 0
#define HAVE_PTHREAD_SETNAME_NP 1
#define HAVE_PTHREAD_SET_NAME_NP 0
#define HAVE_GETAUXVAL 0
#define HAVE_ELF_AUX_INFO 0
#define HAVE_SIGACTION 1
#define TRIM_DSP_FUNCTIONS 0
CONFIG

	write_upstream "$dest" "$url" "library C sources only; config.h, include/vcs_version.h and bitdepth/ are generated"
}

vendor_libavif() {
	version=1.4.2
	url=https://github.com/AOMediaCodec/libavif/archive/refs/tags/v$version.tar.gz
	echo "==> libavif $version"
	fetch_tarball "$url" 2b645287340ba5a631d268b551dc2d72bd73ac33335962dd36dcdb6d8366921d
	unpack libavif

	dest="$ROOT/Vendor/libavif"
	rm -rf "$dest"
	mkdir -p "$dest/src" "$dest/include/avif"
	cp "$src"/LICENSE "$dest"/
	cp "$src"/include/avif/avif.h "$src"/include/avif/internal.h "$dest/include/avif/"
	for f in alpha avif colr colrconvert diag exif gainmap io mem obu properties rawdata read \
		reformat reformat_libsharpyuv reformat_libyuv sampletransform scale stream utils write codec_dav1d; do
		cp "$src/src/$f.c" "$dest/src/"
	done
	# The scaler libavif uses when it isn't linked against libyuv: its own trimmed copy.
	mkdir -p "$dest/third_party"
	cp -R "$src/third_party/libyuv" "$dest/third_party/"
	cp "$src/third_party/README.md" "$dest/third_party/"

	write_upstream "$dest" "$url" "library sources with the dav1d decoder only, plus its trimmed third_party/libyuv"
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

vendor_sparkle() {
	version=2.9.6
	url=https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz
	dest="$ROOT/Vendor/Sparkle"
	fetch_tarball "$url" 52bf9e88cdd972fc0c81501377a880e90d47031bd8ca5462488f843e2609e192

	src="$WORK/sparkle"
	mkdir -p "$src"
	tar -xJf "$tarball" -C "$src"
	rm -rf "$dest"
	mkdir -p "$dest/bin"
	cp -R "$src/Sparkle.framework" "$dest/"
	cp "$src/LICENSE" "$dest/"
	cp "$src/bin/generate_keys" "$src/bin/generate_appcast" "$dest/bin/"

	write_upstream "$dest" "$url" "prebuilt framework, generate_keys and generate_appcast only"
}

case "${1:-}" in
xadmaster) vendor_xcode_lib XADMaster https://github.com/MacPaw/XADMaster.git "${2:-HEAD}" XADMaster.xcodeproj ;;
universaldetector) vendor_xcode_lib UniversalDetector https://github.com/MacPaw/universal-detector.git "${2:-HEAD}" UniversalDetector.xcodeproj ;;
libpng) vendor_libpng "${2:-}" ;;
libwebp) vendor_libwebp ;;
dav1d) vendor_dav1d ;;
libavif) vendor_libavif ;;
sparkle) vendor_sparkle ;;
*)
	echo "usage: $0 xadmaster|universaldetector|libpng|libwebp|dav1d|libavif|sparkle [ref]" >&2
	exit 2
	;;
esac
