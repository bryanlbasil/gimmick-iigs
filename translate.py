"""Translate bounded Gimmick routines for the native startup probe."""
import hashlib
import re
import sys
from pathlib import Path

source, rom = map(Path, sys.argv[1:])
image = rom.read_bytes()
if hashlib.sha256(image).hexdigest() != "1b1e40c9b0096a5bcbeea178fa0904fa7debb3c11ece41cdcb417173d38c368d":
    raise ValueError("Expected the verified Japanese ROM")

# Includes the two logical $8000 entry points and the first title palette queue.
ranges = {
    3: [(0x2000, 0x2003), (0x200c, 0x2077)],
    13: [(0x2000, 0x20c6), (0x213c, 0x2185), (0x2191, 0x219a), (0x21ee, 0x2220), (0x27e2, 0x2841), (0x304f, 0x3081)],
    14: [(0x0000, 0x0003), (0x1320, 0x139c)],
    15: [(0x20b4, 0x20ee), (0x2135, 0x2152), (0x2156, 0x226d), (0x3285, 0x3296), (0x332e, 0x3370), (0x339c, 0x33a8), (0x342f, 0x3468)],
}
targets = {
    (3, "$800c"): "B3_200c",
    (13, "$87e2"): "B13_27e2",
    (13, "$f35b"): "B15_335b",
    (13, "$f285"): "B15_3285",
    (13, "$904f"): "B13_304f",
    (13, "$8171"): "B13_2171",
    (13, "$80de"): "MenuIdle",
    (13, "$f29f"): "WaitVideoEdge",
    (13, "$81ee"): "B13_21ee",
    (13, "$f296"): "WaitVideoEdge",
    (13, "$f32e"): "B15_332e",
    (13, "$f42f"): "B15_342f",
    (14, "$9320"): "B14_1320",
    (14, "$f296"): "WaitVideoEdge",
    (14, "$f35b"): "B15_335b",
    (14, "$f32e"): "B15_332e",
    (15, "$e156"): "B15_2156",
    (15, "$e238"): "B15_2238",
    (15, "$f296"): "WaitVideoEdge",
    (15, "$f29f"): "WaitVideoEdge",
    (15, "$f360"): "B15_3360",
    (15, "$f32e"): "B15_332e",
    (15, "$f44e"): "B15_344e",
    (15, "$f434"): "B15_3434",
    (15, "$f39c"): "B15_339c",
}
shims = {
    ("stx", "$8000"): ["pha", "txa", "jsl $020000+FME7_Select", "pla"],
    ("sty", "$2007"): ["pha", "tya", "jsr PPUData", "pla"],
    ("lda", "$e98e,x"): ["ldal $09e98e,x"],
    ("lda", "$e9aa,x"): ["ldal $09e9aa,x"],
    ("lda", "$f1bc,x"): ["ldal $09f1bc,x"],
    ("sta", "$8000"): ["jsl $020000+FME7_Select"],
    ("sta", "$a000"): ["jsl $020000+FME7_Write"],
    ("sta", "$4015"): ["sta APUEnable"],
    ("sta", "$4010"): ["sta DMCControl"],
    ("sta", "$4000"): ["sta Pulse1"],
    ("sta", "$4004"): ["sta Pulse2"],
    ("sta", "$4008"): ["sta Triangle"],
    ("sta", "$400c"): ["sta Noise"],
    ("stx", "$c000"): ["stx SoundSelect"],
    ("sta", "$e000"): ["phx", "ldx SoundSelect", "sta SoundRegs,x", "plx"],
    ("lda", "$2002"): ["jsr PPUStatus"],
    ("sta", "$2006"): ["jsr PPUAddress"],
    ("sty", "$2006"): ["pha", "tya", "jsr PPUAddress", "pla"],
    ("lda", "$9546,x"): ["ldal $099546,x"],
    ("lda", "$819a,x"): ["ldal $03819a,x"],
    ("sta", "$2007"): ["jsr PPUData"],
    ("lda", "$9b9b,x"): ["ldal $039b9b,x"],
    ("lda", "$9b9c,x"): ["ldal $039b9c,x"],
    ("lda", "($00),y"): ["lda [$00],y"],
}
# The 65816 has no absolute-long,Y opcode. The table is read with DBR=$03
# temporarily, preserving the zero-page pointer writes around the reads.
for address in ("$9081", "$9082", "$8220", "$8221", "$f370"):
    shims["lda", address + ",y"] = [
        "phb", "lda #9" if address == "$f370" else "lda #3", "pha", "plb", f"lda {address},y", "plb",
    ]

output = []
for bank, spans in ranges.items():
    lines = (source / f"GIMMICK-JPN{bank}.asm").read_text().splitlines()
    found = set()
    for line in lines:
        match = re.match(r"B\d+_([0-9a-f]{4}):\s*(.*?)(?:\s*;.*)?$", line)
        if not match:
            continue
        offset, text = match.groups()
        address = int(offset, 16)
        if not any(start <= address < stop for start, stop in spans):
            continue
        found.add(address)
        if (bank, address) == (15, 0x3289):
            code = ["phx", "tyx", "sta $56,x", "plx"]  # STA $0056,Y in NES RAM
        else:
            op, _, operand = text.partition(" ")
            if not operand and "\t" in op:
                op, operand = op.split("\t", 1)
            operand = re.sub(r"\s+", "", operand)
            if operand == "B13_2185":
                operand = "B13_2191"
            if op in {"jmp", "jsr"}:
                operand = targets[bank, operand]
            if op == "asl" and operand == "a":
                operand = ""
            if re.match(r"\$(01|02|03|04|05|06|07)[0-9a-f]{2}(,|$)", operand):
                operand = "GameRAM+" + operand
            code = shims.get((op, operand), [f"{op} {operand}".rstrip()])
            if (bank, address) in {(13, 0x2042), (13, 0x2066), (13, 0x2210), (13, 0x3071), (13, 0x283e)}:
                code = ["lda #3", "sta $02", *code]
            if (bank, address) == (14, 0x135a):
                code = ["lda #9", "sta $02", *code]
        output.append(f"B{bank}_{offset}")
        output.extend(f"         {instruction}" for instruction in code)
    if any(start not in found for start, _ in spans):
        raise ValueError(f"Missing entry in bank {bank}")
    if bank == 13:
        output.insert(output.index("B13_21ee"), "         rts")
        # Return after the first intro nametable upload.
        output.insert(output.index("B13_304f"), "         rts")

    if bank == 14:
        output.append("         rts")
    if bank == 15:
        output.insert(output.index("B15_2135"), "         rts")
        output.insert(output.index("B15_3285"), "         rts")

Path("translated.s").write_text("\n".join(output) + "\n")
bank_start = 16 + 0x1b * 8192
Path("run/title-bank.bin").write_bytes(image[bank_start:bank_start + 8192])

for bank, filename in ((0x1c, "map-bank.bin"), (0x1f, "fixed-bank.bin")):
    start = 16 + bank * 8192
    Path("run", filename).write_bytes(image[start:start + 8192])
