# Changelog

## 1.8.0 - 2026-12-31
- New look, Heavy Light: gold dust swirling on dark silk, with glowing pearls that land on the beat
- When a song builds up or goes quiet, the silk is pulled down into a well. When the beat comes back, the dust bursts out and settles into flowers
- When the music stops, the dust lifts into a cloud and waits for the next song
- Heavy Light takes on your color theme
- Fixed the visualizer and the screen border freezing while a drop-down menu was open

## 1.7.3 - 2026-12-28
- When the music stops, everything glides to a stop and stops drawing after a few seconds, then wakes when sound returns
- Uses less power while music plays, because the window is no longer redrawn with every sound
- On battery, the looks and the screen border draw fewer frames to save power

## 1.7.2 - 2026-12-26
- Fixed Microphone: macOS never asked for access, so it could not be used
- Microphone visuals are smooth, instead of moving in jumps
- If the microphone is refused or missing, Pulsewave keeps listening to System Audio instead of going still, and says why
- New installs start with System Audio

## 1.7.1 - 2026-12-26
- The screen border now stays visible over full-screen apps. To hide it there, turn off Show over full-screen apps in the Displays tab
- New Visual sync slider in the Music tab: hold the visuals back to match Bluetooth headphones, remembered for each output
- Bluetooth headphones start with the delay they report to your Mac
- A small menu bar icon appears when the window is closed and the menu bar visualizer is off, to open or quit Pulsewave
- New About tab with updates, links to madebydante.app and ways to support Pulsewave
- Hiding for full-screen apps now works on macOS 27, for the border and the mini disc

## 1.7.0 - 2026-12-24
- New look, Shifting Palace: an endless fall through a castle that never stops rearranging, swinging left and right with the beat, with ravens and a lantern runner
- Every so often the runner stops in mid-air, the camera moves in, and the whole palace turns to open a new way down
- Ten Palace color choices, including Ever-Changing, which brings new colors at every turn
- New look, Halo Pass: a flight over a glowing ring of spikes, with orbs around it
- New look, Sound Tunnel: a ride through a tunnel shaped by the music
- The new looks follow the tempo of the song, so they move on the beat, and draw at your screen's full refresh rate
- Stereo sound is now read in full, so every look follows the music more closely
- Lyrics on one screen no longer slow down the visualizer on another

## 1.6.0 - 2026-12-23
- Pulsewave now tells you when a new version is out and installs it for you
- Updates section in the Mac tab: check once a day, install automatically, or check now

## 1.5.0 - 2026-12-18
- Sidebar reorganised into Music, Look, Displays and Mac tabs; each screen has one card for what it shows, its look and its border
- The menu bar panel now holds just the music controls and the display start button
- Display setup: choose lyrics, a visualizer or nothing for each monitor, with its own look
- Screen border can be switched on or off per display
- Music bar on every stage: track, previous, play, next, seek and volume, shown when the pointer moves
- Previous now steps back in Music, including with shuffle on
- F starts and leaves the display show too; Space and the arrow keys control playback

## 1.4.0 - 2026-12-05
- New looks: Vinyl Deck, Kolam, Sound Mountains and Lantern Night
- New Peak Bars style with old-school falling dashes
- Screen border bars now reach into the corners, shortening to meet cleanly, and no longer fan out at the notch
- Spotlight Focus lyric style
- Lyrics prefer the timing most uploaded versions agree on, and no longer jump if the player is slow to answer
- A player that stops responding is now named instead of showing as nothing playing
- Menu bar style choice: Spectrum Bars or Peak Bars
- New lyric styles: Cinema Marquee, Departure Board, Word Orbit, Typewriter and Wave Rider
- New look every song, and the chosen look is remembered
- Screen border brightness, screen choice and fade when the music stops
- Mini disc in a screen corner
- Shortcuts from any app, open at login and wallpaper snapshots
- Border and mini disc step aside for full-screen apps

## 1.3.0 - 2026-12-05
- Screen border visualizer running clockwise around the display, following the notch and rounded corners, with adjustable thickness (1 to 10 mm)
- 9 border styles, coloured from the album art or any theme
- Lyrics mode: line-synced lyrics from lrclib.net revealed word by word over the blurred cover, with a sync adjustment
- Lyrics in the native script or in English letters
- All controls moved into a collapsible sidebar
- Shortcuts in the main window: S sidebar, L lyrics, F full screen, Esc to leave it
- The menu bar popover resizes to fit the options shown

## 1.2.0 - 2026-12-03
- New Multiverse Jump style (default): a GPU shader journey through five worlds (Hyperspace, Mirror Dimension, Liquid Cosmos, Sorcerer's Gate, Shattered Reality) joined by portal jumps
- Kick drum and bass drive zoom punches, shake, spin and shockwaves
- Snares and claps fire forked lightning, embers and slice glitches
- Vocals and melody bloom as rippling ribbons of light
- Mouse pointer hides in full screen after 2 seconds without movement
- Fixed the app not opening when Music or a permission prompt was slow to answer

## 1.1.0 - 2026-11-24
- New Trippy Tunnel style (default): mirrored kaleidoscope rings, spinning spokes, bass orb and beat flashes
- Proper music sync: dB-scaled spectrum with auto-gain, so bars use the full range on quiet and loud tracks
- Beat detection now uses bass spectral flux with an adaptive threshold, with a smooth beat pulse shared by all styles
- Now Playing: track title and artist from Music and Spotify, controls work and stay visible while paused
- 8 new colour themes: Rainbow, Aurora, Lava, Vaporwave, Toxic, Rose Gold, Deep Space, Synthwave
- Controls hide when the main window is full screen
- Fixed menu bar bars and other styles to use the new scaling

## 1.0.0 - 2026-07-09
- Mic and system audio input with FFT spectrum
- Styles: Spectrum Bars, Mirror Bars, Radial Pulse, Waveform Ribbon, Dot Grid
- 12 colour themes, selected separately for the app and menu bar
- Menu bar visualizer (Compact and Wide) and full screen mode (Cmd+F, Esc to exit)
- Now Playing controls
- CPU reductions for long sessions
