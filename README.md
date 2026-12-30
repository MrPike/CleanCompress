# Clean Compress

Clean Compress adds a **Clean Compress** command to Finder's right-click menu.
It creates a standard ZIP without macOS junk such as `.DS_Store`, `._*`,
`__MACOSX`, and `.Trashes`.

## Use

Right-click one or more files or folders and choose **Clean Compress**.

- One item creates `<name>.zip`.
- Multiple items create one `Archive.zip`.
- If the name is already taken, Clean Compress adds a number, like `Photos 2.zip`.

If the Finder extension is unavailable, use **Services → Clean Compress** instead.

## Install

The supplied builds target Apple silicon and require macOS 14 or later.

1. Build the app yourself or download a test build from GitHub Actions.
2. Copy `CleanCompress.app` to `/Applications` or `~/Applications`.
3. Open the app and choose **Enable Finder menu…**.
4. Enable **Clean Compress** under Finder extensions in System Settings.

If the Service does not appear, log out and back in once.

## Uninstall

Delete `CleanCompress.app` and, optionally,
`~/Library/Application Support/CleanCompress/`.

## Licence

[MIT](LICENSE) © 2026 Matt Pike.
