# Source and replay credits

The port is based on the Japanese Famicom release of Sunsoft's *Gimmick!* and
its community disassembly. This repository contains the IIgs runtime,
translation tools, and a coverage graph with cartridge addresses, branches,
and dispatch targets. Provide a matching cartridge image to build the port
and a local IIgs ROM for emulator tests.

| Project | Use | Reference |
| --- | --- | --- |
| Gimmick! community disassembly | Startup translation and cartridge reference | [LucianoTheWindowsFan/gimmick, revision `eb89685`](https://github.com/LucianoTheWindowsFan/gimmick/tree/eb896859858879526943bdc7c3edab2871a636e2) |
| SilkyGS | IIgs runtime and mapper reference | [lscharen/silky-gs, revision `ceef694`](https://github.com/lscharen/silky-gs/tree/ceef6940fe9f1e7806b6a2c45d0308951344cce0) |
| FCEUmm | Reference execution of the Famicom cartridge | [libretro-fceumm, revision `e0f3086`](https://github.com/libretro/libretro-fceumm/tree/e0f3086a8104f8fbbe49a2615b10401504a9533f) |
| KEGS 1.33 | IIgs execution, input, and video and audio checks | [KEGS project](https://kegs.sourceforge.net/) |

The reusable FME-7 register adapter developed for the port was contributed
upstream. [SilkyGS FME-7 module](https://github.com/lscharen/silky-gs/blob/main/docs/fme7.md)

## Controller replays

`good-ending-route.tsv` adapts Aglar and Hotarubi's 2010 *Gimmick!* 100%
tool-assisted speedrun. The input timings were adjusted for replay on the
reference emulator and were then tested from cold boot on the IIgs port.
`regular-ending-route.tsv` exercises the other ending. [TASVideos publication 1546M](https://tasvideos.org/1546M)

These routes drive the port with controller input through KEGS. The
performance report records which routes reached their ending, along with
the frame and audio checks. [Verification data](verification.json)
