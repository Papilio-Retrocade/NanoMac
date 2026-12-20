// Timing constraints for NanoMac on the Papilio Retrocade
create_clock -name clk -period 37.037 -waveform {0 18.5} [get_ports {clk}]

// Mac side: 78 MHz PLL output and the 15.6 MHz pixel clock divided from it
create_clock -name clk_x5 -period 12.821 -waveform {0 6.41} [get_nets {clk_x5}]
create_clock -name clk_pixel -period 64.103 -waveform {0 32.05} [get_nets {clk_pixel}]

// HDMI side: 126 MHz serializer clock and the 25.2 MHz pixel clock
create_clock -name clk_hdmi_x5 -period 7.937 -waveform {0 3.97} [get_nets {clk_hdmi_x5}]
create_clock -name clk_hdmi -period 39.683 -waveform {0 19.84} [get_pins {clk_div_hdmi/clkdiv_inst/CLKOUT}]

// 48 kHz audio sample clock, divided from clk_hdmi in top.sv (525 pixel clocks, high for 262)
create_clock -name clk_audio -period 20833.333 -waveform {0 10416.667} [get_nets {clk_audio}]

// SPI from the ESP32 is asynchronous to everything
create_clock -name spi_io_clk -period 50 -waveform {0 25} [get_ports {pmod_companion_clk}]

// The two clock domains only meet in fb_video (frame buffer, bank select,
// OSD and audio hand-over, all through toggles or dual clock RAM)
set_clock_groups -asynchronous -group [get_clocks {clk_x5 clk_pixel}] -group [get_clocks {clk_hdmi_x5 clk_hdmi clk_audio}] -group [get_clocks {spi_io_clk}]

report_timing -hold -from_clock [all_clocks] -to_clock [all_clocks] -max_paths 20 -max_common_paths 1
report_timing -setup -from_clock [all_clocks] -to_clock [all_clocks] -max_paths 20 -max_common_paths 1
