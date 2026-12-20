#!/usr/bin/env python3
"""Install your own Macintosh Plus ROM into the Papilio Retrocade's SPI flash for NanoMac.

NanoMac reads the Mac ROM from the FPGA's SPI flash at 0x280000 (128 kbyte, the
byte order of the ROM dump as is). The ROM is Apple's copyright and is not part
of this repository: use a dump of your own Mac Plus.

    python scripts/install_rom.py <board-ip> plusrom.bin
    python scripts/install_rom.py --check-only plusrom.bin

Needs the board to run the Papilio ESP bootloader (with the data flash
endpoints, port 3232). The write goes through the bootloader's
POST /fpga-flash-write, which erases the 4 kbyte sectors it covers, writes and
verifies them by CRC. This script checks the file first, so that a bad dump is
never written, and reads the flash back afterwards to compare.

    --check-only   only check the ROM file, don't touch the board
    --verify-only  only read the flash back and compare with the file
    --addr         flash address, default 0x280000 (what the core reads)

Nothing below 0x280000 is touched (0x300000-0x3FFFFF holds the Atari ST core's TOS images). FPGA-Companion keeps the core bitstream in
the 2 MB from 0x100000 and erases all of it when it writes a core.
"""
import argparse
import http.client
import struct
import sys

ROM_FLASH_ADDR = 0x280000
FLASH_MIN_ADDR = 0x200000      # never write below this: below is the bitstream area
SIZES = (128 * 1024,)   # the core reads 128 KiB (a 64 KiB image would leave the upper half unprogrammed)

# Checksums (the first 4 bytes of the ROM) of the Mac Plus ROMs the core is
# meant for. Other ROMs with a correct checksum are accepted with a warning.
KNOWN = {
    0x4D1EEEE1: "Mac Plus ROM v1 (Lonely Hearts)",
    0x4D1EEAE1: "Mac Plus ROM v2 (Lonely Heifers)",
    0x4D1F8172: "Mac Plus ROM v3 (Loud Harmonicas)",
}


def rom_checksum(data: bytes) -> int:
    """Sum of all big endian 16 bit words after the first 4 bytes, mod 2^32."""
    body = data[4:]
    if len(body) % 2:
        raise ValueError("odd length")
    return sum(struct.unpack(">%dH" % (len(body) // 2), body)) & 0xFFFFFFFF


def check_rom(data: bytes) -> None:
    if len(data) not in SIZES:
        raise SystemExit("ROM must be %s bytes, this file has %d" %
                         (" or ".join(str(s) for s in SIZES), len(data)))
    stored = struct.unpack(">I", data[:4])[0]
    calc = rom_checksum(data)
    if stored != calc:
        raise SystemExit("ROM checksum is wrong: file says %08X, contents add up to %08X. "
                         "This is not a good dump (or not a Mac ROM)." % (stored, calc))
    print("ROM %d bytes, checksum %08X OK: %s" %
          (len(data), stored, KNOWN.get(stored, "not one of the known Mac Plus ROMs, using it anyway")))
    if len(data) != 128 * 1024:
        print("note: NanoMac is configured for a 128 kbyte ROM (configROMSize)")


def request(host, method, path, body=None, port=3232, timeout=120):
    conn = http.client.HTTPConnection(host, port, timeout=timeout)
    try:
        conn.request(method, path, body=body,
                     headers={"Content-Type": "application/octet-stream"} if body is not None else {})
        resp = conn.getresponse()
        return resp.status, resp.read()
    finally:
        conn.close()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("files", nargs="+", metavar="[ip] rom", help="board IP address, then the ROM file (IP not needed with --check-only)")
    ap.add_argument("--addr", type=lambda s: int(s, 0), default=ROM_FLASH_ADDR)
    ap.add_argument("--check-only", action="store_true")
    ap.add_argument("--verify-only", action="store_true")
    ap.add_argument("--port", type=int, default=3232)
    a = ap.parse_args()

    if len(a.files) == 1:
        a.ip, a.rom = None, a.files[0]
    elif len(a.files) == 2:
        a.ip, a.rom = a.files
    else:
        ap.error("expected: [ip] rom")
    data = open(a.rom, "rb").read()
    check_rom(data)
    if a.check_only:
        return
    if not a.ip:
        raise SystemExit("board IP address needed")
    if a.addr < FLASH_MIN_ADDR or a.addr % 4096:
        raise SystemExit("address must be 4 kbyte aligned and >= 0x%X" % FLASH_MIN_ADDR)

    if not a.verify_only:
        print("writing %d bytes to flash 0x%06X on %s ..." % (len(data), a.addr, a.ip))
        status, body = request(a.ip, "POST", "/fpga-flash-write?addr=0x%X" % a.addr, data, a.port)
        print("board says %d: %s" % (status, body.decode("utf-8", "replace").strip()))
        if status != 200:
            raise SystemExit("write failed")

    print("reading back ...")
    status, back = request(a.ip, "GET", "/fpga-flash-read?addr=0x%X&len=%d" % (a.addr, len(data)), None, a.port)
    if status != 200 or back != data:
        raise SystemExit("read back differs from the file (status %d, %d bytes)" % (status, len(back)))
    print("flash matches the ROM file. Restart the FPGA core (power cycle) to use it.")


if __name__ == "__main__":
    main()
