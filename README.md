# Pulsewave

A real-time audio visualizer for macOS. It listens to your system audio (or microphone) and draws it in the app window, full screen, and live in your menu bar.

> **Flashing lights warning:** the visuals, Multiverse Jump especially, flash, shake and pulse intensely with the music. Do not use them if you or anyone watching has photosensitive epilepsy or is sensitive to flashing images.

## Features
- Seven styles, including Multiverse Jump and the Trippy Tunnel kaleidoscope
- 20 colour themes, set separately for the app and the menu bar
- Beat-synced visuals with separate kick, snare and melody response
- Now Playing title, artist and controls for Music and Spotify
- Screen border visualizer that runs clockwise around the display, 1 to 10 mm, in 9 styles, coloured from the album art or any theme
- Lyrics mode: synced lyrics word by word over the album cover, in the native script or in English letters
- Collapsible sidebar for all controls
- Menu bar visualizer in Compact or Wide size

## Shortcuts
With the main window focused:

| Key | Action |
|-----|--------|
| S | Show or hide the sidebar |
| L | Lyrics mode |
| F | Full screen |
| Esc | Leave full screen |

## Lyrics and privacy
Lyrics mode works with Music and Spotify and uses [lrclib.net](https://lrclib.net), a community database. While it is on, the song title and artist are sent there. Not every song has synced lyrics, and the timing of words within a line is estimated. English shows the words in English letters, it does not translate them.

## Install
1. Download `Pulsewave-1.3.0.dmg` from the [latest release](../../releases/latest)
2. Drag Pulsewave to Applications
3. The app is not notarized, so the first time, right-click Pulsewave and choose Open, then Open again. If macOS still blocks it, run:
   ```
   xattr -dr com.apple.quarantine /Applications/Pulsewave.app
   ```
4. Allow the permissions it asks for: system audio capture, microphone (only if you use it) and Automation for Music or Spotify

Requires macOS 15 or later.

## Build from source
```
brew install xcodegen
xcodegen generate
open Pulsewave.xcodeproj
```

See [CHANGELOG.md](CHANGELOG.md) for version history.
