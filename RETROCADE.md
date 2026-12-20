# NanoMac on the Papilio Retrocade

Port of the Mac Plus core to the Papilio Retrocade (Tang Primer 20K core board, 16-bit SDRAM, ESP32-S3 companion).
Status: builds in Gowin (Dec 17 2026, Education 1.9.11.03): logic 68%, registers 36%, **BSRAM 45/46**, no timing violations
(clk_x5 188 MHz vs 78, clk_pixel 48 vs 15.6, clk_hdmi 93 vs 25.2). **Tested on the board (Dec 19 2026):** with a Mac Plus ROM installed the core boots System 6.0.7 from an 800K floppy image on the SD card to the Finder desktop, on a standard 640x480 HDMI picture (see "Not verified" for what is still open).
BSRAM is nearly full; the frame buffer is ten 1Kx18 slabs per buffer because one 9728x18 array makes Gowin use 18 BSRAM per buffer.

## What differs from the Nano 20K version

| Area | Change |
|---|---|
| Top | `src/tang/retrocade/top.sv`, pins in `nanomac.cst`, constraints in `nanomac.sdc` |
| SDRAM | `sdram.v`: 16-bit chip, 13-bit address, no CKE, chip select on L14 |
| ROM | Read from flash at 0x280000 (upstream: 0x480000, past the end of the 4 MB flash). Inside the 2 MB the FPGA Companion erases from 0x100000 when it writes a core to flash (re-run `install_rom.py` afterwards); clear of the Atari ST core's TOS images at 0x300000-0x37FFFF. |
| HDMI | `fb_video.sv` + `hdmi_640x480.sv`: the Mac picture (512x342, 1 bpp) is written into a double-buffered block RAM frame buffer (2 x 9,728 x 18 bit, about 20 BSRAM) and sent out as standard 640x480 @ 60 Hz, audio at 48 kHz. Picture is centered with black borders. Fixes upstream issue #2. |
| Buttons / MIDI | The Retrocade has none; tied off |

## Build

Gowin IDE 1.9.11.03 (Education works):

    cd src && gw_sh build_retrocade.tcl

The "Running inference" stage takes about **36 minutes** with this core (the same happens on the stock Nano 20K project and is reported in upstream issue #8). It is not a hang. The slow part is the 12 KB `track_buffer` in `floppy_track_buffer.v`; restructuring it did not help and broke inference, so it is left as upstream has it. Budget about 40 minutes per build.

## Installing the Mac ROM

Apple's ROM is not included. Use a ROM dump from your own Mac Plus (128 KiB):

    python scripts/install_rom.py --check-only plusrom.bin      # validate only
    python scripts/install_rom.py <board-ip> plusrom.bin        # write to flash at 0x280000 and read back

The script checks the Mac ROM checksum, then uses the ESP32 bootloader's `/fpga-flash-write` and `/fpga-flash-read` endpoints on port 3232. It needs a bootloader with those endpoints (Papilio data-flash bootloader 0.1.4 or later); this has not been confirmed on the board.

## Simulation

`sim/fb_video_tb.sv` feeds a synthetic Mac video stream with the real 704x370 timing into `fb_video` and checks that every HDMI frame is exactly one Mac frame, at the right place, with black borders and no tearing. Result with iverilog: 10 consecutive frames, 0 torn, 0 wrong pixels of 1,751,040, also at four other start phases.

    iverilog -g2012 -o fb.vvp sim/fb_video_tb.sv src/tang/retrocade/fb_video.sv sim/osd_u8g2_sim.v && vvp fb.vvp

Note: after loading the core to SRAM the Companion restarts with no floppy mounted. Mount the image again with the OSD closed (`/rom-load`), then use OSD > Reset.

## Not verified

- Verified on the board (Dec 19 2026): ROM boot, 800K and 400K floppies (System 6.0.7, Dark Castle, Shuffle Puck), USB mouse (Finder, menus, game launch, paddle), HDMI picture through a capture card.
- Still open: SCSI hard disk, sound, floppy writes, USB keyboard in a game (Dark Castle's hero kept leaning to one side with the mouse; cause not known), HDMI on a physical monitor.
- ROM read from flash at 78 MHz with the ESP32 sharing the chip (the C64 port left the flash in continuous-read mode once; the Companion's flash recovery may be needed). Fallback if unreliable: copy the ROM into SDRAM at boot.
- Pixel alignment of the real core against the frame buffer constants (`H_FIRST=183`, `V_FIRST=27`) and the OSD offsets.
- The 16-bit SDRAM controller.

## Flash layout

The Mac ROM (128 KiB) is read from flash at **0x280000**. On a Retrocade shared with other cores keep to this layout:
0x100000-0x1FFFFF bitstream area written by FPGA-Companion (it erases up to 2 MB from 0x100000, which includes 0x280000:
**writing a core to flash through the Companion wipes the ROM**, load cores to SRAM or re-run `install_rom.py` afterwards),
0x300000-0x3FFFFF Atari ST (MiSTeryNano) TOS images. The Mac ROM was first put at 0x300000 and then 0x380000 but another
core's ROM images overwrote it, so it moved to the free area below.

## Bring-up debug overlay

`DEBUG_OVERLAY = 1` in `top.sv` draws 256 status bits as a 32 x 8 grid in the black border above the picture (white = 1,
dark gray = 0). The rows run bottom to top of the list below. It exists because the core has no other visibility: the 4D1F 8172 /
0040 002A words show the ROM is read correctly from flash, the other rows show RAM and ROM cycle counts and addresses.
Top row (bits 31..0 of the vector): ROM phases | RAM phases | heartbeat; then ROM words 0,1; RAM read/write data; RAM read
count | highest read address; RAM write count | highest write address; highest ROM word address | CPU reset count; ROM words 2,3
(the reset PC); flags | ROM cycle count. Decoder: see the Journey notes. Off by default.

## Floppy images

The floppy images are raw 800K (819200 byte) sector images. Disk Copy 4.2 files (84 byte header, usually 838484 bytes with tag
bytes) need the header and tags stripped: the data is bytes 84 .. 84+819200. A zero-filled image is not a Mac volume and the ROM
ignores it. Upload with `curl -X POST "http://<board-ip>:3232/rom-load?name=system.dsk" --data-binary @system.dsk`, press
Reset in the OSD and the Mac boots from it. Tested with Apple's System 6.0.7 "System Tools" disk (800K): "Welcome to Macintosh",
then the Finder with the System Tools disk icon and the Trash.
