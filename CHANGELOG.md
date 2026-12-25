# Changelog

Changes that users of Screvia will notice, newest first. The release
workflow publishes each version's section as its release notes, so a
version cannot be released until its section is written.

## [Unreleased]

## [0.9.0] - 2026-12-25

### Added

- Press Space while choosing an area to capture a window instead, as with
  macOS's own ⌘⇧4. Space again goes back to choosing an area.

## [0.8.0] - 2026-12-20

### Added

- Configuration file support: at launch Screvia reads
  `~/.config/screvia/config.json` (or `$SCREVIA_CONFIG_FILE`) and applies
  it over the stored preferences, so settings can be managed
  declaratively, e.g. by Nix/Home Manager. Keys the file names win at
  every launch; see [docs/configuration.md](docs/configuration.md).

## [0.7.0] - 2026-12-15

### Added

- When Screvia opens the Screen Recording or Accessibility settings, a
  small guide floats over System Settings with Screvia's icon to drag into
  the list. The Accessibility guide goes away by itself once the switch is
  on; the Screen Recording one offers to restart Screvia.
- Recording controls at the top of the screen while recording: a dark pill
  hugging the MacBook notch (or centred below the menu bar on displays
  without a notch) with a pulsing indicator, the elapsed time and a stop
  button. It stays out of the recorded video and can be turned off under
  Settings → Capture.
- Actionable toasts: copying recognised text offers Undo (to restore the
  previous clipboard contents if nothing else has changed it) and Edit
  (to open the text window and refine it), and copying a colour offers a
  button to cycle between HEX, CSS and Swift formats in place. Hovering
  an actionable toast keeps it on screen until the pointer leaves.
- Auto Blur in the editor (⇧⌘B): scans the image on your Mac for emails,
  phone numbers, URLs with credentials or tokens, card numbers, API keys,
  and faces, and covers each with an editable blur annotation in a single
  undoable step.
- Several annotations can be selected at once in the editor: Shift-click
  adds or removes one, and the selection moves, duplicates, reorders and
  deletes together.
- A Theme tab in Settings: pick Screvia's accent colour (Screvia Blue,
  the system's, mint, coral, purple, pink or graphite) for selection
  frames, the capture menu, the editor and the permission guide, and how
  dark the screen gets and whether guide lines show while choosing an
  area, with a live preview.
- UI-element snapping while choosing an area for still captures. Hovering
  highlights buttons, sidebars, panels and other controls under the pointer
  so a plain click captures them, and scrolling widens to parent containers
  or narrows back down. Dragging works as before. Requires Accessibility
  access and can be toggled under Settings → Capture.

### Changed

- A new app icon: two overlapping glass sheets on a dark plate, with the
  menu bar icon redrawn to match.

## [0.6.0] - 2026-10-25

### Added

- Screen recording. Press ⌃⇧9 or choose Record Screen in the menu bar,
  drag out an area or click a screen, and stop from the menu bar or with
  the shortcut again. The recording is saved as an MP4 in the capture
  folder and opens in a window to trim it, save it as a looping GIF, copy
  it or show it in the Finder.
- A setting to choose areas with the built-in screenshot tool instead of
  Screvia's own overlay, for area captures and Capture Text. Open menus
  stay open and are captured live, and Space switches to picking a
  window, as with ⌘⇧4; the loupe and Capture Last Area are not available
  then.

### Changed

- Screvia now needs macOS 15 or later.

### Fixed

- An area capture can include a menu bar app's open menu. The screen now
  freezes when the selection begins and the capture is cut from that
  still, so a menu that closes at the first click is still in it.
  Capture Text works the same way. With the self-timer set, the area is
  still captured live once it runs out.

## [0.5.1] - 2026-10-20

### Fixed

- Pressing a capture shortcut again while choosing an area or window no
  longer leaves a second overlay on screen that could not be closed.
- The menu bar shows Screvia's own icon, redrawn to match the app icon,
  instead of a stand-in.
- The capture hub closes once a shortcut capture taken with it open is
  done, instead of staying on screen as if the capture were still going.
- Copying colours with Tab several times in a row no longer crashes the
  app.
- The capture hub's timer button shows a newly chosen delay at once,
  rather than only after the hub is opened again.

### Changed

- A full-screen or area capture taken with its shortcut while the capture
  hub is open now includes the hub, so Screvia can capture itself.
- The capture hub is tidier: area capture comes first and stands out,
  shortcuts show as keys, the smaller tools sit in one even row with the
  timer's delay on its button, and the permissions button appears only
  while Screen Recording is not allowed.

