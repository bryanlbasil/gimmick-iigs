# Gimmick! for the Apple IIgs

This is an Apple IIgs port of the Japanese Famicom version of Sunsoft’s
*Gimmick!*. It runs native 65816 code, uses Super Hi-Res graphics, and plays
through the IIgs Ensoniq DOC.

To me, *Gimmick!* was the best game on the NES. I wish it had made it to the
U.S. during the NES years so kids here could have played it when it was new.
Much respect to the team at Sunsoft for making it.

## Getting started

Mount the bootable `.po` image as a SmartPort disk, then boot the IIgs.
You’ll need 2 MiB of RAM. The game can use AppleSqueezer Turbo HDMI when
available. It autodetects. Hold **S** during boot to force standard Super Hi-Res for RGB or
composite. Press **F** on Turbo HDMI to toggle the FPS/FPM meter. It starts off.

Standard video also gives other accelerators a way to run the port. On a
stock IIgs, try the music sampler first. Press **Return** to skip the opening
and **M** at the title. See the [performance notes](docs/performance.md) for
measured speeds and hardware test coverage.

| Input | Action |
| --- | --- |
| Left / Right | Move |
| Open Apple | Jump |
| Hold Shift, release | Charge and throw a star |
| Return / Tab | Start / Select |
| M at the initial title | Open the music sampler |
| Up / Down in the sampler | Choose from 18 tracks |
| Open Apple / Option in the sampler | Play / stop |
| Tab in the sampler | Return to the title |
| Two-button Apple joystick or GABE | Button 0 jumps, button 1 charges and throws. Press both on the title for the sampler. |
| Space on the island map | Enable raw ADB controls with Z to jump and X to charge and throw. Escape returns to firmware controls. |

## Build a disk

Use Python 3.9 or later and Merlin 32. Supply your own Japanese iNES cartridge
image and four translated assembly files. You can use the files from the
017-Meter source kit or generate them with the included tools.
The [input checksums](docs/translation-inputs.sha256) identify the exact files
used for the release build. The cartridge SHA-256 is
`1b1e40c9b0096a5bcbeea178fa0904fa7debb3c11ece41cdcb417173d38c368d`.

```sh
python3 rebuild_release.py --core27 --core27-meter \
  --cartridge /path/to/GIMMICK-JPN.bin \
  --translations-dir /path/to/Gimmick-IIgs-Source \
  --merlin /path/to/merlin32 \
  --build-dir build Gimmick-IIgs-Core27-Fast-019-RC.po
```

The build packs the graphics and audio from your cartridge, links the
native runtime, and writes the bootable image. The repository contains the
IIgs runtime, tools, and address coverage. Keep the cartridge, Apple IIgs
ROM, local translated files, and built disk images outside the Git history.
See [development notes](docs/development.md) for how to regenerate inputs
and run the replay benchmarks.

## Credits

- Sunsoft and the original *Gimmick!* development team.
- The community disassembly that provided the starting point for the port. [LucianoTheWindowsFan/gimmick](https://github.com/LucianoTheWindowsFan/gimmick)
- Lucas Scharenbroich for the SilkyGS IIgs runtime and for merging the reusable FME-7 register code developed for this port. [SilkyGS](https://github.com/lscharen/silky-gs), [FME-7 module](https://github.com/lscharen/silky-gs/blob/main/docs/fme7.md)
- NESdev’s mapper reference. [Sunsoft FME-7](https://www.nesdev.org/wiki/Sunsoft_FME-7)
- Merlin 32 and py65 for assembly and source tooling. [Merlin 32](https://github.com/apple2accumulator/merlin32), [py65](https://github.com/mnaberez/py65)
- Kent Dickey and the KEGS contributors for Apple IIgs emulation and the
  libretro FCEUmm contributors for the Famicom reference runs. [KEGS](https://kegs.sourceforge.net/), [FCEUmm](https://github.com/libretro/libretro-fceumm)
- The AppleSqueezer team for Turbo HDMI and its programming documentation. [AppleSqueezer](https://www.applesqueezer.com/post/applesqueezer-gs-turbo)

AI was used to create this port.
