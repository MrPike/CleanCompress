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

## Install

1. Build the app (see below) or use a prebuilt `CleanCompress.app`.
2. Copy `CleanCompress.app` to `/Applications` (or `~/Applications`).
3. Launch it once — this registers the Finder service. You can quit it after;
   the menu item works whether or not the app is running (macOS launches it on
   demand when you use the menu item).
4. Right-click a file or folder in Finder → **Clean Compress**.

If the menu item doesn't appear, log out and back in once (macOS caches the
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
your own Mac. To distribute it, sign with your own Developer ID.

## Tests

`bash Tests/run_tests.sh` builds a standalone harness and runs 53 checks
against a junk-filled fixture: exclusions at every depth, tricky filenames
that must be kept (`normal._file.txt`, `foo.DS_Store`, dotfiles), archive
naming, multi-select combined archives, mixed-parent selections, and custom
pattern add/remove behavior.

## Pattern syntax

Patterns match file and folder **names** at any depth. Wildcards: `*` (any
sequence) and `?` (single character). Examples:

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

The app declares a macOS **Service** (`NSServices` in `Resources/Info.plist`)
titled "Clean Compress" that accepts file and folder selections
(`NSSendFileTypes: public.item`). When you pick it in Finder, macOS launches
the app if needed and hands it the selected paths; the app then runs
`/usr/bin/zip -r` with `-x` exclusion patterns generated from your pattern
list. This is the same mechanism behind menu items like "New Terminal at
Folder" and "Send to Bear", so the item appears directly in the context menu
— no Finder-extension enabling in System Settings required.

After a menu invocation the app shows a small progress panel, reveals the
finished `.zip` in Finder, posts a notification (permission asked once), and
quits itself again if no window is open.

## Project layout

```
CleanCompress/
├── Sources/
│   ├── CleanCompressApp.swift   app lifecycle, Finder service entry point, UI
│   ├── CleanZip.swift           zip engine (exclusions, naming, staging)
│   ├── ExclusionConfig.swift    pattern list + JSON persistence
│   └── SettingsView.swift       SwiftUI settings window
├── Resources/Info.plist         app metadata + NSServices declaration
├── CleanCompress.xcodeproj/     Xcode project (single app target)
├── build.sh                     swiftc-only build
└── Tests/                       standalone test harness (run_tests.sh)
```

## Uninstall

Delete `CleanCompress.app` from `/Applications` (or `~/Applications`) and,
optionally, `~/Library/Application Support/CleanCompress/`. Log out and back in
to clear the menu item from Finder's cache.
