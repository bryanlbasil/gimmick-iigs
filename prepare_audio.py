"""Convert 500 frames of captured 5B tone settings into DOC register values."""
import csv
import math
import sys
from pathlib import Path

state = [0] * 16
output = bytearray()
frame = -1
def finish(frame):
    if not 360 <= frame < 860:
        return
    for voice in range(3):
        period = (state[voice * 2] | (state[voice * 2 + 1] & 15) << 8) + 1
        frequency = round(1789773 / (32 * period) / (894886 / 34 / 131072))
        volume = state[8 + voice] & 15
        gain = round(100 * math.pow(10, (volume - 15) / 10)) if volume else 0
        if frequency > 65535 or state[7] & (1 << voice):
            gain = 0
        output.extend(min(65535, frequency).to_bytes(2, "little"))
        output.append(gain)
with Path(sys.argv[1]).open(newline="") as stream:
    for row in csv.reader(stream):
        if row[0] == "frame":
            finish(frame)
            frame = int(row[1])
        elif row[0] == "audio":
            register, value = (int(s, 16) for s in row[5:7])
            state[register] = value
finish(frame)
assert len(output) == 4500
Path("run/doc-frames.bin").write_bytes(output)

# Register-period to DOC-frequency table for live Sunsoft tone playback.
periods = [0] + [min(65535, round(278528 / (period + 1))) for period in range(1, 4096)]
Path("run/doc-periods.bin").write_bytes(b"".join(p.to_bytes(2, "little") for p in periods))
