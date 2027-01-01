#!/usr/bin/env python3
"""Validate actual x86 EFI intermediates and arm64e Mach-O independently."""
import pathlib
import struct
import subprocess
import sys
import tempfile

clang = str(pathlib.Path(sys.argv[1]).resolve())
lld = pathlib.Path(clang).with_name("ld.lld")
assert lld.is_file(), lld


def run(*args):
    subprocess.run([clang, *map(str, args)], check=True)


def header(path, elfclass, machine, kind):
    data = path.read_bytes()
    assert data[:6] == b"\x7fELF" + bytes((elfclass, 1)), path
    assert struct.unpack_from("<HH", data, 16) == (kind, machine), path
    return data


with tempfile.TemporaryDirectory() as tmp:
    root = pathlib.Path(tmp)
    src = root / "probe.c"
    src.write_text("void entry(void) {}\n")
    for arch, elfclass, machine in (("i386", 1, 3), ("x86_64", 2, 62)):
        for alias in (f"{arch}-none-elf", f"{arch}-unknown-none-unknown-elf",
                      f"{arch}-unknown-none-none-elf"):
            obj, rel, exe = (root / n for n in ("code.o", "rel.o", "exec.elf"))
            for path in (obj, rel, exe):
                path.unlink(missing_ok=True)
            common = [f"--target={alias}", "-ffreestanding", "-fno-pic",
                      "-fno-pie", "-nostdlib"]
            run(*common, "-c", src, "-o", obj)
            header(obj, elfclass, machine, 1)
            # The exact GRUB module-link shape must not be sent via host GCC.
            run(*common, "-fuse-ld=lld", "-Wl,-r", obj, "-o", rel)
            header(rel, elfclass, machine, 1)
            link = ["-Wl,-N", "-Wl,-Ttext,0x2000", "-Wl,-e,entry", rel,
                    "-o", exe]
            run(*common, "-fuse-ld=lld", *link)
            data = header(exe, elfclass, machine, 2)
            assert struct.unpack_from("<I" if elfclass == 1 else "<Q", data, 24)[0] == 0x2000
            if sys.platform == "darwin":
                # No explicit linker: must not dispatch to Apple's Mach-O ld.
                exe.unlink()
                run(*common, *link)
                header(exe, elfclass, machine, 2)
            exe.unlink()
            run(*common, f"--ld-path={lld}", *link)
            header(exe, elfclass, machine, 2)
    obj = root / "code16.o"
    run("--target=i386-unknown-none-unknown-elf", "-m16", "-ffreestanding",
        "-c", src, "-o", obj)
    header(obj, 1, 3, 1)
    obj = root / "arm64e.o"
    run("--target=arm64e-apple-macosx13.0", "-c", src, "-o", obj)
    m = obj.read_bytes()
    assert m[:4] == b"\xcf\xfa\xed\xfe"
    cpu, subtype = struct.unpack_from("<II", m, 4)
    assert cpu == 0x0100000C and subtype & 0xFFFFFF == 2

print("x86 ELF aliases, real relocatable/fixed-address links, explicit linker, CODE16 and arm64e Mach-O passed")
