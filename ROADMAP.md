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

## Before any public release

- **Name: Cii.** MacPaw sells "Xee³", so the continuation needs its own name. A quick search in
  December 2026 found insurance and business apps called CII, and a company named CII Technology
  Solutions that appears to make image editing software. The trademark registers still need a
  proper search before a public release.
- **Bundle ID: still to choose.** It is still Xee's. Both are set in `Config/App.xcconfig`;
  `Scripts/release.sh` refuses to make a public build until the identifier changes.
- **License: found.** The author released Xee 2 into the public domain (its About box says so, and
  the Google Code archive lists it as BSD). XADMaster and UniversalDetector are LGPL 2.1, so the
  source has to be published along with the app.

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
  subprojects of `Xee.xcodeproj`. To update: `Scripts/update-vendor.sh xadmaster|universaldetector [ref]`.
  - MacPaw's XADMaster parses `.tar.gz`/`.tar.bz2`/`.tar.xz` as a compressor holding one `.tar`;
    `XeeArchiveSource` now opens that inner tar as a sub-archive.
  - Fixed a crash when pasting a PICT image (`+multiHandleWithHandles:` no longer exists).
- [x] Visual check of the common formats (JPEG, PNG, TIFF, HEIC, GIF).
- [ ] A 10.13 test target: a VM, or an old Mac.

### M1: Fold in the unmerged branches (done)
- [x] `full64Bit`: ported file by file rather than merged (branch `m1-full64bit`). Took its ARC
  migration (16 files, built with `-fobjc-arc -fobjc-arc-exceptions`) and 64-bit/modernization
  fixes. Kept ours where it had worked around problems we've since solved: its `XeeImage`/`CSCoroutine`
  (it compiled coroutines out and loaded synchronously), its PDF sources and XADMaster build, and
  its nib loading (its `instantiateWithOwner:topLevelObjects:nil` let windows be freed while in use).
  Skipped its Swift reimplementations, which would require bundling the Swift runtime on 10.13.
  - Picked up a real fix: Packbits-compressed PSD files crashed with MacPaw's XADMaster (verified
    before and after).
- [x] `aniPNGs`: not ported as-is (its APNG code only detected animation). Instead the bundled
  libpng went from **1.2.56 (2015) to 1.6.59**, vendored by `Scripts/update-vendor.sh libpng`
  (ARM NEON paths included). `XeeTests/XeePNGLoaderTests.m` decodes generated PNGs of every color
  type, bit depth, transparency and interlace mode with Xee and with ImageIO and compares the
  pixels. Animated PNG playback belongs in M3 via ImageIO.
- [x] `dieFSRef`: a single first step; FSRef removal is redone fresh in M2.
- [x] `noCSCoroutine`: superseded by the thread-based `CSCoroutine` (M0).

### M2: Remove dead and fragile APIs (done)
Branches `m2-legacy-apis` and `m2-arc`. Compiler warnings in Xee's own code went from 91 to 19.
- [x] QuickTime loader and PICT clipboard export removed (already compiled out of 64-bit builds).
- [x] Carbon calls replaced: presentation options for full screen, an IOKit user-activity
  assertion during slideshows, `NSEvent` for modifier keys and trackpad scroll detection,
  `mach_timebase_info` for timing. Only `CSKeyboardShortcuts` still uses Carbon, for keyboard
  layouts (TIS), which have no Cocoa replacement.
- [x] `XeeFSRef` rebuilt on NSURL file reference URLs (same interface; still follows renamed and
  moved files). Fixed on the way: files with a Finder type code and no extension were never
  recognized.
- [x] Deprecated AppKit/Foundation calls replaced: 10.12 constant names, Trash via
  `NSFileManager`, sheets via `NSWindow`, nib loading via `instantiateWithOwner:topLevelObjects:`
  (through a helper that keeps the old ownership), GLU calls via core OpenGL.
- [x] Fixed a bug inherited from the base code: background colors are stored as keyed archives but
  were read with the old unarchiver, so windows drew black instead of gray and the Preferences
  color wells showed black. Colors saved by older versions are converted at launch.
- [x] Clipboard paste also accepts PNG (screenshots and browsers often provide only PNG and TIFF).
- [x] Tests: `XeeAppIntegrationTests` (runs inside the app: full screen, slideshow, Trash, paste,
  sheets, Preferences, encrypted archives), `XeeFSRefTests`, `XeePNGLoaderTests`. 24 tests.
- Moved to M4, since they are UI work and still function on current macOS: `NSDrawer` (the
  file/destination drawer) and the old `dragImage:` drag calls.
- Left as is: Launch Services calls whose replacements need macOS 11/12; OpenGL renderer (works
  on 10.13–15; later move to Core Animation or Metal).
