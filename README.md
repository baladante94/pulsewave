# Pulsewave

A real-time audio visualizer for macOS. It listens to your system audio (or microphone) and draws it in the app window, full screen, and live in your menu bar.

> **Flashing lights warning:** the visuals, Multiverse Jump and Shifting Palace especially, flash, shake and pulse intensely with the music. Do not use them if you or anyone watching has photosensitive epilepsy or is sensitive to flashing images.

![Pulsewave showing the Kolam look, with a gold border around the edge of the screen](docs/screenshots/kolam.png)

| Sound Mountains | The border while you work |
|---|---|
| ![The Sound Mountains look with a purple and blue border](docs/screenshots/sound-mountains.png) | ![A thin rainbow border around a notes window](docs/screenshots/while-you-work.png) |

## Features
- Sixteen looks, including Heavy Light, Peak Bars, Multiverse Jump, the Trippy Tunnel kaleidoscope, Kolam, Vinyl Deck, Sound Mountains and Lantern Night
- Shifting Palace: an endless fall through an ever-changing castle that swings on the beat, in ten color choices
- Seven lyric styles: Burst, Spotlight Focus, Cinema Marquee, Departure Board, Word Orbit, Typewriter and Wave Rider
- Optional new look and lyric style for every song
- 20 colour themes, set separately for the app and the menu bar
- Beat-synced visuals with separate kick, snare and melody response
- Now Playing title, artist and controls for Music and Spotify
- Screen border visualizer that runs clockwise around the display, 1 to 10 mm, in 9 styles, coloured from the album art or any theme
- Lyrics mode: synced lyrics word by word over the album cover, in the native script or in English letters
- Border brightness, on or off per display, and a fade when the music stops
- Display setup: give each monitor lyrics, a visualizer with its own look, or leave it free, then start and stop them together
- Mini disc in a screen corner to play, pause, skip or go full screen
- Shortcuts that work from any app, open at login, and wallpaper snapshots
- The border can stay over full-screen apps or hide for them, and the disc steps aside
- Visual sync for Bluetooth headphones, automatic or set by hand for each output
- Collapsible sidebar for all controls
- Menu bar visualizer in Compact or Wide size, as Spectrum Bars or Peak Bars

## Shortcuts
With the main window focused:

| Key | Action |
|-----|--------|
| S | Show or hide the sidebar |
| L | Lyrics mode |
| F | Full screen, or show on the displays you set up |
| Esc | Leave full screen or stop showing on displays |
| Space | Play or pause |
| ← → | Previous or next track |

From any app, hold Control, Option and Command:

| Key | Action |
|-----|--------|
| F | Full screen |
| L | Lyrics mode |
| B | Screen border |
| D | Mini disc |
| S | Surprise me: another look and lyric style |
| P | Start or stop showing on displays |

## Lyrics and privacy
Lyrics mode works with Music and Spotify and uses [lrclib.net](https://lrclib.net), a community database. While it is on, the song title and artist are sent there. Not every song has synced lyrics, and the timing of words within a line is estimated. English shows the words in English letters, it does not translate them.

## Install
1. Download `Pulsewave-1.7.3.dmg` from the [latest release](../../releases/latest)
2. Drag Pulsewave to Applications
3. The app is not notarized, so macOS blocks it the first time. Open it once, then go to System Settings > Privacy & Security, scroll down and click Open Anyway. If that does not work, run:
   ```
   xattr -dr com.apple.quarantine /Applications/Pulsewave.app
   ```
4. Allow the permissions it asks for: system audio capture, microphone (only if you use it) and Automation for Music or Spotify

Requires macOS 15 or later.

## Updates
From 1.6.0, Pulsewave checks GitHub once a day for a new version and offers to install it. Turn this off, or check now, under Updates in the About tab. On 1.5.0 or older, download the new DMG once by hand.

## Build from source
```
brew install xcodegen
xcodegen generate
open Pulsewave.xcodeproj
```

See [CHANGELOG.md](CHANGELOG.md) for version history.
