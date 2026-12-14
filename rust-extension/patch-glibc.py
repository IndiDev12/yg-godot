#!/usr/bin/env python3
"""
ELF surgery: downgrade the `fmod` version requirement of libgd_ocg.so
from GLIBC_2.38 (only exists on glibc >= 2.38) to GLIBC_2.2.5 (exists
everywhere, it is libm's DEFAULT version for fmod).

Why: the extension was linked on a glibc-2.41 build host, so the linker
recorded the NEWEST symbol version for fmod. Every other versioned
symbol in the .so is <= GLIBC_2.34 / GLIBCXX_3.4.29, which every
2022-era Linux (Ubuntu 22.04 / WSL, glibc 2.35) satisfies.

How: the .gnu.version_r "required from libm.so.6" Verneed block already
contains a GLIBC_2.2.5 Vernaux entry (used by other libm symbols). We
point the GLIBC_2.38 aux entry's (name, hash) at that same version.
The version INDEX (vna_other=14) is untouched, so the .gnu.version
entries of every symbol stay valid. Result: fmod@GLIBC_2.2.5.
"""
import struct
import sys

PATH = sys.argv[1] if len(sys.argv) > 1 else "libgd_ocg.so"

data = bytearray(open(PATH, "rb").read())

# --- ELF64 header -----------------------------------------------------
e_shoff = struct.unpack_from("<Q", data, 0x28)[0]
e_shentsize = struct.unpack_from("<H", data, 0x3A)[0]
e_shnum = struct.unpack_from("<H", data, 0x3C)[0]
e_shstrndx = struct.unpack_from("<H", data, 0x3E)[0]
assert data[:4] == b"\x7fELF" and data[4] == 2, "not an ELF64 file"


def section(i):
    off = e_shoff + i * e_shentsize
    fields = struct.unpack_from("<IIQQQQIIQQ", data, off)
    return {
        "name_off": fields[0], "type": fields[1], "flags": fields[2],
        "addr": fields[3], "offset": fields[4], "size": fields[5],
        "link": fields[6], "info": fields[7], "entsize": fields[9],
    }


def cstr(base, off):
    end = data.index(b"\0", base + off)
    return bytes(data[base + off:end]).decode()


shstr = section(e_shstrndx)
sections = {}
for i in range(e_shnum):
    s = section(i)
    sections[cstr(shstr["offset"], s["name_off"])] = s

dynstr = sections[".dynstr"]
dynsym = sections[".dynsym"]
versym_sec = sections[".gnu.version"]
verneed = sections[".gnu.version_r"]
print(f".dynstr   @ {dynstr['offset']:#x} size {dynstr['size']}")
print(f".dynsym   @ {dynsym['offset']:#x} size {dynsym['size']} ({dynsym['size']//24} symbols)")
print(f".gnu.version    @ {versym_sec['offset']:#x}")
print(f".gnu.version_r  @ {verneed['offset']:#x} size {verneed['size']}")

# --- walk .gnu.version_r ---------------------------------------------
# Verneed:  vn_version(2) vn_cnt(2) vn_file(4) vn_aux(4) vn_next(4)
# Vernaux:  vna_hash(4) vna_flags(2) vna_other(2) vna_name(4) vna_next(4)
off = verneed["offset"]
end = verneed["offset"] + verneed["size"]
aux_list = []  # (aux_offset, lib, ver, hash, other, name_off)
block_list = []
while off < end:
    vn_version, vn_cnt, vn_file, vn_aux, vn_next = struct.unpack_from("<HHIII", data, off)
    lib = cstr(dynstr["offset"], vn_file)
    aux_off = off + vn_aux
    block_list.append((off, lib, vn_cnt))
    for _ in range(vn_cnt):
        vna_hash, vna_flags, vna_other, vna_name, vna_next = struct.unpack_from("<IHHII", data, aux_off)
        ver = cstr(dynstr["offset"], vna_name)
        aux_list.append((aux_off, lib, ver, vna_hash, vna_other, vna_name))
        if vna_next == 0:
            break
        aux_off += vna_next
    if vn_next == 0:
        break
    off += vn_next

for a in aux_list:
    print(f"  aux {a[0]:#x}  {a[1]:<22} {a[2]:<14} hash={a[3]:#010x} other={a[4]}")

src = [a for a in aux_list if a[1] == "libm.so.6" and a[2] == "GLIBC_2.2.5"]
dst = [a for a in aux_list if a[2] == "GLIBC_2.38"]
assert len(src) == 1, "expected exactly one GLIBC_2.2.5 aux in the libm block"
assert len(dst) == 1, "expected exactly one GLIBC_2.38 aux"
src, dst = src[0], dst[0]
assert dst[1] == "libm.so.6", "GLIBC_2.38 aux is not in the libm block?"

# --- find fmod in .dynsym and show its current version ----------------
sym_off = dynsym["offset"]
fmod_idx = None
for i in range(dynsym["size"] // 24):
    st_name, st_info, st_other, st_shndx, st_value, st_size = struct.unpack_from("<IBBHQQ", data, sym_off + i * 24)
    if cstr(dynstr["offset"], st_name) == "fmod":
        fmod_idx = i
        break
assert fmod_idx is not None, "fmod not found in .dynsym"
cur = struct.unpack_from("<H", data, versym_sec["offset"] + 2 * fmod_idx)[0]
print(f"fmod: dynsym index {fmod_idx}, .gnu.version = {cur} (expected {dst[4]})")
assert cur == dst[4]

# --- patch: retarget the GLIBC_2.38 aux to GLIBC_2.2.5 ------------------
aux = dst[0]
struct.pack_into("<I", data, aux + 0, src[3])       # vna_hash
struct.pack_into("<I", data, aux + 8, src[5])       # vna_name
# vna_flags / vna_other / vna_next stay untouched

open(PATH, "wb").write(data)
print(f"\npatched {PATH}: libm aux entry #{dst[4]} "
      f"GLIBC_2.38 -> GLIBC_2.2.5 (hash {src[3]:#010x})")
