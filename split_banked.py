"""Split Merlin32's concatenated banked output into boot-loader payloads."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import struct


def split_banked(binary, directory):
    data = binary.read_bytes()
    if len(data) < 8 or data[-8:-4] != b"GBK1":
        raise ValueError("missing banked-code footer")
    resident, count, version = struct.unpack_from("<HBB", data, len(data) - 4)
    if not count or version != 1 or not 0 < resident <= 0xc000:
        raise ValueError("invalid resident code/footer")
    records_start = len(data) - 8 - count * 5
    records = data[records_start:-8]
    directory.mkdir(parents=True, exist_ok=True)
    cursor = resident
    payloads = []
    (directory / "diagnostic.bin").write_bytes(data[:resident])
    seen = set()
    for bank, offset, size in struct.iter_unpack("<BHH", records):
        if bank < 0x11 or bank > 0x7f or bank in seen or offset or not size or cursor + size > records_start:
            raise ValueError("invalid compiled-code bank")
        seen.add(bank)
        body = data[cursor:cursor + size]
        cursor += size
        filename = f"bank-{bank:02x}.bin"
        (directory / filename).write_bytes(body)
        payloads.append(dict(file=filename, address=bank << 16, size=size, sha256=sha256(body).hexdigest()))
    if cursor != records_start:
        raise ValueError("bank sizes do not match the assembled output")
    layout = dict(schema="gimmick-banked-code-v1", resident_size=resident, payloads=payloads)
    (directory / "code-layout.json").write_text(json.dumps(layout, indent=2) + "\n")
    print(f"Resident {resident} bytes; compiled {sum(p['size'] for p in payloads)} bytes "
          f"in {len(payloads)} banks; RAM through ${max(seen):02x}FFFF.")
    return layout


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    split_banked(args.binary, args.directory)
