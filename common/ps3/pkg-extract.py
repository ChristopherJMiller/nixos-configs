"""Unpack retail PS3 PKGs (game updates) into a dev_hdd0 tree, as RPCS3 does.

Usage: pkg-extract.py DEV_HDD0 PKG [PKG ...]

PKGs are applied in order, each landing in DEV_HDD0/game/<TITLE_ID>/ where
RPCS3's installer puts it; like RPCS3, a later PKG only replaces an existing
file when its entry is flagged to overwrite. This keeps update installation a
pure derivation without running the emulator in the build sandbox.

Format (see RPCS3's rpcs3/Crypto/unpkg.cpp): the data area is AES-128-CTR
with the public retail PKG key, the counter starting at the header's
klicensee and advancing once per 16-byte block. It begins with one 32-byte
entry per file (name offset/size, data offset/size, type), all offsets
relative to the data area.
"""

import os
import struct
import sys

from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

PKG_AES_KEY = bytes.fromhex("2e7b71d7c9c9a14ea3221f188828b8f8")
RELEASE_TYPE_RETAIL = 0x8000
PLATFORM_PS3 = 0x0001
ENTRY_FOLDER_TYPES = {0x04, 0x12}
ENTRY_FILE_TYPES = {0x01, 0x02, 0x03, 0x05, 0x06, 0x09, 0x0E, 0x10, 0x11, 0x13, 0x14, 0x15, 0x16, 0x18, 0x19}
ENTRY_PSP = 0x10000000
ENTRY_OVERWRITE = 0x80000000
CHUNK = 16 << 20


class Pkg:
    def __init__(self, path):
        self.f = open(path, "rb")
        header = self.f.read(0x80)
        (magic, release, platform, _, _, _, self.count, _, self.data_offset, _) = struct.unpack(
            ">4sHHIIIIQQQ", header[:0x30]
        )
        if magic != b"\x7fPKG":
            sys.exit(f"{path}: not a PKG")
        if release != RELEASE_TYPE_RETAIL or platform != PLATFORM_PS3:
            sys.exit(f"{path}: only retail PS3 PKGs are supported")
        content_id = header[0x30:0x60].rstrip(b"\0").decode()
        # RPCS3 installs to the 9 title ID characters of the content ID.
        self.title_id = content_id[7:16]
        self.klicensee = int.from_bytes(header[0x70:0x80], "big")

    def decrypt(self, offset, size, write):
        aligned = offset - offset % 16
        skip = offset - aligned
        counter = (self.klicensee + aligned // 16) % (1 << 128)
        cipher = Cipher(algorithms.AES(PKG_AES_KEY), modes.CTR(counter.to_bytes(16, "big")))
        decryptor = cipher.decryptor()
        self.f.seek(self.data_offset + aligned)
        remaining = size + skip
        while remaining:
            chunk = self.f.read(min(CHUNK, remaining))
            if not chunk:
                sys.exit("PKG is truncated")
            plain = decryptor.update(chunk)
            write(plain[skip:])
            skip = 0
            remaining -= len(chunk)

    def read(self, offset, size):
        parts = []
        self.decrypt(offset, size, parts.append)
        return b"".join(parts)

    def entries(self):
        table = self.read(0, self.count * 32)
        for i in range(self.count):
            name_offset, name_size, offset, size, kind, _ = struct.unpack_from(">IIQQII", table, i * 32)
            name = self.read(name_offset, name_size).rstrip(b"\0").decode()
            yield name, offset, size, kind


def extract(pkg_path, dev_hdd0):
    pkg = Pkg(pkg_path)
    root = os.path.join(dev_hdd0, "game", pkg.title_id)
    os.makedirs(root, exist_ok=True)
    for name, offset, size, kind in pkg.entries():
        parts = name.split("/")
        if name.startswith("/") or ".." in parts or kind & ENTRY_PSP:
            sys.exit(f"{pkg_path}: refusing entry {name!r} (type {kind:#x})")
        target = os.path.join(root, *parts)
        entry_type = kind & 0xFF
        if entry_type in ENTRY_FOLDER_TYPES:
            os.makedirs(target, exist_ok=True)
        elif entry_type in ENTRY_FILE_TYPES:
            # Like RPCS3, an existing file is only replaced if the entry says so.
            if os.path.exists(target) and not kind & ENTRY_OVERWRITE:
                continue
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(target, "wb") as out:
                pkg.decrypt(offset, size, out.write)
        else:
            sys.exit(f"{pkg_path}: unknown entry type {kind:#x} for {name!r}")
    print(f"{os.path.basename(pkg_path)} -> game/{pkg.title_id}")


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    for pkg_path in sys.argv[2:]:
        extract(pkg_path, sys.argv[1])