- [x] ARC everywhere (`CLANG_ENABLE_OBJC_ARC` for the target, with `-fobjc-arc-exceptions` because
  loaders use exceptions for control flow). Only `CSCoroutine.m` stays manual (`-fno-objc-arc`):
  it hands retained objects and semaphores between threads with hand-managed lifetimes.
  - Converted with clang's ARC migrator, then reviewed by hand for references the old code
    deliberately didn't retain. Back-references (panel and toolbar targets, tool views, the
    Photoshop parser's parent) are now weak or unsafe_unretained, so they don't form cycles.
  - A browser window's controller owns its nib's top-level objects (itself included) until
    the window closes, replacing the old self-retain/self-release.
  - Fixed on the way: JPEG images leaked one reference each, the collision panel read 4 bytes
    as an 8-byte return code, and the data provider behind tile images kept its image in a
    C struct.
  - `XeeAppIntegrationTests/testClosedWindowsAreFreed` checks that closing a window frees its
    controller, window and image. The suite also passes with `NSZombieEnabled` and
    `MallocScribble`.
- Hardened runtime, signing and notarization are covered in M7.

### M3: Modern formats (3.x-style) (done, except JPEG XL before macOS 14)
Branch `m3-formats`.
- [x] ImageIO is the fallback for everything the OS decodes: HEIC/HEIF, camera RAW (CR3, ARW,
  RW2 and the rest), WebP (macOS 11+), AVIF (macOS 13+), JPEG XL (macOS 14+), EXR, DDS and more.
  - Fixed a regression from the fork: ImageIO formats were listed by type identifier only, so
    folders and archives (which match by extension) skipped TIFF, BMP, HEIC, RAW and the like.
    They are now listed by identifier, extension and HFS type code.
  - Info.plist declares HEIF, WebP, AVIF, JPEG XL and camera RAW, with imported type
    declarations for systems that predate them.
- [x] Animation through ImageIO: APNG, HEIC sequences, and animated WebP and AVIF where the OS
  decodes them. Frames are decoded as they play, not all held in memory; the file's loop count
  is honoured. The libpng loader passes APNGs (an `acTL` chunk) on to ImageIO.
- [x] Bundled decoders where the OS is too old: WebP before macOS 11 (libwebp 1.6.0) and AVIF
  before 13 (libavif 1.4.2 with dav1d 1.5.4), vendored by `Scripts/update-vendor.sh` from release
  tarballs pinned by SHA-256, each built as its own static library. They step aside wherever
  ImageIO reads the format; the hidden default `XeePreferBundledDecoders` makes them take it
  anyway, for testing.
  - dav1d is built as portable C, without its assembly (meson and nasm aren't part of the
    build), which is slower but fine for still images and only used on older systems.
  - Animated WebP and AVIF sequences play through the same `XeeAnimatedImage` base as ImageIO
    animations. AVIF rotation (`irot`/`imir`), ICC profiles and P3/BT.2020 primaries are
    honoured; AVIFs deeper than 8 bits are shown at 8.
  - Tests decode samples from libwebp and libavif (and three made with libwebp's encoder,
    in `XeeTests/Fixtures`) and compare every frame with ImageIO's decode.
- [ ] JPEG XL before macOS 14: left to ImageIO for now. libjxl is a large C++ library with
  several dependencies of its own.
- [x] Xee's own loaders stay first for formats ImageIO lacks (ILBM, PCX, Maya IFF, PSD edge
  cases, ...) and for GIF, whose loader already animates.

### M4: Browsing and UI (done, except Retina icon artwork)
Branch `m4-browsing`.
- [x] The destination drawer is now a sidebar in a split view beside the image. Opening it widens
  the window so the image keeps its size; its width is remembered.
- [x] Dragging in the destination list and the shortcut editor uses
  `beginDraggingSessionWithItems:`, reverse-DNS pasteboard types, and file URLs instead of
  `NSFilenamesPboardType`.
  - Fixed: the saved destination list loaded in reverse order on every launch, and several
    folders dropped at once were reversed.
- [x] Native full screen: the browser window itself goes full screen (its own space, toolbar and
  menu bar hidden until needed) instead of moving the image view into a borderless window.
  Sheets, the sidebar and copy/move work there; the info panel can float over it.
- [x] Dark mode: the status bar, info panel section headers, destination shortcuts and drop
  marks get dark variants (`effectiveAppearance`, guarded for 10.14).
- [ ] Retina artwork: toolbar and status bar images have @2x versions, but the app and document
  icons stop at 128 pixels in the original artwork. New icons are listed under M7.
- [x] Thumbnail strip (View > Show Thumbnails, Command-T) along the bottom of the window, made in
  the background with ImageIO and cached; archive pages are extracted for it in the background.
- [x] Sort Order gains By Kind and Reversed.
- [x] Faster folder reading: entries keep the name they were listed under. Opening 5,000 files
  went from 0.35 s to 0.08 s, sorting them by name from 0.12 s to 0.005 s (Debug build).
- [x] Archives: XADMaster is MacPaw's current version (RAR5, 7-Zip and the rest, from M1).
  Comic-book `.cb7` and `.cbt` are now declared document types alongside `.cbz` and `.cbr`.
  Not tested here with real RAR5 or 7-Zip files: this Mac has no tools to make them.
