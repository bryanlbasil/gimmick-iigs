"""Build the DOC waveform pages for the cartridge's NES APU voices.

Output contains no song data. The native driver supplies period, gate,
envelope, and duty on every game tick.
"""
from pathlib import Path


def pulse(duty):
    # Recenter a NES 1/8, 1/4, 1/2, or 3/4 pulse around DOC's $80 silence.
    # Keep a fixed swing of 128 at every duty; zero terminates a DOC wave.
    return bytes([256 - duty // 2] * duty + [128 - duty // 2] * (256 - duty))


def triangle():
    return bytes(68 + 8 * step for step in (*range(15, -1, -1), *range(16)) for _ in range(8))


def noise(size, tap):
    # Short mode commonly enters a balanced 93-step orbit after long noise.
    # Seed 1 selects the unique sparse orbit; $00A1 is representative.
    lfsr = 0xA1 if tap == 6 else 1
    result = bytearray()
    for _ in range(size):
        result.append(84 if lfsr & 1 else 172)
        feedback = (lfsr ^ (lfsr >> tap)) & 1
        lfsr = (lfsr >> 1) | (feedback << 14)
    return result


if __name__ == "__main__":
    waves = b"".join(pulse(duty) for duty in (32, 64, 128, 192))
    waves += triangle() + noise(8192, 1) + noise(2048, 6)
    assert len(waves) == 0x2d00 and 0 not in waves
    Path("run/doc-apu-waves.bin").write_bytes(waves)
