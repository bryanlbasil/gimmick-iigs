#!/usr/bin/env python3
"""Generate optional DOC one-shot samples from the verified Gimmick! cartridge."""

import argparse
from collections import defaultdict
from dataclasses import dataclass
from hashlib import sha256
from pathlib import Path
import struct


DOC_SIZE = 65536
PRG_BANK_SIZE = 8192
PRG_SHA256 = "acc04b5e1092a9c6f5d33e86033f31b9ee55c7f367ba04bf1e5724e7603305aa"
DMC_TABLE_START = 7 * PRG_BANK_SIZE + 0x1D67
DMC_TABLE_END = 7 * PRG_BANK_SIZE + 0x1EE8
DMC_PERIODS = (428, 380, 340, 320, 286, 254, 226, 214,
               190, 160, 142, 128, 106, 84, 72, 54)
STAGE1_PAYLOADS = {(0x44, 0x00, 0x3F, 0x0F), (0x00, 0x5C, 0x30, 0x0D)}


@dataclass(frozen=True)
class Bundle:
    address: int
    waves: bytes
    records: tuple
    oscillators: int
    decimation_counts: dict

    @property
    def index(self):
        header = struct.pack("<4sHHHBB", b"DMC1", self.address,
                             len(self.waves), len(self.records), 9,
                             self.oscillators)
        return header + b"".join(bytes(row) for row in self.records)


def load_prg(image):
    if len(image) < 16 or image[:4] != b"NES\x1a":
        raise ValueError("input is not an iNES cartridge image")
    if image[7] & 0x0C == 0x08:
        raise ValueError("expected an iNES 1.0 image")
    mapper = (image[6] >> 4) | (image[7] & 0xF0)
    if mapper != 69 or image[4] != 16:
        raise ValueError("expected mapper 69 with 256 KiB of PRG")
    start = 16 + (512 if image[6] & 4 else 0)
    end = start + image[4] * 16384
    if len(image) != end + image[5] * 8192:
        raise ValueError("image length does not match its iNES header")
    prg = image[start:end]
    if sha256(prg).hexdigest() != PRG_SHA256:
        raise ValueError("PRG digest does not match the verified Japanese cartridge")
    return prg


def descriptors(prg):
    table = prg[DMC_TABLE_START:DMC_TABLE_END]
    if len(table) != 77 * 5:
        raise ValueError("incomplete bank 7 DMC descriptor table")
    rows = tuple(struct.iter_unpack("5B", table))
    if len(set(rows)) != len(rows):
        raise ValueError("duplicate bank 7 DMC descriptor")
    for rate, dac, address, length, bank in rows:
        size = length * 16 + 1
        if rate >= len(DMC_PERIODS) or dac >= 128 or not 0x0C <= bank <= 0x0F:
            raise ValueError("unsupported bank 7 DMC descriptor")
        if address * 64 + size > PRG_BANK_SIZE or bank * PRG_BANK_SIZE + address * 64 + size > len(prg):
            raise ValueError("DMC payload crosses its mapped PRG bank")
    return rows


def decode_dac(data, initial):
    """Expand the DPCM stream into one 7-bit DAC level per NES DMC bit."""
    level = initial
    values = []
    for value in data:
        for bit in range(8):
            step = 2 if value & (1 << bit) else -2
            if 0 <= level + step <= 127:
                level += step
            values.append(level)
    return values


