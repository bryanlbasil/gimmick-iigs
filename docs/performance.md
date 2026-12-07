# Performance and compatibility

Build 019 reduces long update gaps on standard Super Hi-Res. The standard
display copies only the changed parts of a frame when possible. During
gameplay it reads pixels directly from the gameplay frame buffer. Build 019
also speeds up sprite-state copying and the drawing of blank tiles.

| KEGS configuration | 018 draws per second | 019 draws per second | Longest gap between updates, 018 → 019 |
| --- | ---: | ---: | ---: |
| Stock speed, standard SHR | 1.80 | 2.11 | 1,307 → 1,090 ms |
| 8 MHz setting, standard SHR | 4.96 | 5.66 | 446 → 383 ms |
| 14 MHz setting, standard SHR | 6.54 | 7.49 | 279 → 229 ms |
| 48 MHz setting, modeled Turbo HDMI | 15.16 | 15.16 | 81.8 → 81.4 ms |

All rows use KEGS 1.33 with 2 MiB of RAM and a repeatable keyboard replay.
The 8 and 14 MHz rows use standard video and KEGS accelerator speed settings.
The HDMI run uses a test model of the Core 27 registers with a 60 Hz display
clock. Draw rate counts screen redraws, while the game can advance between
draws. Build 019 averaged 29.5 gameplay ticks per second at the 14 MHz
setting and 8.1 at stock speed.

The stock and 8 MHz replays ran for 500 gameplay ticks, the 14 MHz replay for
1,200, and the HDMI replay for 2,000. Statistics begin at tick 145. All 646
HDMI frames in the short replay matched the 018 images and palettes byte for
byte. Standard display buffers matched the rendered frames at all three
speeds. The stock-speed island-map segment took about 31 seconds in 019
and 41 seconds in 018.

## Sampler and campaign tests

The stock-speed test cold-booted the disk, opened the sampler with **M**,
played the first track, and returned to the title with **Tab**. The 14 MHz
replay started all 18 tracks and recorded the emulated DOC output registers.
Gameplay at stock speed remains slow and has long gaps between updates.
[Music sampler controls](SOUND_TEST_010.md)

A longer standard-video replay at the 14 MHz setting entered Stage 2 and
passed all 1,280 frame-buffer checks. The HDMI model completed both ending
routes. The regular ending returned to the title, and the good ending
reached its final screen. All 38,283 submitted frames matched the rendered
pixels and palettes. All page-copy checks passed.

## Hardware testing

Turbo HDMI and GABE were tested on a physical IIgs with build 018. The 019
timings above were measured in KEGS. Testing 019 with physical RGB or
composite output and other accelerators remains open.

The [verification data](verification.json) includes the exact disk hash and
test results. The `pass1` runs record changed-span copies on standard video,
and `pass2` adds direct gameplay copies. The `019` runs include those changes,
faster sprite-state copying, and faster blank-tile drawing.
[Reproduce the performance tests](development.md#measuring-performance)
