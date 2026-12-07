"""Build a standalone IIgs disk from the supplied assembly and local cartridge."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys

from core27_build import prepare_core27_source, validate_core27_payloads
import build_boot_image
from bank_play import bank_play
from prepare_release_assets import prepare
from split_banked import split_banked


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cartridge", required=True, type=Path)
    parser.add_argument("--merlin", default=os.environ.get("MERLIN32", "merlin32"))
    parser.add_argument("--source", type=Path, default=Path(__file__).resolve().parent)
    parser.add_argument("--translations-dir", type=Path,
                        help="directory with the four local translated assembly inputs")
    parser.add_argument("--build-dir", type=Path, default=Path("build"))
    parser.add_argument("--audio", choices=("dmc", "live", "legacy"), default="dmc")
    parser.add_argument("--core27-smooth", action="store_true", help="with --core27: paint every logical tick (may reduce game speed)")
    parser.add_argument("--core27", action="store_true", help="Core27 fast SHR/pageflipping with standard-display fallback")
    parser.add_argument("--core27-meter", action="store_true",
                        help="with --core27: include the F key toggle for FPS/FPM (off at boot)")
    parser.add_argument("--mockingboard-slot4", action="store_true",
                        help="experimental slot 4 A2Pico Sunsoft tones over Bluetooth; NES voices stay on DOC")
    parser.add_argument("--legacy-title-trace", type=Path)
    parser.add_argument("--sync-test", action="store_true",
                        help="build an ACK-dependent replay fixture")
    parser.add_argument("--bank-bytes", type=int, default=60000,
                        help="conservative source-byte bound per compiled-code bank")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.core27_smooth and not args.core27:
        parser.error("--core27-smooth requires --core27")
    if args.core27_meter and not args.core27:
        parser.error("--core27-meter requires --core27")
    if args.mockingboard_slot4 and args.audio == "legacy":
        parser.error("--mockingboard-slot4 requires --audio live or dmc")
    try:
        merlin = shutil.which(args.merlin)
        if merlin is None:
            raise ValueError("Merlin32 was not found; pass --merlin /absolute/path/to/merlin32")
        merlin = str(Path(merlin).resolve())
        source, work = args.source.resolve(), args.build_dir.resolve()
        cartridge = args.cartridge.resolve()
        if source == work:
            raise ValueError("--build-dir must be separate from the source directory")
        if not (source / "diagnostic.s").is_file():
            raise ValueError(f"no diagnostic.s in {source}")
        if args.audio == "legacy" and args.legacy_title_trace is None:
            raise ValueError("--audio legacy requires --legacy-title-trace from the reference capture")
        work.mkdir(parents=True, exist_ok=True)
        for path in source.glob("*.s"):
            shutil.copyfile(path, work / path.name)
        translations = args.translations_dir or source
        for name in ("translated.s", "intro_translated.s", "map_translated.s", "play_translated.s"):
            path = translations / name
            if not path.is_file():
                raise ValueError(f"missing {path}; see README.md for --translations-dir")
            shutil.copyfile(path, work / name)
        if args.core27:
            prepare_core27_source(work, args.core27_smooth, args.core27_meter)
        previous = Path.cwd()
        try:
            os.chdir(work)
            bank_play(work / "play_translated.s", cartridge, args.bank_bytes)
        finally:
            os.chdir(previous)
        runtime = work / "run"
        prepare(args.cartridge.resolve(), runtime, args.audio == "dmc",
                source / "prepare_audio.py")
        if args.audio == "legacy":
            subprocess.run([sys.executable, str(source / "prepare_audio.py"),
                            str(args.legacy_title_trace.resolve())], cwd=work, check=True)
        result = subprocess.run([merlin, "diagnostic.s"], cwd=work,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        (work / "assemble.log").write_text(result.stdout)
        if result.returncode:
            raise ValueError(f"assembly failed; see {work / 'assemble.log'}")
        split_banked(work / "diagnostic.bin", runtime)
        flags = {"legacy": 0, "live": 1, "dmc": 3}[args.audio]
        if args.mockingboard_slot4:
            flags |= 4
        payloads = build_boot_image.load_payloads(runtime, flags)
        if args.core27:
            validate_core27_payloads(payloads)
        boot = build_boot_image.make_boot_block(payloads, Path(merlin), flags, args.sync_test,
                                                 minimum_memory=0x171f00 if args.core27 else 0)
        output = args.output.resolve()
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_bytes(build_boot_image.make_volume(payloads, boot))
        print(f"{output}: {len(payloads)} payloads, {output.stat().st_size // 1024} KiB SmartPort image.")
        if args.mockingboard_slot4:
            print("Experimental slot 4 Mockingboard: Sunsoft tones use Bluetooth, NES voices use DOC. Relative output delay is unmeasured.")
        if args.sync_test:
            print("Replay fixture requires the KEGS probe's timing acknowledgements.")
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
