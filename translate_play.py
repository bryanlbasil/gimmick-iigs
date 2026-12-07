"""Translate discovered cartridge instructions into native 65816 assembly.

The reference trace discovers code and dynamic branches. The game runs from
its own ROM data and live IIgs RAM and input, without replaying reference RAM.
"""
import struct
import sys
import hashlib
import json
from collections import defaultdict
from pathlib import Path

from py65.devices.mpu6502 import MPU

trace, cartridge, *additional_traces = map(Path, sys.argv[1:])
rom = cartridge.read_bytes()[16:16 + 0x40000]
Path("run/prg.bin").write_bytes(rom)
instructions = {}
edges = defaultdict(set)
dispatch = defaultdict(dict)
substitutes = {
    0xf051: "Select8000",
    0xf285: "B15_3285",
    0xf296: "GameplayVBL",
    0xf29f: "GameplayVBLInitOAM",
}
def rom_byte(bank, address):
    return rom[bank * 8192 + (address & 8191)]

for trace_path in (trace, *additional_traces):
    if trace_path.suffix == ".json":
        graph = json.loads(trace_path.read_text())
        if (graph.get("schema") != "gimmick-native-coverage-v1" or
            graph.get("cartridge_sha256") != hashlib.sha256(cartridge.read_bytes()).hexdigest() or
            graph.get("prg_sha256") != hashlib.sha256(rom).hexdigest()):
            raise ValueError("coverage graph does not match this cartridge")
        for bank, pc in graph["nodes"]:
            if not 0 <= bank < 32 or not 0 <= pc <= 0xffff:
                raise ValueError("invalid coverage node")
            instructions[bank, pc] = rom_byte(bank, pc)
        for bank, pc, targets in graph["edges"]:
            edges[bank, pc].update(tuple(target) for target in targets)
        for bank, pc, mapping in graph["dispatch"]:
            for selector, target_bank, target_pc in mapping:
                target = target_bank, target_pc
                old = dispatch[bank, pc].setdefault(selector, target)
                if old != target:
                    raise ValueError(((bank, pc), selector, old, target))
        continue
    previous = None
    sound_trace = trace_path.name == "audio.bin" or (
        trace_path.name.startswith("audio-") and trace_path.suffix == ".bin")
    active = sound_trace
    interrupt = False
    skip_subroutine = False
    table_call = None
    for frame, pc, bank, opcode, acc, x, y, stack in struct.iter_unpack("<HHBBBBBB", trace_path.read_bytes()):
        if frame < 1322 and not sound_trace:
            continue
        if pc in (0xe9c6, 0xeae9):
            interrupt = True
        if interrupt:
            if opcode == 0x40:
                interrupt = False
            continue
        if not active and pc != 0xe26d:
            continue
        active = True
        if pc in substitutes:
            skip_subroutine = True
        if skip_subroutine:
            if opcode == 0x60:
                skip_subroutine = False
            continue
        if table_call is not None and not 0xf319 <= pc <= 0xf32b:
            origin, selector = table_call
            old = dispatch[origin].setdefault(selector, (bank, pc))
            if old != (bank, pc):
                raise ValueError((origin, selector, old, (bank, pc)))
            table_call = None
            previous = None
        if 0xf319 <= pc <= 0xf32b:
            if pc == 0xf319:
                table_call = (previous, acc)
            continue
        key = bank, pc
        assert opcode == rom_byte(*key), key
        instructions[key] = opcode
        if previous:
            edges[previous].add(key)
        previous = key

def label(key):
    return "Play_%02X_%04X" % key

def destination(key, bank, address):
    found = [target for target in edges[key] if target[1] == address]
    if len(found) == 1:
        return label(found[0])
    local = (31 if address >= 0xe000 else bank, address)
    return label(local) if local in instructions else miss(*key)

def indirect_bank_guard(bank, address, skip):
    """Match the physical cartridge bank as well as an indirect target PC."""
    if address >= 0xe000:
        if bank != 31:
            raise ValueError(("indirect fixed-bank target", bank, address))
        return []
    if address >= 0x8000:
        source, mask = "FME7_PRG+%d" % ((address - 0x8000) >> 13), 0x1f
    elif address >= 0x6000:
        # Bit 6 selects RAM/open bus, which cannot execute this ROM node.
        source, mask = "FME7_PRG6000", 0x5f
    else:
        raise ValueError(("indirect target outside cartridge windows", bank, address))
    return [f"lda {source}", f"and #${mask:02x}",
            f"cmp #${bank:02x}", f"bne {skip}"]

def miss(bank, pc):
    faults.add((bank, pc))
    return "Fault_%02X_%04X" % (bank, pc)

faults = set()
opposites = dict(zip(("bcc", "bcs", "beq", "bne", "bpl", "bmi", "bvc", "bvs"),
                     ("bcs", "bcc", "bne", "beq", "bmi", "bpl", "bvs", "bvc")))
lengths = dict(imp=1, acc=1, imm=2, zpg=2, zpx=2, zpy=2, iny=2, inx=2, rel=2,
               abs=3, abx=3, aby=3, ind=3)