def doc_pcm(levels, decimation):
    """Average successive DAC steps, then map 0..127 into DOC bytes 1..255."""
    wave = bytearray()
    for pos in range(0, len(levels), decimation):
        group = levels[pos : pos + decimation]
        wave.append(1 + (2 * sum(group) + len(group) // 2) // len(group))
    return bytes(wave)


def wave_size(level_count, decimation):
    sample_count = (level_count + decimation - 1) // decimation
    return max(256, 1 << sample_count.bit_length())  # Includes a zero end marker.


def doc_frequency(period, decimation, size, oscillators):
    # Resolution 7 gives useful precision even after dropping DMC bits.
    # The NES CPU clock is twice the IIgs DOC scan rate (28.63636 MHz / 32).
    numerator = 2 * (oscillators + 2) * ((1 << 24) // size)
    denominator = period * decimation
    frequency = (numerator + denominator // 2) // denominator
    if not 0 < frequency <= 0xFFFF:
        raise ValueError("DMC playback rate does not fit a DOC frequency word")
    return frequency


def build(prg, profile, oscillators, doc_floor):
    if not 1 <= oscillators <= 32:
        raise ValueError("DOC oscillator count must be between 1 and 32")
    if not 0 <= doc_floor < DOC_SIZE or doc_floor & 255:
        raise ValueError("DOC floor must be a 256-byte boundary in DOC RAM")
    rows = descriptors(prg)
    if profile == "stage1":
        rows = tuple(row for row in rows if row[1:] in STAGE1_PAYLOADS)
        if {row[1:] for row in rows} != STAGE1_PAYLOADS:
            raise ValueError("missing opening-stage sample descriptors")
    elif profile != "all":
        raise ValueError(f"unknown DMC profile: {profile}")

    rates = defaultdict(list)
    for rate, *payload in rows:
        rates[tuple(payload)].append(DMC_PERIODS[rate])
    factors = {key: 2 if profile == "stage1" else 8 for key in rates}

    def size_of(key):
        length = key[2]
        return wave_size((length * 16 + 1) * 8, factors[key])

    if profile == "all":
        # Give up bandwidth on the highest pitched waves first. Their
        # remaining sample rate stays higher than other waves at the same ratio.
        for key in sorted(rates, key=lambda k: (max(rates[k]), -size_of(k), k)):
            if sum(map(size_of, rates)) <= DOC_SIZE - doc_floor:
                break
            factors[key] = 16

    # Descending powers of two fit back to back while preserving alignment.
    address = DOC_SIZE
    placements = {}
    for key in sorted(rates, key=lambda k: (-size_of(k), k)):
        size = size_of(key)
        address -= size
        if address < doc_floor:
            raise ValueError("sample waves do not fit above the requested DOC floor")
        if address % size:
            raise ValueError("sample wave is not aligned for its DOC size")
        placements[key] = (address, size)

    waves = bytearray(DOC_SIZE - address)
    for key, (location, size) in placements.items():
        dac, address_register, length_register, bank = key
        start = bank * PRG_BANK_SIZE + address_register * 64
        length = length_register * 16 + 1
        decoded = doc_pcm(decode_dac(prg[start:start + length], dac), factors[key])
        if len(decoded) >= size:
            raise ValueError("sample wave has no space for its DOC end marker")
        offset = location - address
        waves[offset:offset + len(decoded)] = decoded

    records = []
    for row in sorted(rows):
        key = row[1:]
        location, size = placements[key]
        size_register = ((size.bit_length() - 9) << 3) | 7
        frequency = doc_frequency(DMC_PERIODS[row[0]], factors[key], size, oscillators)
        records.append((*row, location >> 8, size_register, frequency & 255, frequency >> 8))

    counts = {factor: sum(value == factor for value in factors.values())
              for factor in sorted(set(factors.values()))}
    return Bundle(address, bytes(waves), tuple(records), oscillators, counts)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cartridge", type=Path)
    parser.add_argument("output_directory", type=Path)
    parser.add_argument("--profile", choices=("stage1", "all"), default="stage1")
    parser.add_argument("--oscillators", type=int, default=32)
    parser.add_argument("--doc-floor", type=lambda s: int(s, 0), default=0x4800)
    args = parser.parse_args()
    try:
        bundle = build(load_prg(args.cartridge.read_bytes()), args.profile,
                       args.oscillators, args.doc_floor)
        args.output_directory.mkdir(parents=True, exist_ok=True)
        (args.output_directory / "doc-dmc-waves.bin").write_bytes(bundle.waves)
        (args.output_directory / "doc-dmc-index.bin").write_bytes(bundle.index)
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    counts = ", ".join(f"{count} at {factor}:1" for factor, count in bundle.decimation_counts.items())
    print(f"{args.profile}: {len(bundle.records)} descriptors; {counts}; "
          f"{len(bundle.waves)} DOC bytes at ${bundle.address:04x}–$ffff.")


if __name__ == "__main__":
    main()
