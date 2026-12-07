"""Bank the existing native translation without adding an interpreter.

Run translate_play.py first. Every original JSR keeps its original two-byte
6502 return PC. RTS resolves that PC through the live FME7 mapping. All data
accesses retain DBR=$02. The original translator remains the instruction emitter.
"""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import re


def bank_play(source, cartridge, bank_bytes=60000, first_bank=0x11):
    if not 256 <= bank_bytes <= 65000:
        raise ValueError("bank byte bound must be 256..65000")
    rom = cartridge.read_bytes()[16:16 + 0x40000]
    text = source.read_text()
    matches = list(re.finditer(r"(?m)^(Play_([0-9A-F]{2})_([0-9A-F]{4})|Fault_[0-9A-F]{2}_[0-9A-F]{4})\n", text))
    if not matches:
        raise ValueError("no translated instruction blocks")
    helpers = set()
    returns = {}
    return_pcs = set()
    instruction_nodes = set()
    blocks = []
    for index, match in enumerate(matches):
        name = match[1]
        lines = text[match.end():matches[index + 1].start() if index + 1 < len(matches) else len(text)].splitlines()
        bank, pc = (int(match[2], 16), int(match[3], 16)) if match[2] else (None, None)
        opcode = rom[bank * 8192 + (pc & 8191)] if bank is not None else None
        operand = (rom[bank * 8192 + ((pc + 1) & 8191)] |
                   rom[bank * 8192 + ((pc + 2) & 8191)] << 8) if bank is not None else None
        if bank is not None:
            instruction_nodes.add((bank, pc))
        if opcode == 0x20:
            return_pcs.add((pc + 3) & 0xffff)
        if opcode in (0x9a, 0xba, 0x40, 0x00):
            raise ValueError(f"{name}: original stack reset/inspection or interrupt needs an explicit adapter")
        output = [name]
        for line in lines:
            call = re.fullmatch(r"\s+jsr (\w+)", line)
            jump = re.fullmatch(r"\s+jmp (\w+)", line)
            if call:
                target = call[1]
                if target.startswith(("Play_", "Fault_")) and opcode == 0x20:
                    output += [f"         pea ${pc + 2:04x}", f"         jml {target}"]
                    return_key = bank, (pc + 3) & 0xffff
                    returns[return_key] = f"Play_{bank:02X}_{(pc + 3) & 0xffff:04X}"
                else:
                    helpers.add(target)
                    output.append(f"         jsl $020000+BankHost_{target}")
            elif jump:
                target = jump[1]
                if target.startswith(("Play_", "Fault_")):
                    output.append(f"         jml {target}")
                elif target == "PlayAbort":
                    output.append("         jml $020000+PlayAbort")
                else:
                    helpers.add(target)
                    output += [f"         jsl $020000+BankHost_{target}", "         jml $020000+BankReturn"]
            elif re.fullmatch(r"\s+rts", line):
                output.append("         jml $020000+BankReturn")
            else:
                output.append(line.replace("*+5", "*+6"))
        blocks.append((name, output))
    # A callee may remap its caller's PRG window before RTS. The native
    # destination then belongs to the bank mapped at return time, even if
    # that bank has no JSR at the original call site. Include every compiled
    # physical-bank variant of every original JSR continuation address.
    for bank, pc in instruction_nodes:
        if pc in return_pcs:
            returns[bank, pc] = f"Play_{bank:02X}_{pc:04X}"
    names = {name for name, _ in blocks}
    # An uncovered continuation must remain a guarded fault, just as in the
    # unbanked translator. Its return must never silently fall into another bank.
    for key, target in list(returns.items()):
        if target not in names:
            fault = "ReturnFault_%02X_%04X" % key
            blocks.append((fault, [fault, f"         lda #${key[1] & 255:02x}",
                "         sta PlayFault", f"         lda #${key[1] >> 8:02x}",
                "         sta PlayFault+1", f"         lda #${key[0]:02x}",
                "         sta PlayFault+2", "         jml $020000+PlayAbort"]))
            returns[key] = fault
    # Four bytes per source line is a conservative upper bound for this emitter.
    groups = [[]]
    size = 0
    for name, block in blocks:
        bound = 4 * (len(block) - 1)
        if size + bound > bank_bytes and groups[-1]:
            # Original adjacent instruction labels can fall through. ORG is
            # only an assembly address change; bridge that physical bank gap.
            groups[-1].append(f"         jml {name}")
            groups.append([])
            size = 0
        groups[-1].extend(block)
        size += bound
    if first_bank < 0x11 or first_bank + len(groups) > 0x80:
        raise ValueError("compiled banks must lie in $11..$7f")
    banks = list(range(first_bank, first_bank + len(groups)))
    out = []
    for bank, lines in zip(banks, groups):
        out += [f"         org ${bank:02x}0000", "         mx %11", f"Bank_{bank:02X}_Start", *lines, f"Bank_{bank:02X}_End"]
    for bank in banks:
        out += [f"         db ${bank:02x}", "         dw $0000", f"         dw Bank_{bank:02X}_End-Bank_{bank:02X}_Start"]
    out += ["         asc 'GBK1'", "         dw ResidentEnd-Start", f"         db {len(banks)},1"]
    Path("banked_play.s").write_text("\n".join(out) + "\n")
    resident = ["; Long-call adapters; DBR remains $02 while translated code is banked.", "         mx %11"]
    for helper in sorted(helpers):
        resident += [f"BankHost_{helper}", f"         jsr {helper}", "         rtl"]
    resident += ["BankAudioEntry", "         pea $5ffe", "         jml Play_07_8009"]
    by_bank = defaultdict(list)
    for (bank, pc), target in sorted(returns.items()):
        by_bank[bank].append((pc, target))
    resident += ["BankReturnOffsets"]
    for bank in range(32):
        resident += [f"         dw BankReturns_{bank:02X}-BankReturns"]
    resident += ["BankReturnCounts"]
    for bank in range(32):
        resident += [f"         dw {len(by_bank[bank])}"]
    # Five-byte records: original16-bitPC followed by native24-bit target.
    # Only the frequently hit direct cache retains an eight-byte stride.
    resident += ["BankReturns"]
    for bank in range(32):
        resident += [f"BankReturns_{bank:02X}"]
        for pc, target in by_bank[bank]:
            resident += [f"         dw ${pc:04x}", f"         adr {target}"]
    Path("banked_links.s").write_text("\n".join(resident) + "\n")
    print(f"Banked {len(matches)} instruction/fault blocks in {len(banks)} banks "
          f"${banks[0]:02x}..${banks[-1]:02x}; {len(returns)} original return destinations.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bank-bytes", type=int, default=60000)
    parser.add_argument("--first-bank", type=lambda s: int(s, 0), default=0x11)
    parser.add_argument("--source", type=Path, default=Path("play_translated.s"))
    parser.add_argument("cartridge", type=Path)
    args = parser.parse_args()
    if not 256 <= args.bank_bytes <= 65000:
        parser.error("--bank-bytes must be 256..65000")
    bank_play(args.source, args.cartridge, args.bank_bytes, args.first_bank)