keys = sorted(instructions)
out = []
for i, (bank, pc) in enumerate(keys):
    key = bank, pc
    op, mode = MPU.disassemble[instructions[key]]
    op = op.lower()
    length = lengths[mode]
    operand = sum(rom_byte(bank, pc + j) << (8 * (j - 1)) for j in range(1, length))
    index = {"abx": "x", "aby": "y", "zpx": "x", "zpy": "y"}.get(mode)
    suffix = "," + index if index else ""
    out.append(label(key))
    if key == (0x1e, 0x8f46):
        # Original room uploader, just after the initial VBL wait.
        out.append("         jsr PlayRoomLoadPause")
    if key == (0x1c, 0x9383):
        # Map upload crosses an NMI before its OAM staging is complete.
        out.append("         jsr PlayMapLoadPause")
    if key in ((0x1c, 0x9320), (0x1c, 0x9508)):
        # Explicit scene boundaries avoid treating bank1C death code as a map.
        out.append("         jsr " + ("SceneMapBegin" if key[1] == 0x9320 else "SceneMapEnd"))
    if key in ((0x1b, 0x8003), (0x1b, 0x8199)):
        out.append("         jsr " + ("SceneTitleBegin" if key[1] == 0x8003 else "SceneTitleEnd"))
    if key in ((0x1a, 0x8000), (0x1c, 0x8003), (0x1f, 0xe12a)):
        hook = ("EndingBeginGood" if key == (0x1a, 0x8000) else
                "EndingBeginBad" if key == (0x1c, 0x8003) else "EndingEnd")
        out += ["         php", "         rep #$20", "         pha", "         sep #$20",
                "         phx", "         phy", f"         jsr {hook}", "         ply", "         plx",
                "         rep #$20", "         pla", "         plp", "         mx %11"]
    if key in ((0x1b, 0x9c6d), (0x1b, 0x9cf9)):
        out.append("         jsr " + ("SoundTestBegin" if key[1] == 0x9c6d else "SoundTestEnd"))
    terminal = False
    if mode == "rel":
        address = pc + 2 + (operand - 256 if operand >= 128 else operand)
        code = [f"{opposites[op]} *+5", f"jmp {destination(key, bank, address)}"]
    elif mode == "ind":
        # Direct-page reads do not model the 6502 JMP($xxFF) page wrap or
        # a pointer in another NES bus window. Reject those explicitly.
        if not 0 <= operand < 0xff:
            raise ValueError(("unsupported indirect pointer", key, operand))
        options = sorted(edges[key])
        code = ["php", "pha"]
        for j, target in enumerate(options):
            address = target[1]
            skip = f"IndirectNext_{bank:02X}_{pc:04X}_{j}"
            code += [f"lda ${operand:02x}", f"cmp #${address&255:02x}", f"bne {skip}",
                     f"lda ${operand+1:02x}", f"cmp #${address>>8:02x}", f"bne {skip}"]
            code += indirect_bank_guard(*target, skip)
            code += ["pla", "plp", f"jmp {label(target)}", skip + ":"]
        code += [f"jmp {miss(*key)}"]
        terminal = True
    elif op in ("jsr", "jmp"):
        if operand == 0xf319:
            options = dispatch[key]
            code = []
            for j, (selector, target) in enumerate(sorted(options.items())):
                skip = f"TableNext_{bank:02X}_{pc:04X}_{j}"
                code += [f"cmp #${selector:02x}", f"bne {skip}",
                         f"lda #${(pc+2)&255:02x}", "sta $00",
                         f"lda #${(pc+2)>>8:02x}", "sta $01",
                         f"lda #${target[1]&255:02x}", "sta $02",
                         f"ldy #${(selector*2+2)&255:02x}",
                         f"lda #${target[1]>>8:02x}", "sta $03",
                         "sec" if selector & 128 else "clc", f"jmp {label(target)}", skip + ":"]
            code += [f"jmp {miss(*key)}"]
            terminal = True
        else:
            target = substitutes.get(operand) or destination(key, bank, operand)
            code = [f"{op} {target}"]
            terminal = op == "jmp"
    elif mode in ("imp", "acc", "imm", "zpg", "zpx", "zpy"):
        param = (f"#${operand:02x}" if mode == "imm" else
                 f"${operand:02x}{suffix}" if mode in ("zpg", "zpx", "zpy") else "")
        # The resident adapter delivers NES interrupts with native IRQs masked.
        code = ["nop"] if op in ("cli", "sei") else [f"{op} {param}".rstrip()]
        terminal = op == "rts"
    elif mode == "iny":
        code = ["php", "sta PlayA", f"lda ${operand:02x}", "sta PlayAddress",
                f"lda ${(operand+1)&255:02x}", "sta PlayAddress+1",
                "jsr ReadMappedY", "sta PlayValue", "lda PlayA", "plp", f"{op} PlayValue"]
    elif operand in (0x8000, 0xa000) and op in ("sta", "stx", "sty") and mode == "abs":
        target = "FME7_Select" if operand == 0x8000 else "FME7_Write"
        code = [f"jsl $020000+{target}"]
        if op != "sta":
            code = ["php", "pha", "txa" if op == "stx" else "tya", *code, "pla", "plp"]
    elif 0x4000 <= operand < 0x4018 and op in ("sta", "stx", "sty"):
        code = [f"{op} ApuRegs+${operand-0x4000:02x}{suffix}"]
        # Timer-high writes are strobes: even identical bytes reload length,
        # envelope, and (for pulses) phase. Preserve the 6502 store's flags.
        if operand in (0x4003, 0x4007, 0x400b, 0x400f):
            if index and (operand, index) != (0x4003, "y"):
                raise ValueError((key, op, mode, operand))
            channel = "tyx" if index else f"ldx #${operand-0x4003:02x}"
            code += ["php", "pha", "phx", channel, "jsr ApuHighWrite", "plx", "pla", "plp"]
        elif operand == 0x4015:
            if index:
                raise ValueError((key, op, mode, operand))
            code += ["php", "pha", "phx", "jsr ApuStatusWrite", "plx", "pla", "plp"]
        elif operand in (0x4001, 0x4005, 0x4002, 0x4006):
            base = 0x4001 if operand in (0x4001, 0x4005) else 0x4002
            if index and (index != "y" or operand != base):
                raise ValueError((key, op, mode, operand))
            channel = "tyx" if index else f"ldx #${operand-base:02x}"
            hook = "ApuSweepWrite" if base == 0x4001 else "ApuLowWrite"
            code += ["php", "pha", "phx", channel, f"jsr {hook}", "plx", "pla", "plp"]
    elif operand in (0xc000, 0xe000) and op in ("sta", "stx", "sty") and mode == "abs":
        if operand == 0xc000:
            code = [f"{op} SoundSelect"]
        else:
            source = [] if op == "sta" else ["txa" if op == "stx" else "tya"]
            code = ["php", "pha", "phx", *source, "ldx SoundSelect", "sta SoundRegs,x",
                    "plx", "pla", "plp"]
    elif operand in (0x2000, 0x2002, 0x2006, 0x2007) and mode == "abs":
        target = {0x2000: "PlayCtrl", 0x2002: "PPUStatus", 0x2006: "PPUAddress", 0x2007: "PlayWrite"}[operand]
        code = [f"jsr {target}"]
        if op in ("stx", "sty"):
            code = ["php", "pha", "txa" if op == "stx" else "tya", *code, "pla", "plp"]
    elif operand < 0x100:
        if mode == "aby":
            if op == "lda":
                code = ["phx", "tyx", f"lda ${operand:02x},x", "plx", "ora #0"]
            elif op == "sta":
                code = ["php", "phx", "tyx", f"sta ${operand:02x},x", "plx", "plp"]
            elif op in ("adc", "sbc", "cmp", "and", "ora", "eor"):
                code = ["php", "sta PlayA", f"lda #${operand:02x}", "sta PlayAddress",
                        "stz PlayAddress+1", "jsr ReadMappedY", "sta PlayValue",
                        "lda PlayA", "plp", f"{op} PlayValue"]
            else:
                raise ValueError((key, op, mode, operand))
        else:
            code = [f"{op} ${operand:02x}{suffix}"]
    elif operand < 0x800:
        code = [f"{op} GameRAM+${operand:04x}{suffix}"]
    elif operand >= 0x6000 and op in ("lda", "ldx", "ldy", "adc", "sbc", "cmp", "and", "ora"):
        window = operand >> 13
        known = (31 if window == 7 else bank if window == pc >> 13 else None)
        if known is not None and op == "lda" and mode in ("abs", "abx"):
            address = 0x0a0000 + known * 8192 + (operand & 8191)
            code = [f"ldal ${address:06x}{suffix}"]
        else:
            reader = {"abx": "ReadMappedX", "aby": "ReadMappedY", "abs": "ReadMapped"}[mode]
            code = ["php", "sta PlayA", f"lda #${operand&255:02x}", "sta PlayAddress",
                    f"lda #${operand>>8:02x}", "sta PlayAddress+1",
                    f"jsr {reader}", "sta PlayValue", "lda PlayA", "plp", f"{op} PlayValue"]
    else:
        raise ValueError((key, op, mode, operand))
    out.extend("         " + line if not line.endswith(":") else line[:-1] for line in code)
    if not terminal:
        following = (bank, pc + length)
        if i + 1 == len(keys) or keys[i + 1] != following:
            target = label(following) if following in instructions else miss(*key)
            out.append(f"         jmp {target}")
for bank, pc in sorted(faults):
    out += [miss(bank, pc), f"         lda #${pc&255:02x}", "         sta PlayFault",
            f"         lda #${pc>>8:02x}", "         sta PlayFault+1",
            f"         lda #${bank:02x}", "         sta PlayFault+2", "         jmp PlayAbort"]
Path("play_translated.s").write_text("\n".join(out) + "\n")
print(f"Translated {len(keys)} instructions with {len(faults)} unobserved branches guarded")
