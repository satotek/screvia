# Configuration file

Screvia reads one JSON object file at launch and applies it over the
stored preferences (`UserDefaults`). Declarative configuration managers
(Nix / Home Manager and friends) write this file, so the settings it
names always win over values changed in Settings.

## Location

The first of these that is set wins:

1. `$SCREVIA_CONFIG_FILE`
2. `$XDG_CONFIG_HOME/screvia/config.json` (when `XDG_CONFIG_HOME` is an
   absolute path)
3. `~/.config/screvia/config.json`

## Format

Keys are the preference keys `ScreviaSettings` stores, with the same
value types. For example:

```json
{
  "playSound": false,
  "imageFormat": "jpeg",
  "jpegQuality": 0.85,
  "captureDelay": 3,
  "fileNameTemplate": "Screenshot-{date}-{time}",
  "saveDirectoryPath": "/Users/me/Pictures/Screenshots"
}
```

- String keys: `saveDirectoryPath`, `imageFormat`,
  `thumbnailPosition`, `backgroundStyle`, `colorCodeFormat`,
  `fileNameTemplate`, `accentChoice`, `selectionDimming`,
  `textLanguage`
- Boolean keys: `copyToClipboard`, `showThumbnail`, `playSound`,
  `includeWindowShadow`, `shadowEnabled`, `saveToFile`,
  `openEditorAfterCapture`, `includeCursor`, `downscaleRetina`,
  `hideDesktopIcons`, `showsLoupe`, `snapToElements`,
  `usesSystemAreaSelection`, `showsRecordingIndicator`,
  `textJoinLines`, `showsSelectionGuides`
- Number keys: `jpegQuality`, `thumbnailDuration`, `padding`,
  `cornerRadius`, `captureDelay`, `historyLimit`
- `annotationStyle` takes the same JSON object the editor encodes

Enum keys (`imageFormat` and friends) take their raw values; an unknown
raw value falls back to that setting's default, as with a stored
preference.

## Behaviour

- The file is applied at every launch, before any window reads the
  preferences. It only overlays the keys it names; everything else
  stays as Settings left it.
- The Settings UI is not locked: changing a managed key in Settings
  works for the current launch, then the file wins again at the next
  launch.
- Unknown keys, and values of the wrong type, are ignored and logged.
- `fileNameCounter` is Screvia's own state and cannot be set from the
  file.
- A missing file is the normal case and is silent. A malformed file is
  logged and ignored as a whole.

## Example: Nix / Home Manager

```nix
xdg.configFile."screvia/config.json".source =
  (pkgs.formats.json { }).generate "screvia-config.json" {
    playSound = false;
    captureDelay = 3;
  };
```

Restarting Screvia picks the file up; no other step is needed.
