"""Build a standalone SmartPort boot image from locally built Gimmick assets."""
import argparse
import hashlib
import json
import math
import shutil
import struct
import subprocess
from dataclasses import dataclass
from pathlib import Path
from tempfile import TemporaryDirectory

BLOCK = 512
TOTAL_BLOCKS = 1600
FIRST_PAYLOAD = 8
ENTRY_SIZE = 39
PAYLOADS = (
    ("diagnostic.bin", "GAME.CODE", 0x022000, None),
    ("title-bank.bin", "TITLE.DATA", 0x038000, 8192),
    ("packed-chr.bin", "GRAPHICS", 0x040000, 262144),
    ("doc-frames.bin", "TITLE.AUDIO", 0x080000, 4500),
    ("map-bank.bin", "MAP.DATA", 0x098000, 8192),
    ("fixed-bank.bin", "FIXED.DATA", 0x09E000, 8192),
    ("prg.bin", "CART.PRG", 0x0A0000, 262144),
)


@dataclass(frozen=True)
class Payload:
    name: str
    address: int
    data: bytes
    file_type: int = 0x06

    @property
    def blocks(self):
        return math.ceil(len(self.data) / BLOCK)


AUDIO_PAYLOADS = (
    ("doc-periods.bin", "DOC.PERIODS", 0x082000, 8192),
    ("doc-apu-waves.bin", "DOC.APU.WAVES", 0x084000, 0x2D00),
)


DMC_PAYLOADS = (
    ("doc-dmc-index.bin", "DOC.DMC.INDEX", 0x100000, None),
    ("doc-dmc-waves.bin", "DOC.DMC.WAVES", 0x102000, None),
)


def load_payloads(directory, audio_flags=0):
    # The live driver reads cartridge music directly. The captured legacy
    # title track is required only when live audio is disabled.
    files = [item for item in PAYLOADS
             if item[0] != "doc-frames.bin" or not audio_flags]
    if audio_flags & 1:
        files.extend(AUDIO_PAYLOADS)
    if audio_flags & 2:
        files.extend(DMC_PAYLOADS)
    result = []
    for filename, name, address, length in files:
        data = (directory / filename).read_bytes()
        if length is not None and len(data) != length:
            raise ValueError(f"{filename} must be {length} bytes")
        if filename == "diagnostic.bin" and not 0 < len(data) <= 0xC000:
            raise ValueError("game code exceeds the space before the nametables")
        if not data or address % BLOCK:
            raise ValueError(f"invalid payload {filename}")
        if filename == "doc-dmc-index.bin" and (not data.startswith(b"DMC1") or len(data) > 8192):
            raise ValueError("invalid DOC DMC index")
        if filename == "doc-dmc-waves.bin" and len(data) > 0xE000:
            raise ValueError("DOC DMC wave data exceeds bank $10")
        result.append(Payload(name, address, data))
    layout_path = directory / "code-layout.json"
    if layout_path.exists():
        layout = json.loads(layout_path.read_text())
        if layout.get("schema") != "gimmick-banked-code-v1":
            raise ValueError("invalid compiled-code layout")
        seen = set()
        for entry in layout["payloads"]:
            address = entry["address"]
            filename = entry["file"]
            if (not 0x110000 <= address <= 0x7f0000 or address & 0xffff or
                    address in seen or filename != f"bank-{address >> 16:02x}.bin"):
                raise ValueError("invalid compiled-code address/filename")
            seen.add(address)
            data = (directory / filename).read_bytes()
            if (not 0 < len(data) <= 65536 or len(data) != entry["size"] or
                    hashlib.sha256(data).hexdigest() != entry["sha256"]):
                raise ValueError(f"invalid compiled-code payload {filename}")
            result.append(Payload(f"CODE.BANK{address >> 16:02X}", address, data))
    if len(result) > 51:
        raise ValueError("boot volume directory supports at most 51 payloads")
    return result


