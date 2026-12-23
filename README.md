Cee
===

An image viewer for macOS, continuing the public domain Xee 2 by Dag Ågren. It runs on
macOS 10.13 and later, on Intel and Apple Silicon. [ROADMAP.md](ROADMAP.md) has the plan
and what has been done.

Cee is a working name. The project isn't connected with MacPaw's Xee³.

Installing
----------

Unzip the download and move the app to Applications. It isn't registered with Apple, so
macOS blocks it the first time:

- **macOS 15 and later:** open it once and close the warning. Then go to System Settings >
  Privacy & Security, scroll down, and click Open Anyway.
- **macOS 10.13 to 14:** Control-click the app, choose Open, then click Open again.

To check a download, compare `shasum -a 256 <file>.zip` with the published value.

Building
--------

Needs Xcode 15 or later. Open `Xee.xcodeproj` and build the Xee scheme. All libraries are
included under `Vendor`; `Scripts/update-vendor.sh` refreshes them.

Releasing
---------

1. Set the name, bundle identifier, version and build number in `Config/App.xcconfig`.
   Use your own name and identifier, and raise the build number every time.
2. If a library changed, run `Scripts/make-acknowledgements.sh`.
3. Commit, then run `Scripts/release.sh`. It builds, checks and packages the app in `dist`.
4. Publish the source along with the app: two of the libraries are under the LGPL.

For automatic updates, once:

1. Run `Vendor/Sparkle/bin/generate_keys`. It puts a private key in your keychain and
   prints the public one. Back the private key up (`generate_keys -x <file>`): without it,
   existing users can't be updated.
2. Put the public key and the address of the future `appcast.xml` in `Config/App.xcconfig`.

After that, `release.sh` also writes `dist/appcast.xml`. Upload it with the zip.

License
-------

Xee 2 was released into the public domain by its author. The libraries have their own
licenses, collected in [Acknowledgements.txt](Resources/Acknowledgements.txt).
