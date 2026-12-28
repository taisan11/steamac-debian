#!/usr/bin/env python3
"""Write a steamac-debian GPT disk image: p1 "rootfs" + p2 "home" (1 MiB aligned, backup GPT at
the end). Partition images are copied sparsely (zero chunks skipped), so the disk stays sparse.

usage: make-disk.py OUT ROOTFS_PART HOME_PART ROOT_MIB HOME_GIB
Writes OUT and OUT.partuuids ("rootfs <uuid>" / "home <uuid>").
"""
import os
import struct
import sys
import uuid
import zlib

MIB = 1 << 20
SECTOR = 512
TYPE_ROOT = uuid.UUID("B921B045-1DF0-41C3-AF44-4C6F2801E8F1")
TYPE_HOME = uuid.UUID("933AC7E1-2EB4-4F13-B844-0E14E2AEF915")


def guid_le(u):
    return u.bytes_le


def crc32(b):
    return zlib.crc32(b) & 0xFFFFFFFF


def entry_bytes(type_guid, part_guid, first_lba, last_lba, name):
    e = bytearray(128)
    e[0:16] = guid_le(type_guid)
    e[16:32] = guid_le(part_guid)
    struct.pack_into("<QQQ", e, 32, first_lba, last_lba, 0)
    enc = name.encode("utf-16-le")
    e[56:56 + len(enc)] = enc
    return bytes(e)


def header(my_lba, alt_lba, first_usable, last_usable, disk_guid, entries_lba, entries_crc):
    h = bytearray(512)
    h[0:8] = b"EFI PART"
    struct.pack_into("<II", h, 8, 0x00010000, 92)
    struct.pack_into("<QQQQ", h, 24, my_lba, alt_lba, first_usable, last_usable)
    h[56:72] = guid_le(disk_guid)
    struct.pack_into("<QIII", h, 72, entries_lba, 128, 128, entries_crc)
    struct.pack_into("<I", h, 16, crc32(bytes(h[0:92])))
    return bytes(h)


def copy_sparse(src, dst_fd, offset):
    with open(src, "rb") as f:
        pos = 0
        size = os.fstat(f.fileno()).st_size
        while pos < size:
            chunk = f.read(1 << 20)
            if not chunk:
                break
            if any(chunk):
                os.pwrite(dst_fd, chunk, offset + pos)
            pos += len(chunk)


def main():
    out, rootfs_part, home_part, root_mib, home_gib = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5])
    root_sectors = root_mib * 2048
    home_sectors = home_gib * 1024 * 2048  # MiB per GiB * sectors per MiB
    first_lba = 2048  # 1 MiB
    root_first = first_lba
    root_last = root_first + root_sectors - 1
    home_first = root_last + 1
    home_last = home_first + home_sectors - 1
    total_sectors = home_last + 1 + 2048  # 1 MiB behind home for the backup GPT
    total = total_sectors * SECTOR
    if os.path.getsize(rootfs_part) != root_sectors * SECTOR:
        sys.exit("rootfs partition image is not %d MiB" % root_mib)
    if os.path.getsize(home_part) != home_sectors * SECTOR:
        sys.exit("home partition image is not %d GiB" % home_gib)
    disk_guid = uuid.uuid4()
    root_guid = uuid.uuid4()
    home_guid = uuid.uuid4()
    entries = bytearray(128 * 128)
    entries[0:128] = entry_bytes(TYPE_ROOT, root_guid, root_first, root_last, "rootfs")
    entries[128:256] = entry_bytes(TYPE_HOME, home_guid, home_first, home_last, "home")
    entries = bytes(entries)
    ecrc = crc32(entries)
    first_usable = 2 + 32
    last_usable = total_sectors - 2 - 32
    primary = header(1, total_sectors - 1, first_usable, last_usable, disk_guid, 2, ecrc) + entries
    backup_entries_lba = total_sectors - 1 - 32
    backup = entries + header(total_sectors - 1, 1, first_usable, last_usable, disk_guid, backup_entries_lba, ecrc)
    mbr = bytearray(512)
    mbr[446 + 1] = 0x00
    mbr[446 + 2] = 0x02
    mbr[446 + 3] = 0x00
    mbr[446 + 4] = 0xEE
    mbr[446 + 5:446 + 8] = b"\xff\xff\xff"
    struct.pack_into("<II", mbr, 446 + 8, 1, min(total_sectors - 1, 0xFFFFFFFF))
    mbr[510:512] = b"\x55\xaa"

    fd = os.open(out, os.O_RDWR | os.O_CREAT | os.O_TRUNC, 0o644)
    try:
        os.ftruncate(fd, total)
        os.pwrite(fd, bytes(mbr) + primary, 0)
        os.pwrite(fd, backup, backup_entries_lba * SECTOR)
        copy_sparse(rootfs_part, fd, root_first * SECTOR)
        copy_sparse(home_part, fd, home_first * SECTOR)
        os.fsync(fd)
    finally:
        os.close(fd)
    with open(out + ".partuuids", "w") as f:
        f.write("rootfs %s\nhome %s\n" % (root_guid, home_guid))
    print("disk: %s apparent %.1f GiB, rootfs %d MiB at LBA %d, home %d GiB at LBA %d"
          % (out, total / (1 << 30), root_mib, root_first, home_gib, home_first))


if __name__ == "__main__":
    main()
