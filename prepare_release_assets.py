"""Extract runtime data from a matching Japanese Famicom cartridge image."""
import argparse
from hashlib import sha256
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

import prepare_apu
import prepare_dmc

CARTRIDGE_SHA256 = "1b1e40c9b0096a5bcbeea178fa0904fa7debb3c11ece41cdcb417173d38c368d"


def prepare(cartridge, output, dmc=True, audio_generator=None):
    image = cartridge.read_bytes()
    if sha256(image).hexdigest() != CARTRIDGE_SHA256:
        raise ValueError("expected the verified Japanese iNES cartridge; see README.md")
    prg = prepare_dmc.load_prg(image)
    chr_data = image[16 + len(prg):]
    if len(chr_data) != 0x20000:
        raise ValueError("expected 128 KiB of CHR data")
    output.mkdir(parents=True, exist_ok=True)
    (output / "prg.bin").write_bytes(prg)
    for bank, name in ((0x1B, "title-bank.bin"), (0x1C, "map-bank.bin"),
                       (0x1F, "fixed-bank.bin")):
        (output / name).write_bytes(prg[bank * 8192:(bank + 1) * 8192])
    packed = bytearray()
    for start in range(0, len(chr_data), 16):
        for row in range(8):
            low, high = chr_data[start + row], chr_data[start + row + 8]
            pixels = [((low >> bit) & 1) | (((high >> bit) & 1) << 1)
                      for bit in range(7, -1, -1)]
            packed.extend(pixels[i] * 16 + pixels[i + 1] for i in range(0, 8, 2))
    (output / "packed-chr.bin").write_bytes(packed)
    # Generate the audio lookup tables with a frame-only trace.
    audio_generator = audio_generator or Path(__file__).with_name("prepare_audio.py")
    with TemporaryDirectory(prefix="gimmick-periods-") as temporary:
        temporary = Path(temporary)
        (temporary / "run").mkdir()
        trace = temporary / "empty-title.csv"
        trace.write_text("".join(f"frame,{frame}\n" for frame in range(359, 861)))
        subprocess.run([sys.executable, str(audio_generator.resolve()), str(trace)],
                       cwd=temporary, check=True)
        shutil.copyfile(temporary / "run/doc-periods.bin", output / "doc-periods.bin")
    waves = b"".join(prepare_apu.pulse(duty) for duty in (32, 64, 128, 192))
    waves += prepare_apu.triangle() + prepare_apu.noise(8192, 1) + prepare_apu.noise(2048, 6)
    if len(waves) != 0x2D00 or 0 in waves:
        raise ValueError("invalid generated DOC waveform table")
    (output / "doc-apu-waves.bin").write_bytes(waves)
    if dmc:
        bundle = prepare_dmc.build(prg, "all", 32, 0x4800)
        (output / "doc-dmc-index.bin").write_bytes(bundle.index)
        (output / "doc-dmc-waves.bin").write_bytes(bundle.waves)
        print(f"Prepared {len(bundle.records)} DMC descriptors.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cartridge", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--no-dmc", action="store_true")
    args = parser.parse_args()
    try:
        prepare(args.cartridge, args.output, not args.no_dmc)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{error}\n")
