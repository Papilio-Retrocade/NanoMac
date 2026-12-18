set_device GW2A-LV18PG256C8/I7 -name GW2A-18C

add_file macplus/macplus.sv
add_file macplus/clocks.v
add_file macplus/iwm.v
add_file macplus/addrController.v
add_file macplus/addrDecoder.v
add_file macplus/videoTimer.v
add_file macplus/dataController.sv
add_file macplus/ncr5380.sv
add_file macplus/floppy.v
add_file macplus/rtc.v
add_file macplus/scc.v
add_file macplus/videoShifter.v
add_file macplus/adb.sv
add_file macplus/floppy_track_codec.v
add_file macplus/floppy_track_buffer.v
add_file macplus/scsi.v
add_file macplus/uart/rxuart.v
add_file macplus/uart/txuart.v
add_file macplus/via6522.v
add_file macplus/keyboard.v

add_file fx68k/fx68k.sv
add_file fx68k/fx68kAlu.sv
add_file fx68k/uaddrPla.sv
add_file fx68k/microrom.mem
add_file fx68k/nanorom.mem

add_file companion/mcu_spi.v
add_file companion/sysctrl.v
add_file companion/hid.v
add_file companion/macplus_keymap.v
add_file companion/osd_u8g2.v

add_file misc/ws2812.v
add_file misc/sd_card.v
add_file misc/sd_rw.v
add_file misc/sdcmd_ctrl.v

add_file hdmi/audio_clock_regeneration_packet.sv
add_file hdmi/audio_info_frame.sv
add_file hdmi/audio_sample_packet.sv
add_file hdmi/auxiliary_video_information_info_frame.sv
add_file hdmi/packet_assembler.sv
add_file hdmi/packet_picker.sv
add_file hdmi/serializer.sv
add_file hdmi/source_product_description_info_frame.sv
add_file hdmi/tmds_channel.sv

# Papilio Retrocade specific files
add_file tang/nano20k/gowin_clkdiv/gowin_clkdiv.v
add_file tang/retrocade/pll_mac.v
add_file tang/retrocade/pll_hdmi.v
add_file tang/retrocade/top.sv
add_file tang/retrocade/fb_video.sv
add_file tang/retrocade/hdmi_640x480.sv
add_file tang/retrocade/sdram.v
add_file tang/retrocade/flash_dspi.v
add_file tang/retrocade/nanomac.cst
add_file tang/retrocade/nanomac.sdc
add_file tang/nano20k/gowin_dpb/sector_dpram.v

set_option -synthesis_tool gowinsynthesis
set_option -output_base_name nanomac_retrocade
set_option -verilog_std sysv2017
set_option -top_module top
set_option -use_mspi_as_gpio 1
set_option -use_sspi_as_gpio 1
set_option -use_jtag_as_gpio 0
set_option -use_ready_as_gpio 0
set_option -use_done_as_gpio 0
set_option -use_reconfign_as_gpio 0
set_option -use_mode_as_gpio 0
set_option -use_i2c_as_gpio 0
set_option -use_cpu_as_gpio 0
set_option -rw_check_on_ram 0
set_option -user_code 00000001
set_option -multi_boot 0
set_option -mspi_jump 0
set_option -ireg_in_iob 1
set_option -oreg_in_iob 1
set_option -ioreg_in_iob 1
set_option -loading_rate 25.000

run all
