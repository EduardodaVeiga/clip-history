# Clip History

A clipboard history for macOS, in the spirit of [Maccy](https://github.com/p0deje/Maccy) and Raycast. Press **⌘⇧C** anywhere, pick something you copied earlier, and press **Enter** to paste it.

It opens next to your text cursor as a slim column. The selected copy swells into a lens that shows its contents, and the others shrink with distance. The window never changes size, there is no separate preview pane, and your eyes stay where you are typing.

Native Swift with Apple's Liquid Glass look. No third-party packages and no network access.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-dark.png">
  <img alt="Clip History open below the text cursor in a document, with the selected copy magnified. Sample data." src="docs/screenshot.png">
</picture>

## Features

- Records text, images, files, links and colors, and pastes them back with their original formatting
- Search as you type, including text inside images (recognized on your Mac)
- Filter by type
- The selected copy shows its contents, with the app it came from and when
- Pin the things you use often
- Keeps 30 days or 1,000 items, whichever comes first; pinned items stay
- Lives in the menu bar and starts at login

## Privacy: read this first

**Everything you copy is saved, including passwords.** Clip History does not skip password managers or any other app.

- History is stored unencrypted in `~/Library/Application Support/Clip History`, readable only by your user account.
- Nothing leaves your Mac.
- To remove one item, select it and press ⌘⌫. To remove everything, choose **Clear History…** in the menu bar menu.

## Install

You need macOS 26 or later and Apple's Command Line Tools with Swift 6.2 or later (`xcode-select --install`). Full Xcode is not needed. There is no ready-made download, so you build it yourself:

```bash
git clone https://github.com/EduardodaVeiga/clip-history.git
cd clip-history
scripts/build.sh
mkdir -p ~/Applications
ditto "build/Clip History.app" ~/Applications/"Clip History.app"
open ~/Applications/"Clip History.app"
```

The first time you press Enter on an item, macOS asks for **Accessibility** permission, which it requires for one app to paste into another. Turn on Clip History in System Settings → Privacy & Security → Accessibility. Without it, Enter still copies the item and you press ⌘V yourself.

## Keys

| Key | Action |
|---|---|
| ⌘⇧C | Open or close |
| ↑ ↓, scroll, or point with the mouse | Move the lens |
| Enter, or click the lens | Paste |
| ⇧Enter | Paste as plain text |
| ⌘Enter | Copy only |
| Tab / ⇧Tab | Next / previous type |
| ⌘P | Pin or unpin |
| ⌘⌫ | Delete |
| Esc | Close |

⌘⇧C takes priority over the same shortcut in other apps, such as "copy page address" in some browsers. To use a different one, change `keyCode` and `modifiers` in `Sources/ClipHistory/AppController.swift` and rebuild.

## Troubleshooting

**Enter stopped pasting after a rebuild.** macOS ties the permission to one exact build. Quit Clip History, clear the old permission, open the app again and allow it again:

```bash
tccutil reset Accessibility local.cliphistory
```

**It opens near the mouse instead of the text cursor.** Not every app tells macOS where its text cursor is. Finding it also needs the Accessibility permission above.

**Text in a new image isn't searchable yet.** The first image can take up to half a minute while macOS loads its text recognition. Later ones are quick.

**The shortcut does nothing.** This shows whether the key press reached the app. It never includes what you copied:

```bash
/usr/bin/log show --last 5m --predicate 'subsystem == "local.cliphistory"'
```

## Development

| Path | What it holds |
|---|---|
| `Sources/ClipCore` | Classifying, storing, searching, reading and writing the clipboard |
| `Sources/ClipHistory` | The app: picker window, shortcut, pasting, menu bar |
| `Tests/ClipCoreTests` | Tests, using private clipboards and temporary folders |
| `docs/design.md` | What it does and why |

```bash
scripts/test.sh
```

Use this script instead of `swift test`, which runs nothing and still reports success when only the Command Line Tools are installed.

```bash
swift build && .build/debug/ClipHistory --demo
```

This runs the picker briefly with sample data, without touching your clipboard or history. Add `--shot some/path` to save pictures of it instead, or `--hover` to check that the lens follows the mouse steadily.

## License

[MIT](LICENSE)