def make_boot_block(payloads, merlin, audio_flags=0, sync_test=False, minimum_memory=0):
    high_memory = max(minimum_memory, 0x101F00 if audio_flags & 2 else 0x0F1F00,
                      max(p.address & 0xff0000 for p in payloads) + 0x1f00)
    config = (f"BootAudio equ {audio_flags}\n"
              f"BootSyncTest equ {int(sync_test)}\n"
              f"BootHighMemory equ ${high_memory:06x}\n")
    layout = config + "".join(
        f"         db ${p.address >> 16:02x}\n"
        f"         dw ${p.address & 0xffff:04x},{p.blocks}\n"
        for p in payloads
    ) + "         db 0\n"
    with TemporaryDirectory(prefix="gimmick-boot-") as temp:
        temp = Path(temp)
        shutil.copyfile(Path(__file__).with_name("boot.s"), temp / "boot.s")
        (temp / "boot_layout.s").write_text(layout)
        built = subprocess.run([str(merlin), "boot.s"], cwd=temp,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if built.returncode:
            raise RuntimeError(built.stdout)
        result = (temp / "boot.bin").read_bytes()
    if not 1 < len(result) <= BLOCK or result[0] != 1:
        raise ValueError(f"invalid boot block, {len(result)} bytes")
    return result


def make_system_launcher(boot):
    """A real ProDOS SYS entry that hands off to this disk's own bootstrap.

    ProDOS loads SYS files at $2000; $BF30 identifies the last accessed
    slot/drive. Copy the embedded boot block to the ROM's usual $0800
    buffer, then enter it at $0801 with that unit still in X.
    """
    if not 1 < len(boot) <= BLOCK or boot[0] != 1:
        raise ValueError("SYS launcher requires the disk's one-block bootstrap")
    # SEI; LDX $BF30; LDY #0
    # loop: LDA $2018,Y; STA $0800,Y; LDA $2118,Y; STA $0900,Y
    #       INY; BNE loop; JMP $0801
    entry = bytes.fromhex("78 AE 30 BF A0 00 B9 18 20 99 00 08 "
                          "B9 18 21 99 00 09 C8 D0 F1 4C 01 08")
    return entry + boot.ljust(BLOCK, b"\0")


def make_volume(payloads, boot):
    # CoGS Image Manager recognizes a SYS entry in addition to a valid
    # block-zero header. Keep the actual boot layout and its payloads
    # unchanged; this extra file is a usable alternate entry, not an OS alias.
    files = [*payloads, Payload("GIMMICK.SYSTEM", 0x2000,
                               make_system_launcher(boot), 0xFF)]
    if len(files) > 51:
        raise ValueError("boot volume directory supports at most 51 files")
    index_blocks = sum(0 if p.blocks == 1 else 1 if p.blocks <= 256
                       else 1 + math.ceil(p.blocks / 256) for p in files)
    needed = FIRST_PAYLOAD + sum(p.blocks for p in files) + index_blocks
    total_blocks = max(TOTAL_BLOCKS, math.ceil(needed / 128) * 128)
    if total_blocks > 4096:
        raise ValueError("payloads exceed the single-bitmap 2 MiB boot volume")
    image = bytearray(BLOCK * total_blocks)
    image[:len(boot)] = boot

    def put16(offset, value):
        struct.pack_into("<H", image, offset, value)

    def write_index(index_block, pointers):
        for index, pointer in enumerate(pointers):
            image[index_block * BLOCK + index] = pointer & 255
            image[index_block * BLOCK + 256 + index] = pointer >> 8

    for block in range(2, 6):
        put16(block * BLOCK, block - 1 if block > 2 else 0)
        put16(block * BLOCK + 2, block + 1 if block < 5 else 0)
    header = 2 * BLOCK + 4
    volume = b"GIMMICK.IIGS"
    image[header] = 0xF0 | len(volume)
    image[header + 1:header + 1 + len(volume)] = volume
    image[header + 0x1E:header + 0x21] = bytes([0xC3, ENTRY_SIZE, 13])
    put16(header + 0x21, len(files))
    put16(header + 0x23, 6)
    put16(header + 0x25, total_blocks)

    data_block = FIRST_PAYLOAD
    index_block = FIRST_PAYLOAD + sum(p.blocks for p in files)
    for number, payload in enumerate(files, 1):
        start = data_block * BLOCK
        image[start:start + len(payload.data)] = payload.data
        blocks = list(range(data_block, data_block + payload.blocks))
        data_block += payload.blocks
        indexes = 0
        if payload.blocks == 1:
            storage, key = 1, blocks[0]
        elif payload.blocks <= 256:
            storage, key = 2, index_block
            write_index(index_block, blocks)
            index_block += 1
            indexes = 1
        else:
            storage, key = 3, index_block
            index_block += 1
            saplings = []
            for start in range(0, len(blocks), 256):
                saplings.append(index_block)
                write_index(index_block, blocks[start:start + 256])
                index_block += 1
            write_index(key, saplings)
            indexes = 1 + len(saplings)
        entry = (2 + number // 13) * BLOCK + 4 + (number % 13) * ENTRY_SIZE
        name = payload.name.encode("ascii")
        image[entry] = (storage << 4) | len(name)
        image[entry + 1:entry + 1 + len(name)] = name
        image[entry + 0x10] = payload.file_type
        put16(entry + 0x11, key)
        put16(entry + 0x13, payload.blocks + indexes)
        image[entry + 0x15:entry + 0x18] = len(payload.data).to_bytes(3, "little")
        image[entry + 0x1E] = 1
        put16(entry + 0x1F, payload.address & 0xFFFF)
        put16(entry + 0x25, 2)

    if index_block > total_blocks:
        raise ValueError("payloads exceed the volume capacity")
    for block in range(index_block, total_blocks):
        image[6 * BLOCK + block // 8] |= 0x80 >> (block % 8)
    return image


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--merlin", required=True, type=Path)
    parser.add_argument("--runtime", type=Path, default=Path("run"))
    parser.add_argument("--live-audio", action="store_true")
    parser.add_argument("--dmc", action="store_true", help="load original DMC samples and enable live sound")
    parser.add_argument("--sync-test", action="store_true", help="require the KEGS replay acknowledgement")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    flags = 3 if args.dmc else int(args.live_audio)
    payloads = load_payloads(args.runtime, flags)
    boot = make_boot_block(payloads, args.merlin.resolve(), flags, args.sync_test)
    args.output.write_bytes(make_volume(payloads, boot))
    print(f"{args.output}: {args.output.stat().st_size // BLOCK} blocks, {len(payloads)} boot payloads.")


if __name__ == "__main__":
    main()
