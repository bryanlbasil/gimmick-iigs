# Development

The [README](../README.md) gives the disk build command and
lists the required tools. The renderer uses standard Super Hi-Res and can
also present through AppleSqueezer Turbo HDMI. See the
[Core 27 backend notes](CORE27_DESIGN.md) for how both display paths
share frame buffers.

## Preparing translations

Pass the directory containing `translated.s`, `intro_translated.s`,
`map_translated.s`, and `play_translated.s` as `--translations-dir` to
`rebuild_release.py`. The build uses those inputs to generate the banked
gameplay assembly and the corresponding link table.

To generate the four inputs, install py65 in a Python environment and
check out the disassembly revision listed in [source credits](SOURCE_PROVENANCE.md).
Run the translators from a writable directory outside the source checkout.
Use the same Japanese cartridge image for every command.

```sh
mkdir -p run
python3 /path/to/repo/translate.py /path/to/disassembly /path/to/GIMMICK-JPN.bin
python3 /path/to/repo/translate_intro.py /path/to/GIMMICK-JPN.bin
python3 /path/to/repo/translate_map.py /path/to/GIMMICK-JPN.bin
python3 /path/to/repo/translate_play.py /path/to/repo/coverage.json /path/to/GIMMICK-JPN.bin
sha256sum -c /path/to/repo/docs/translation-inputs.sha256
```

All four files matched the [published checksums](translation-inputs.sha256)
when regenerated for build 019. Keep local cartridge images, IIgs ROMs,
generated assembly, and built disks outside the Git history.

## Measuring performance

Build the disk first. From its build directory, run `merlin32 -v diagnostic.s`
to create the symbol listing. The benchmark uses that listing, the disk
image, built KEGS 1.33 object files, and a local IIgs ROM. Use a separate
output directory for each run.

```sh
python3 benchmark_rc.py --build build --disk Gimmick-IIgs-Core27-Fast-019-RC.po \
  --rom /path/to/ROM --kegs /path/to/kegs/src --output captures/14mhz \
  --mode absent --speed 14 --ticks 1200
```

With `--mode absent` the probe checks standard Super Hi-Res. Use `--speed 3`
for the stock-speed setting, or `--speed 8` or `--speed 14` for the accelerated
KEGS settings. For the 60 Hz HDMI register model, use `--mode modeled --speed 48`.

The probe boots the disk and sends keyboard events through KEGS. It records
the time between game updates, time spent drawing, and checks of the
displayed frame against its source. See `performance.json` and the frame
audit in the output directory. The timings use the emulated system clock.
[Results and hardware test coverage](performance.md)

## Checking the music sampler

Build the sound probe from the repository root.

```sh
KEGS_OBJECTS=/path/to/kegs/src sh build_sound_probe.sh /tmp/gimmick-sound-probe
```

Use a KEGS working directory with the game disk and a local IIgs ROM named
`ROM`. If the disk is named `gimmick.po`, these `config.kegs` settings
mount it in SmartPort slot 7, drive 1 and provide 2 MiB of total RAM.

```ini
s7d1 = gimmick.po
g_mem_size_exp = 1966080
```

Start the probe from that directory.

```sh
GIMMICK_SOUND_COLD_BOOT=1 /tmp/gimmick-sound-probe -audio 0
```

The probe tests title entry, track selection and playback, and return to the
title. Add `GIMMICK_SOUND_EXIT_PLAYING=1` for a shorter one-track run.
[Sampler controls and implementation](SOUND_TEST_010.md)
