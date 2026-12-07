# Music sampler

Press **M** on the initial title in firmware keyboard mode. With a
two-button controller, hold Select and press Start. On the Apple game port,
that means pressing both buttons. The **M** shortcut supplies the same chord
because the firmware reports only one ordinary key at a time.

| Action | Keyboard | Controller |
| --- | --- | --- |
| Select a track | Up or Down | Up or Down |
| Play | Open Apple | A (Apple button 0) |
| Stop | Option (Solid Apple) | B (Apple button 1) |
| Return to the title | Tab | Select |

The sampler has 18 tracks. Holding Up or Down repeats the selection, and the
list scrolls to reach the lower tracks.

## Implementation

The port runs the original Japanese cartridge's translated sampler routine at
`$1B:9C6D–$9D87`. The song names, cursor animation, track bounds, and repeat
timing come from the cartridge. Pressing Play selects a cue from the original
table at `$9D92` and starts the cartridge sound driver.

`sound_test.s` sets up the scrolling display. The scanline adapter switches
to the second nametable at source line 240 so the six lower track names appear.
At the initial title, the runtime reads the keys already held before checking
for a new Start press. This keeps the Return press that skipped the opening
from immediately starting the game.

## Verification

The cold-boot sampler probe sends keyboard input through KEGS, captures
the sound driver's state and emulated DOC registers, and checks for a
return to the title. The 019 stock-speed run started the first track, and
the 14 MHz run started all 18. The captures verify menu behavior and
register programming. Listening tests on a physical IIgs cover the
actual audio output. [Run the sampler probe](development.md#checking-the-music-sampler)
[Performance and compatibility](performance.md)
