# Clean Compress

A minimal macOS app that adds **Clean Compress** to Finder's right-click menu.
It works like the built-in *Compress*, but strips macOS junk files out of the
archive.

## What it does

- Right-click any file, folder, or multi-selection in Finder → **Clean Compress**
- Creates a standard `.zip` next to the original (originals are never modified):
  - Single item → `<name>.zip` (e.g. `Photos.zip`)
  - Multiple items → one combined `Archive.zip` in the shared parent folder
  - Existing archives are never overwritten — `name 2.zip`, `name 3.zip`, …
- Excludes Mac junk at any depth, by default:
  `.DS_Store`, `._*` (AppleDouble files), `__MACOSX`, `.Spotlight-V100`,
  `.Trashes`, `.fseventsd`, `Thumbs.db`, `.localized`
- Add your own patterns, or toggle/delete the defaults, in the app's settings
  window (open `CleanCompress.app`, or click its Dock icon while it runs).

## Requirements

- macOS 14 or later. The supplied shell build targets Apple silicon (ARM64).
- Building requires Swift 6 and the macOS 26 SDK or later for the optional glass controls.
- The app uses the system ZIP utility. No third-party packages are required.

## Install

1. Build the app (see below) or use a prebuilt `CleanCompress.app`.
2. Copy `CleanCompress.app` to `/Applications` (or `~/Applications`).
3. Open the app and choose **Enable Finder menu…**. In System Settings,
   enable **Clean Compress** under Finder extensions. Return to the app
   to check that it shows **Finder menu enabled**.
4. Right-click a selection in Finder and choose **Clean Compress**. Finder
   controls placement. Where the extension is unavailable, including some
   cloud folders, use **Services → Clean Compress**.

The extension adds one command for selected items. It adds no toolbar button,
sidebar item or badges. Disable it in System Settings to use only the Service.
Both routes launch the app on demand.

The bundle ID is `im.pike.cleancompress`. When upgrading from an earlier build,
replace the old app and launch the new copy once. The settings path is unchanged.
macOS may ask for notification permission again.

If the fallback Service doesn't appear, log out and back in once (macOS caches the
Services registry), or re-register manually:

```
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/CleanCompress.app
```

## Build

- **Xcode**: open `CleanCompress.xcodeproj` and press ⌘B, or run:
  `xcodebuild -project CleanCompress.xcodeproj -target CleanCompress -configuration Release build`
  (output: `build/Release/CleanCompress.app`)
- **Without the Xcode project**: `bash build.sh` (compiles with `swiftc`
  directly; output: `./CleanCompress.app`)

The app is signed ad-hoc ("Sign to Run Locally") — fine for personal use on
your own Mac. For direct distribution, sign the extension and then the app
with your Developer ID, enable the hardened runtime and notarise the release.

## Tests

`bash Tests/run_tests.sh` builds a standalone Swift 6 harness. It checks archive
contents, byte-for-byte extraction, unusual names, symlinks, missing and
unreadable files, exclusions, duplicate names, large selections, settings
persistence and delayed termination. Run it as a regular user.

For a manual Finder check, enable the extension, quit the app and right-click
a folder. Check that Clean Compress appears directly for the selection and
that the background and toolbar are unchanged. Compress the folder, then start a second compression
immediately. Confirm both archives open, Finder reveals each result and the app
stays open until the second job finishes. On first use, allow notifications
and check the first completion message arrives.

## Pattern syntax

Patterns match file and folder **names** at any depth. Wildcards: `*` (any
sequence) and `?` (single character). Matching is case-sensitive. Wildcards
stay within one name. Other characters are literal.

| Pattern | Excludes |
| --- | --- |
| `*.log` | all `.log` files, anywhere |
| `node_modules` | any folder named `node_modules`, with contents |
| `._*` | AppleDouble files |
| `Thumbs.db` | Windows thumbnail caches |

Patterns live in `~/Library/Application Support/CleanCompress/exclusions.json`
(pretty-printed JSON — editable by hand; delete the file to restore defaults).
The settings window provides add / edit / enable-toggle / delete /
Restore Defaults.

## How it works

The sandboxed Finder Sync extension (`im.pike.cleancompress.finder`) registers
the filesystem root for menu coverage. It sends a one-use request ID to the app.
The selected paths stay on a separate pasteboard for up to a minute while the
app starts. The app consumes the selection on arrival. Opening the app normally
shows Settings. The extension falls back to Services if it cannot start the app.

The app declares a macOS **Service** (`NSServices` in `Resources/Info.plist`)
titled "Clean Compress" that accepts file and folder selections
(`NSSendFileTypes: public.item`). When you pick it in Finder, macOS launches
the app if needed and hands it the selected paths.

Clean Compress checks each name before descending into a folder. It passes
literal paths to `/usr/bin/zip -q -MM -nw -y` in batches and preserves symlinks.
If all selected items are excluded, the app reports this without creating a ZIP.
Sockets and named pipes are skipped. Selecting only these items produces an
error. A missing or unreadable input or invalid settings file stops compression.
If settings cannot be read, the window previews the defaults. Repair the JSON
and choose **Retry**, or choose **Restore Defaults** to replace it.

The unfinished ZIP and any mixed-folder staging files use a system-managed
temporary directory on the destination volume. The app removes it on exit from
the operation. After a crash, the system can reclaim it later. Duplicate
names gain a number before the extension, e.g. `report 2.pdf`. The archive goes
beside the first selection. The app publishes a completed ZIP using an exclusive
rename, retrying with a numbered name if the destination is taken.

The app shows a progress panel, reveals the ZIP in Finder and posts a
notification if authorised. It quits once idle if the settings window is closed.

## Project layout

```
CleanCompress/
├── Sources/
│   ├── AtomBanner.swift         settings artwork
│   ├── CleanCompressApp.swift   app lifecycle, Finder service entry point, UI
│   ├── CleanZip.swift           zip engine (exclusions, naming, staging)
│   ├── ExclusionConfig.swift    pattern list + JSON persistence
│   └── SettingsView.swift       SwiftUI settings window
├── FinderExtension/             Finder Sync menu, metadata and entitlements
├── Resources/Info.plist         app metadata + NSServices declaration
├── CleanCompress.xcodeproj/     app and Finder extension targets
├── build.sh                     swiftc-only build
└── Tests/                       standalone test harness (run_tests.sh)
```

## Uninstall

Delete `CleanCompress.app` from `/Applications` (or `~/Applications`) and,
optionally, `~/Library/Application Support/CleanCompress/`. Log out and back in
to clear the menu item from Finder's cache.
