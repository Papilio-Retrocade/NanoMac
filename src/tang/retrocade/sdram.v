//
// sdram.v
//
// sdram controller for NanoMac on the Papilio Retrocade
//
// Derived from the Tang Nano 20k version (Till Harbaum, GPL-3.0) in
// ../nano20k/sdram.v. The Nano 20k has a 32 bit wide on-chip SDRAM, so the
// original controller read 32 bits and picked one 16 bit half with addr[0].
// The Retrocade has an external MiSTer style 16 bit SDRAM module (one chip,
// 13 bit row/column address, 2 banks selected by BA, no CKE pin), so every
// access is one 16 bit word and the data bus is 16 bit wide.
//
// The access schedule is unchanged: the Mac core hands in busPhase, an access
// starts when phase == 2, and the data is valid before the core samples it.
//
// This source file is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published
// by the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//

module sdram (

	output		  sd_clk, // sd clock
	inout [15:0]	  sd_data, // 16 bit bidirectional data bus
	output reg [12:0] sd_addr, // 13 bit multiplexed address bus
	output [1:0]	  sd_dqm, // two byte masks
	output reg [1:0]  sd_ba, // two banks
	output		  sd_cs, // a single chip select
	output		  sd_we, // write enable
	output		  sd_ras, // row address select
	output		  sd_cas, // columns address select

	// cpu/chipset interface
	input		  clk, // 15.6 MHz, same clock as the mac core
	input		  reset_n, // init signal after FPGA config to initialize RAM
	input [2:0]	  phase,

	output		  ready, // ram is ready and has been initialized
	input [15:0]	  din, // data input from chipset/cpu
	output [15:0]	  dout,
	input [21:0]	  addr, // 22 bit word address
	input [1:0]	  ds, // upper/lower data strobe, active low (as the DQM mask)
	input		  oe, // cpu/chipset requests read
	input		  we    // cpu/chipset requests write
);

// the module's clock input sees the data half a clock after the command
assign sd_clk = ~clk;

// Return data in read state directly and afterwards latched. This makes sure
// data is returned as fast as possible and as long as possible
reg [15:0] doutD;
assign dout = (state == STATE_READ && !we)?sd_data:doutD;

localparam RASCAS_DELAY   = 3'd1;   // tRCD=15ns -> 1 cycle@15.6MHz
localparam BURST_LENGTH   = 3'b000; // 000=1, 001=2, 010=4, 011=8
localparam ACCESS_TYPE    = 1'b0;   // 0=sequential, 1=interleaved
localparam CAS_LATENCY    = 3'd2;   // 2/3 allowed
localparam OP_MODE        = 2'b00;  // only 00 (standard operation) allowed
localparam NO_WRITE_BURST = 1'b1;   // 0= write burst enabled, 1=only single access write

localparam [12:0] MODE = { 3'b000, NO_WRITE_BURST, OP_MODE, CAS_LATENCY, ACCESS_TYPE, BURST_LENGTH};

// ---------------------------------------------------------------------
// ------------------------ cycle state machine ------------------------
// ---------------------------------------------------------------------

localparam STATE_IDLE      = 3'd0;   // first state in cycle
localparam STATE_CMD_CONT  = STATE_IDLE + RASCAS_DELAY; // command can be continued
localparam STATE_READ      = STATE_CMD_CONT + CAS_LATENCY + 3'd1;
localparam STATE_LAST      = STATE_READ;  // last state in cycle

// ---------------------------------------------------------------------
// --------------------------- startup/reset ---------------------------
// ---------------------------------------------------------------------

reg [2:0] state;
reg [4:0] init_state;

// wait ~1ms after FPGA config is done before going into normal operation.
// The initialization (precharge, two refreshes, load mode) takes place
// in the last cycles of the reset.
assign ready = !(|init_state);

// ---------------------------------------------------------------------
// ------------------ generate ram control signals ---------------------
// ---------------------------------------------------------------------

// all possible commands
localparam CMD_INHIBIT         = 4'b1111;
localparam CMD_NOP             = 4'b0111;
localparam CMD_ACTIVE          = 4'b0011;
localparam CMD_READ            = 4'b0101;
localparam CMD_WRITE           = 4'b0100;
localparam CMD_BURST_TERMINATE = 4'b0110;
localparam CMD_PRECHARGE       = 4'b0010;
localparam CMD_AUTO_REFRESH    = 4'b0001;
localparam CMD_LOAD_MODE       = 4'b0000;

reg [3:0] sd_cmd;   // current command sent to sd ram
// drive control signals according to current command
assign sd_cs  = sd_cmd[3];
assign sd_ras = sd_cmd[2];
assign sd_cas = sd_cmd[1];
assign sd_we  = sd_cmd[0];

assign sd_data = we ? din : 16'bzzzz_zzzz_zzzz_zzzz;

// the core passes ~sdram_ds, which is already the byte mask (1 = masked)
assign sd_dqm = we ? ds : 2'b00;

always @(posedge clk) begin
   sd_cmd <= CMD_INHIBIT;  // default: idle

   // init state machines runs once reset ends
   if(!reset_n) begin
      init_state <= 5'h1f;
      state <= STATE_IDLE;
   end else begin
      if(init_state != 0)
        state <= state + 3'd1;

      if((state == STATE_LAST) && (init_state != 0))
        init_state <= init_state - 5'd1;
   end

   if(init_state != 0) begin
      // initialization takes place at the end of the reset
      if(state == STATE_IDLE) begin

	 if(init_state == 13) begin
	    sd_cmd <= CMD_PRECHARGE;
	    sd_addr[10] <= 1'b1;      // precharge all banks
	 end

	 // the chip wants two auto refreshes before the mode is loaded
	 if(init_state == 8 || init_state == 6)
	    sd_cmd <= CMD_AUTO_REFRESH;

	 if(init_state == 2) begin
	    sd_cmd <= CMD_LOAD_MODE;
	    sd_addr <= MODE;
	    sd_ba <= 2'b00;
	 end

      end
   end else begin
      // normal operation, start on ...
      if(state == STATE_IDLE) begin
	// CPU_AS is valid from phase 2 and thus OE/WE are as well
        if (phase == 3'd2) begin
          if(oe || we) begin
            // RAS phase
            sd_cmd <= CMD_ACTIVE;
            sd_addr <= { 2'b00, addr[19:9] };   // row
            sd_ba <= addr[21:20];
            state <= 3'd1;
          end else
            sd_cmd <= CMD_AUTO_REFRESH;
        end
      end else begin
        // always advance state unless we are in idle state
        state <= state + 3'd1;

        // -------------------  cpu/chipset read/write ----------------------

        // CAS phase, A10 high = auto precharge
        if(state == STATE_CMD_CONT) begin
            sd_cmd <= we?CMD_WRITE:CMD_READ;
            sd_addr <= { 2'b00, 1'b1, 1'b0, addr[8:0] };
        end

        if(state > STATE_CMD_CONT && state < STATE_READ)
           sd_cmd <= CMD_NOP;

        if(state == STATE_LAST)
	  state <= STATE_IDLE;

        // read phase
        if(state == STATE_READ && !we)
            doutD <= sd_data;
      end
   end
end

endmodule
