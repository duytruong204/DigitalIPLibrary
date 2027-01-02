"""Rebuild the rv32ui test programs with the real RISC-V GNU compiler.

    git clone --recursive https://github.com/riscv-software-src/riscv-tests
    python build_hex.py path/to/riscv-tests --prefix riscv-none-elf-

Writes <test>.hex next to this script: one 32-bit word per line.
"""
import argparse
import pathlib
import struct
import subprocess
import tempfile

BASE, TOHOST, SIZE = 0x80000000, 0x80001000, 0x10000   # must match the testbench
# Not built: fence_i needs FENCE.I and one shared memory, ma_data needs
# misaligned loads and stores to work. This core supports neither.
TESTS = """simple add addi and andi auipc beq bge bgeu blt bltu bne fence jal jalr
lb lbu lh lhu lw ld_st lui or ori sb sh sw st_ld sll slli slt slti sltiu sltu
sra srai srl srli sub xor xori""".split()


def read_elf(data):
    """Return ({word index: value}, {symbol: address}) from a 32-bit ELF file."""
    if data[:6] != b"\x7fELF\x01\x01":
        raise SystemExit("not a 32-bit little-endian ELF file")
    shoff, = struct.unpack_from("<I", data, 32)
    shentsize, shnum = struct.unpack_from("<HH", data, 46)
    secs = [struct.unpack_from("<10I", data, shoff + i * shentsize) for i in range(shnum)]
    image, symbols = {}, {}
    for _, kind, flags, addr, off, size, link, _, _, entsize in secs:
        if kind == 1 and flags & 2:                       # PROGBITS and ALLOC
            if addr < BASE or addr + size > BASE + SIZE:
                raise SystemExit(f"section at {addr:#x} does not fit in memory")
            for i in range(size):
                a = addr - BASE + i
                image[a >> 2] = image.get(a >> 2, 0) | data[off + i] << 8 * (a & 3)
        elif kind == 2:                                   # symbol table
            names = secs[link][4]
            for p in range(off, off + size, entsize):
                name, value = struct.unpack_from("<II", data, p)
                end = data.index(b"\0", names + name)
                symbols[data[names + name:end].decode()] = value
    return image, symbols


def to_hex(image):
    lines, last = [], None
    for a in sorted(image):
        if last is None or a != last + 1:
            lines.append(f"@{a:x}")
        lines.append(f"{image[a]:08x}")
        last = a
    return "\n".join(lines) + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("repo", type=pathlib.Path)
    ap.add_argument("--prefix", default="riscv64-unknown-elf-")
    args = ap.parse_args()
    isa, env = args.repo / "isa", args.repo / "env" / "p"
    if not (env / "link.ld").exists():
        raise SystemExit("env/p is missing: run  git submodule update --init --recursive")
    with tempfile.TemporaryDirectory() as tmp:
        elf = pathlib.Path(tmp) / "test.elf"
        for t in TESTS:
            subprocess.run([args.prefix + "gcc", "-march=rv32g", "-mabi=ilp32", "-static",
                            "-mcmodel=medany", "-fvisibility=hidden", "-nostdlib",
                            "-nostartfiles", f"-I{env}", f"-I{isa / 'macros' / 'scalar'}",
                            f"-T{env / 'link.ld'}", str(isa / "rv32ui" / f"{t}.S"),
                            "-o", str(elf)], check=True)
            image, symbols = read_elf(elf.read_bytes())
            if symbols.get("tohost") != TOHOST:
                raise SystemExit(f"{t}: tohost is not at {TOHOST:#x}; change TOHOST here "
                                 "and in tb_riscv_tests.v")
            (pathlib.Path(__file__).parent / f"{t}.hex").write_text(to_hex(image))
            print("built", t)


if __name__ == "__main__":
    main()
