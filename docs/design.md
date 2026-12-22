# Clipboard history app: design (approved 2026-12-22)

**Why:** grab earlier copies without leaving the keyboard. Personal use, one Mac.

**Goals**
- Records text, images, files, links, colors, keeping every original format.
- Cmd+Shift+C opens a picker over any app. Up/Down move, Enter pastes into the previous app, Esc closes.
- Shift+Enter pastes plain text, Cmd+Enter copies only, Cmd+P pins, Cmd+Delete deletes, Tab cycles the type filter.
- Type to search, including text recognised inside images (on device).
- Lens layout: a slim column at the text cursor. The window and lens have a fixed height. The selected copy is shown in place (with source app and time);
  neighbours shrink with distance. Falls back to the text field, then the mouse, when the app hides its cursor position.
- Keeps 30 days or 1,000 items; pinned items stay; re-copying moves an item to the top. Clear all from the menu.
- Menu bar icon, starts at login. Liquid Glass look.

**Non-goals:** pause recording; skipping passwords or chosen apps (user removed both: everything is recorded);
editing, renaming, sequential paste, QR codes (later); AI, snippets, link thumbnails. No network access.

**Constraints:** Command Line Tools only (no Xcode project), no signing certificate (ad-hoc signature, so the
Accessibility permission may need re-granting after a rebuild). Without Accessibility, Enter still copies.

**Approaches:** native Swift (chosen: light, fast) / Electron (heavy for an always-on tool) / using Maccy as is
(no type filter or preview pane).
