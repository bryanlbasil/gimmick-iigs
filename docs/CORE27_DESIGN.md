# Core 27 display backend

The `--core27` build supports AppleSqueezer Turbo HDMI and standard
Super Hi-Res (SHR) on the same boot disk. Hold **S** during boot to choose
standard SHR. The loader checks for memory in bank `$17`. A 2 MiB IIgs
configuration covers the required banks.

## Startup

The HDMI backend checks the accelerator's status, firmware version, and
graphics flags before enabling packed 4-bit SHR mode (`$01`). Core 27 or
later is required. If the hardware flags call for reading the saved settings,
the backend reads one byte at flash address `$0F0000` to check acceleration
and local RAM. Accelerator register accesses are byte-wide and flash access
is read-only. Standard video is selected if the hardware check fails.
A display timeout also switches back to standard video and schedules a
complete frame copy.

## Frame buffers

| Bank | Contents |
| --- | --- |
| `$0E` | Gameplay pixels, composed by the gameplay renderer |
| `$16` | Pixels for the opening, title, map, and endings. Also holds the scanline control bytes and palettes for every scene. |
| `$14` and `$15` | Alternating HDMI display buffers |
| `$17` | Changed pixel ranges for the current and previous frames |
| `$E1` | Motherboard SHR display memory for standard video |

On HDMI, `Core27Wait` copies a complete frame into the hidden buffer when
necessary. Otherwise, it copies the changed spans from the current and
previous frames, since the hidden buffer was last shown two presentations
ago. It then copies the scanline controls and palettes from bank `$16`.
The buffer is submitted only after those copies finish. The backend waits
for the hardware to acknowledge the flip before reusing the other buffer.

Standard video has a single display buffer. `Core27FallbackPresent` copies
gameplay pixels directly from `$0E` to `$E1` and other scenes from `$16` to
`$E1`. It copies the current changed spans when a full refresh is unnecessary.
On transitions away from gameplay, `Core27PrepareLegacy` seeds bank `$16`
from the gameplay image so the next scene can safely use partial redraws.

## Timing and verification

HDMI pacing uses the seven-bit HDMI frame counter and the flip-pending bit.
Standard video uses the motherboard vertical blank at `$C019`. The default
render schedule presents both sprite and palette phases on alternating
three- and five-tick intervals during regular gameplay. The optional
`--core27-smooth` flag draws on every gameplay tick while HDMI is active.
Audio service can run during long HDMI draws when the display clock advances.

With `--core27-meter`, **F** toggles the on-screen rates on HDMI. The meter
starts off and counts acknowledged game frames. Its own refreshes do not
increase that count.

The KEGS replay checks that submitted HDMI pages match the completed frame
and that copy operations target the hidden page. The standard-video replay
checks the visible SHR buffer after each copy. Measured timings and hardware
test coverage are listed separately. [Run the replay](development.md#measuring-performance)
[Performance and compatibility](performance.md)