## [0.5.0] - 2026-10-19

### Added

- A loupe beside the pointer while choosing an area: the pixels under it
  enlarged, with its position, the colour there and, while dragging, the
  selection's size. It can be turned off under Settings → Capture.
- A smart eraser in the editor, which covers what you drag over with the
  colour around it, and picks the colour again when moved or resized.
- Rounded corners for the whole image, and greyscale or inverted colours,
  in the editor's effects menu.
- Screvia updates itself. It asks once whether to check for updates
  automatically, and Settings → General can change that, download and
  install updates on their own, or check now. Updates installed this way
  need no trip to Privacy & Security.

## [0.4.0] - 2026-10-18

### Added

- Speech balloons with a tail you can point, and a round or square
  magnifier at 1.5–4× that ⌥-dragging aims at something else.
- Lines and arrows bend from a handle in the middle; arrowheads open or
  filled, at one end or both; rounded rectangles; steps numbered 1 2 3,
  A B C or I II III.
- Text in a standard, rounded, serif or monospaced design, and text boxes
  that wrap at a width you drag out.
- Paste or insert pictures and emoji stickers, and arrange annotations from
  front to back.
- The colour under the pointer, copied with Tab as HEX, CSS or Swift code,
  an eyedropper for a point or an area's average, and the size Save writes.
- Rotate, flip, resize and trim a plain border, with annotations following
  the picture; a margin, a border and a drop shadow around the whole image.
- Saved edits keep their annotations editable when reopened, from history
  or the file itself; the saved file stays an ordinary image.

### Changed

- The app shows in the Dock and ⌘-Tab while the editor is open, so an
  editor behind another window can be brought back.
- Settings is a window of fixed-size panes under a toolbar, laid out in
  labelled columns with pictures for the capture backgrounds. It floats
  rather than filling the screen under tiling window managers.

### Fixed

- A file replaced at the same path no longer keeps its old thumbnail in
  history.

## [0.3.0] - 2026-10-15

### Added

- Capture text: select an area and its text, Japanese included, is
  recognized on your Mac; copy all of it, edit it first, or pick out part
  of it with Live Text.
- Select and copy part of the text in a capture with Live Text, in the
  editor or on a pinned image.
- Capture the previous area again, and a self-timer of 3, 5 or 10 seconds.
- File names from a template of date, time, app and a counting number.
- Clipboard-only captures, opening the editor straight after capturing,
  including the pointer, hiding desktop icons, and saving Retina captures
  at 1×.

### Fixed

- The editor and pinned windows no longer resize themselves.

## [0.2.0] - 2026-10-15

### Added

- Select, move, resize and delete annotations with any tool; duplicate,
  delete all, Save As and crop.
- Line, freehand, and numbered steps that renumber when one is deleted.
- Colour, fill, line width and shadow, and for text its size, weight and a
  box, outlined or plain look, with the last style remembered.
- Open any image in the editor: from the clipboard, a file, a drop on the
  menu bar icon, or Finder's Open With.
- A guide to the Screen Recording setting at launch while the permission
  is missing.
- A new app icon.

### Fixed

- The capture hub no longer appears in captures started from it.
- The "none" capture background showed its untranslated key.

## [0.1.1] - 2026-10-15

### Fixed

- Runs on Intel Macs: 0.1.0 was built for Apple silicon only.
- The About window shows the right version, and builds have their own
  build numbers.

## [0.1.0] - 2026-10-15

### Added

- Full screen, region, window and scrolling capture across displays, with
  remappable global hotkeys.
- A Quick Access thumbnail, a history of the last 30 captures, and pinned
  screenshots that float above other windows.
- An editor with rectangles, ellipses, arrows, highlights, text, blur and
  pixelation, and undo.
- PNG, JPEG or TIFF output, PNG on the clipboard, and backgrounds with
  padding, rounded corners and a shadow.
- Launch at login.
- Releases signed with the same certificate every time, so updating keeps
  the Screen Recording and Accessibility permissions.

[Unreleased]: https://github.com/satotek/screvia/compare/v0.9.0...HEAD
[0.9.0]: https://github.com/satotek/screvia/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/satotek/screvia/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/satotek/screvia/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/satotek/screvia/compare/v0.5.1...v0.6.0
[0.5.1]: https://github.com/satotek/screvia/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/satotek/screvia/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/satotek/screvia/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/satotek/screvia/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/satotek/screvia/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/satotek/screvia/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/satotek/screvia/releases/tag/v0.1.0
