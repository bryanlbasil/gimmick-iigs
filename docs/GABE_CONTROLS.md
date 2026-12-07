# Joystick and GABE controls

A standard two-axis, two-button Apple joystick works through the IIgs game
port. GABE presents the same axes and buttons to the game. Pair the controller
with GABE, use its ordinary joystick mode, and center the axes. The keyboard
remains available alongside either device.

| Apple game-port input | Gameplay | Title and island map |
| --- | --- | --- |
| Horizontal axis (PDL0) | Left and right | Left and right |
| Vertical axis (PDL1) | Up and down | Up and down |
| Button 0 (PB0) | Jump | Start or accept |
| Button 1 (PB1) | Hold to charge a star, then release to throw | Select |
| Both buttons at the title | — | Open the music sampler |
| Return and Tab on the keyboard | Start and Select | Start and Select |

GABE's controller mapping determines which physical buttons act as Apple
buttons 0 and 1. The reverse-buttons setting swaps them. On the keyboard,
**M** is also a shortcut to the music sampler. [GABE product documentation](https://apple2.retro6502.com/products/gabe-the-ultimate-bluetooth-gaming-device-for-the-apple-ii)
[Supported gamepads](https://apple2.retro6502.com/supporters/posts/gabe-supported-gamepads)

## How the port reads a joystick

`ReadGameportPad` in `native_controls.s` triggers both paddle timers with one
read of `$E0C070`. It records when bit 7 falls on each axis at `$E0C064` and
`$E0C065`. The timing reference is the Mega II vertical counter at
`$E0C02E`, which changes about every 127 microseconds during the scan.
The thresholds therefore follow video timing across CPU speeds.

| Counter changes before the timer falls | Direction |
| --- | --- |
| 0 through 5 | Left or up |
| 6 through 15 | Center |
| 16 or more, within the read window | Right or down |

The read stops after 34 counter changes, about 4.3 ms. An axis still high
at that point is treated as neutral, as can happen with an unplugged
joystick. If the vertical counter fails to advance within 256 reads,
both axes are neutral. The two axes are read independently, so the stick
can report diagonals. If the keyboard and joystick supply opposite
horizontal directions, those directions cancel.

Turbo HDMI and GABE were tested together on a physical IIgs with build 018.
The wired joystick uses the same input path. [Performance and hardware test coverage](performance.md)

- [Apple IIgs Technical Note 39 on the Mega II video counters](https://apple2.gs/technotes/tn-iigs-039/)
- [Apple IIe Technical Note 6 on game controller timing](https://mirrors.apple2.org.za/Apple%20II%20Documentation%20Project/Companies/Apple/Documentation/Apple%20II%20Technical%20Notes%201989-09.pdf)
