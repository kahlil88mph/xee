# Xee continuation: roadmap

Goal: continue the open-source Xee 2.2 codebase, add features in the spirit of Xee 3.x
(written from scratch; the 3.x code is closed), and keep running on **macOS 10.13 High Sierra**
as the minimum, as a universal (x86_64 + arm64) app.

## Starting point

Base: [MaddTheSane/xee-1](https://github.com/MaddTheSane/xee-1), branch `madds`, checked out here as `main`.

| Fork | Last commit | Commits | Notes |
|---|---|---|---|
| MaddTheSane/xee-1 `madds` | 2022-01 | 101 | Already 64-bit, deployment target 10.13, xibs, XCTest bundle, PDF via XADMaster |
| MaddTheSane `full64Bit` | 2018-04 | +55 | Builds XADMaster/UniversalDetector from source, large ARC migration, auto-layout xibs |
| MaddTheSane `aniPNGs` | 2018-04 | +11 | libpng 1.6.34 + APNG patch, animated PNG support |
| MaddTheSane `dieFSRef` / `noCSCoroutine` | 2017–18 | +1 / +3 | Early work removing FSRef and CSCoroutine |
| vit9696/xee | 2016-06 | 24 | Upstream of the MaddTheSane fork |
| CocoaBob/xee | 2014-04 | 22 | Original 2.2 + retina fixes |

Remotes: `maddthesane`, `vit9696`, `cocoabob`.

## Open questions before any public release

- **Name and bundle ID.** MacPaw sells "Xee³", so the continuation needs its own name and bundle
  identifier. That keeps it from clashing with the Xee³ app installed here, including its preferences.
- **License.** The repo has no LICENSE file. Confirm the license of the original Xee 2.x sources
  before distributing. XADMaster and UniversalDetector are LGPL; the vendored libjpeg, libpng,
  giflib and exiftags each have their own licenses.

## Milestones

### M0: Toolchain and first build (in progress)
- [x] Xcode 15.2 (currently at `~/Downloads/Xcode.app`; build with `DEVELOPER_DIR` pointing there,
  or move it to /Applications and run `xcode-select -s`).
- [x] `main` builds as-is in Debug and as a universal (x86_64 + arm64) Release; minimum OS 10.13.
- [x] **Fixed: every image load crashed.** `CSCoroutine` only had i386/PPC stack switching; on 64-bit
  it jumped to address 0. Rewrote it with one thread per coroutine and a strict semaphore hand-off,
  so the 12 loaders using it are unchanged. Stress-tested: opening many large images quickly,
  including cancelled loads, with no crashes and no leaked threads or images.
- [x] Build XADMaster and UniversalDetector from source instead of shipping prebuilt binaries. They are
  now MacPaw's maintained versions (XADMaster gets regular fixes, including security fixes), vendored
  under `Vendor/` by `Scripts/update-vendor.sh`, which records the upstream commit in each `UPSTREAM`
  file and raises their minimum macOS to 10.13 (needed to link with Xcode 15). Xcode builds them as
  subprojects of `Xee.xcodeproj`. To update: `Scripts/update-vendor.sh [xad-ref] [detector-ref]`.
  - MacPaw's XADMaster parses `.tar.gz`/`.tar.bz2`/`.tar.xz` as a compressor holding one `.tar`;
    `XeeArchiveSource` now opens that inner tar as a sub-archive.
  - Fixed a crash when pasting a PICT image (`+multiHandleWithHandles:` no longer exists).
- [x] Visual check of the common formats (JPEG, PNG, TIFF, HEIC, GIF).
- [ ] A 10.13 test target: a VM, or an old Mac.

### M1: Fold in the unmerged branches
- Merge `full64Bit`. A test merge conflicts in `project.pbxproj`, most xibs and the PDF sources,
  so it is best resolved in Xcode.
- Merge `aniPNGs`, `dieFSRef` and `noCSCoroutine` where they still apply.

### M2: Remove dead and fragile APIs
- QuickTime loader (`XeeQuicktimeLoader`): QuickTime is gone from the 64-bit SDK. Drop it and use ImageIO.
- ~~`CSCoroutine`~~: done in M0 (thread-based). Longer term, loaders could move to plain GCD.
- `XeeFSRef` and Carbon file APIs: switch to NSURL.
- Carbon event and hotkey code: switch to Cocoa equivalents.
- OpenGL renderer: deprecated in 10.14 but still works on 10.13–15. Keep it for now; later move to Core Animation or Metal.
- Finish ARC migration, then turn on hardened runtime, signing and notarization.

### M3: Modern formats (3.x-style)
- Generic ImageIO loader as the fallback: HEIC/HEIF (10.13+), RAW (via ImageIO/Core Image), plus everything else the OS decodes.
- Bundled decoders where the OS is too old: WebP (ImageIO only has it from macOS 11), AVIF, maybe JPEG XL.
- Keep Xee's own loaders for formats ImageIO lacks (ILBM, PCX, Maya IFF, PSD edge cases, etc.).
- Animation: GIF, APNG, animated WebP.

### M4: Browsing and UI
- Native full screen, dark mode (`NSAppearance`, 10.14+, guarded), retina assets throughout.
- Thumbnail strip or grid browser; sort options; faster folder and archive scanning.
- Better archive browsing on current XADMaster (RAR5, 7z, etc.).

### M5: File management
- Extend 2.x's move/copy destinations: editable destination list, per-destination shortcuts, undo.
- Rename (including batch), trash with undo, reveal in Finder, open-with.

### M6: Editing basics
- Lossless JPEG rotate, flip and crop (2.x has `XeeJPEGLosslessSaving`; modernize and extend).
- Metadata panel driven by ImageIO properties (EXIF/IPTC/XMP/GPS) alongside the existing parsers.
- Auto-rotate by EXIF orientation.

### M7: Distribution
- Developer ID signing and notarization; Sparkle 2 for updates (supports 10.13).
- Release builds tested on 10.13, an Intel Mac on a current macOS, and Apple Silicon.