- [x] Fixed a crash: a folder source outliving its window messaged the freed controller when the
  folder changed (seen in three test runs that xcodebuild still reported as passing).

### M5: File management (done)
Branch `m5-files`.
- [x] Undo and redo for Move to Trash, Move, Copy and Rename, in their own history that lasts
  while browsing (rotations and crops of the shown image still undo first). Undoing shows the
  restored image again. A file that a move or copy replaces goes to the Trash instead of being
  deleted, and undo brings it back.
- [x] Rename All Files (Shift-Command-Return): every image in the window, in the order shown,
  from a pattern (`#` a number, `###` padded to 001, `*` the old name), with a preview. It
  refuses names that repeat or clash with other files before renaming anything, can swap names
  among the files, puts everything back if a rename fails, and undoes as one action.
- [x] Open With (was Open in Editor) lists every app that views or edits the file, once each
  and by name, plus Other... for any app. The default editor (Command-E) stays.
- [x] Destination list: destinations follow their folders when renamed or moved (by bookmark,
  also while Xee isn't running; saved beside the path list so older versions still read it),
  missing folders are dimmed, the Delete key removes one, and the context menu can add several.
  Shortcuts stay with list positions, as in 2.x: the first ten rows have Command-1 to 0.
- [x] Reveal in Finder was already there.
- [x] Fixed: changing only the case of a file's name dropped it from the window; the background
  loader crashed the app when the next image's file vanished just before it was opened.
- Translations: Open With is translated; the other new menu items and sheet text are English.

### M6: Editing basics (done)
Branch `m6-editing`.
- [x] Lossless JPEG rotate, flip and crop (2.x's `XeeJPEGLosslessSaving`) now saves safely: the
  result goes to a temporary file, is checked to decode at the expected size, and only then
  replaces the original's contents in place, so the file keeps its identity, permissions and
  dates, and its old bytes go back if that write fails. 2.x wrote over the file while making
  it. XMP orientation is reset along with EXIF's.
- [x] Turns and flips of PNG, TIFF, HEIC and Photoshop files save losslessly too, as a new
  orientation tag written by ImageIO (no re-encoding). Offered only while Xee honours
  orientations; not for cropped images or multi-image files. GIF, BMP and JPEG 2000 can't.
- [x] Auto-rotate by EXIF orientation is on by default (2.x defaulted to off; an explicit
  choice in Preferences is kept). A photo shown as its orientation says isn't "changed".
- [x] Info panel for ImageIO formats (HEIC, RAW, WebP, AVIF, ...): readable section and field
  names, exposure as 1/250 s, aperture as f/2.8, a Location section (degrees, signed
  coordinates for pasting into a map, altitude), maker notes, IPTC, and the file's own XMP.
  JPEGs keep their 2.x EXIF, IPTC and XMP sections and gain the Location section.
- [x] Fixed a crash opening the info panel: a section builder read past the end of its
  argument list, which ARC (M2) turned into a retain of garbage.
- Not done: editing metadata, or lossless crops for formats other than JPEG.

### M7: Distribution (tooling done, not released)
Branch `m7-distribution`.
- [x] No Apple Developer membership, so releases are signed ad hoc and not notarized; people
  approve the app by hand once (README). `Scripts/release.sh` builds, checks (both processors,
  minimum macOS of every binary, signature, licenses) and packages into `dist/`.
- [x] Name, identifier, version, update feed and web addresses are in `Config/App.xcconfig`. Menus
  and Preferences take the name at launch, so the translations needn't change.
- [x] Sparkle 2.9.6, the last series for macOS 10.13 (2.10 needs 12). Off until a feed address
  and key are set. Tried with a local feed: a good update installs, an altered one is refused.
- [x] Full license texts in the app (Help > Acknowledgements), built by
  `Scripts/make-acknowledgements.sh`.
- [x] Icons redrawn from shapes by `Scripts/draw-icons.sh`: the app's up to 1024 pixels,
  documents' up to 512, after the originals in `Artwork/`. Document icons are `.icns` files
  again; since they moved to the asset catalog Finder had no file to find.
- [x] Help menu links to the old forum, bug tracker and home page (now MacPaw's) removed or
  hidden until new addresses are set.
- [ ] Try a release on macOS 10.13, on an Intel Mac with a current macOS, and on Apple Silicon.
  Only run on an Intel Mac with macOS 13 so far.
- [ ] Choose the name, then publish the source and the first release.

### M8: Appearance (done)
Branch `m8-appearance`.
- [x] Dark Mode: toolbar icons and the status bar's symbols are templates that macOS tints, status
  bar text uses the system text color (it was always black), and shortcut keys in Preferences are
  drawn for the current mode. They change when the mode does. Colors chosen in Preferences for
  the window background stay as chosen.
- [x] New app icon, a purple C around a green cat's eye, also in the corner of document icons in place of
  Xee's X. Drawn by `Scripts/draw-icons.sh`.
- [ ] Separate dark and tinted app icons for macOS 26: needs Xcode 26's Icon Composer.
