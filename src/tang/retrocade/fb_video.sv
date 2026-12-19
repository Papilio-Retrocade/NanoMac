/*
    fb_video.sv - frame buffer between the Mac Plus video and HDMI

    The Mac Plus video is 512x342, 1 bit per pixel, with its own odd timing
    (704x370 total at 15.6 MHz, 22.16 kHz line rate, 59.9 Hz). Upstream NanoMac
    sends that straight to HDMI, which many monitors and capture cards refuse.

    Here the Mac pixels are captured into a block RAM frame buffer on the Mac
    clock and read out on a second clock as standard CEA 640x480 at 60 Hz, with
    the 512x342 picture centered (64 pixels left and right, 69 lines top and
    bottom, black borders). The on-screen display is drawn on the HDMI side.

    Memory: the picture is 512 x 342 = 175104 bits = exactly 9728 words of 18 bits.
    The pixels are stored as one continuous bit stream in raster order, 18 per
    block RAM word (the 18 bit mode uses the parity bits too), which takes 10
    block RAMs per buffer. The stock Nano 20K design already uses 25 of the 46
    block RAMs of the GW2A-18, so two buffers at 10 each just fit (45), where 16
    bit words with 32 per line would have needed 11 per buffer.

    Two buffers are used: the Mac writes one while HDMI reads the other, and they
    swap at the end of the Mac's visible frame. HDMI picks the buffer just before
    its first picture line. As HDMI reads a line faster (31.8 us) than the Mac
    writes one (45.1 us) it can never catch the writer, so the picture does not
    tear, although the two frame rates differ by 0.1 %.

    Pixel timing is taken from the same hsync/vsync counters the upstream
    video_analyzer used to place the picture in its HDMI frame: the first
    visible pixel is 183 clocks after the falling edge of hsync, on the line
    where the vsync-synchronized line counter is 27.
*/

module fb_video #(
    // position of the 512x342 picture inside the 640x480 frame
    parameter X0 = 64,
    parameter Y0 = 69,
    // bring-up aid: draw the 256 bits of dbg as a 32 x 8 grid of squares in the
    // black border above the picture (white = 1, dark gray = 0)
    parameter DEBUG = 0
) (
    // ---- Mac side, 15.6 MHz ----
    input         clk_mac,
    input         reset_mac,
    input         pix,          // 1 = white
    input         hs_n,
    input         vs_n,

    // ---- HDMI side, 25.2 MHz ----
    input         clk_hdmi,
    input         reset_hdmi,
    input  [10:0] cx,           // position of the pixel rgb is wanted for
    input  [9:0]  cy,
    output [23:0] rgb,

    // ---- on-screen display commands, Mac clock ----
    input         osd_strobe,
    input         osd_start,
    input  [7:0]  osd_data,

    // ---- debug bits, Mac clock (only used if DEBUG=1) ----
    input  [255:0] dbg
);

// ------------------------------------------------------------------
// Mac side: find the visible part of the picture and store it
// ------------------------------------------------------------------

localparam [11:0] H_FIRST = 12'd183;   // hcnt of the first visible pixel
localparam [9:0]  V_FIRST = 10'd27;    // vcnt of the first visible line

reg hsD, vsD;
reg [11:0] hcnt;
reg [9:0]  vcnt;

always @(posedge clk_mac) begin
    hsD <= hs_n;

    if(!hs_n && hsD) begin
        // begin of hsync, falling edge
        hcnt <= 12'd0;

        // vsync is only looked at once per line, as the analyzer did
        vsD <= vs_n;
        if(!vs_n && vsD)
            vcnt <= 10'd0;
        else
            vcnt <= vcnt + 10'd1;
    end else
        hcnt <= hcnt + 12'd1;
end

wire [11:0] hx = hcnt - H_FIRST;       // picture x, valid when h_vis
wire [9:0]  vy = vcnt - V_FIRST;       // picture y, valid when v_vis
wire h_vis = hcnt >= H_FIRST && hcnt < H_FIRST + 12'd512;
wire v_vis = vcnt >= V_FIRST && vcnt < V_FIRST + 10'd342;

// collect 18 pixels (first pixel in the msb), then write the word
reg [16:0] shift;
reg [4:0]  bit_cnt;
reg [13:0] wr_addr;      // word address inside a buffer
reg [17:0] wr_data;
reg        wr_en;
reg        wr_bank;      // buffer being written
reg        v_visD;

always @(posedge clk_mac) begin
    wr_en <= 1'b0;
    v_visD <= v_vis;

    if(reset_mac) begin
        wr_bank <= 1'b0;
    end else begin
        // swap buffers when the visible part of the frame ends
        if(v_visD && !v_vis)
            wr_bank <= !wr_bank;

        // the address moves on after the word has been written
        if(wr_en)
            wr_addr <= wr_addr + 14'd1;

        if(!v_vis) begin
            // outside the picture: start over for the next frame
            wr_addr <= 14'd0;
            bit_cnt <= 5'd0;
        end else if(h_vis) begin
            shift <= { shift[15:0], pix };
            if(bit_cnt == 5'd17) begin
                wr_data <= { shift, pix };
                wr_en <= 1'b1;
                bit_cnt <= 5'd0;
            end else
                bit_cnt <= bit_cnt + 5'd1;
        end
    end
end

// ------------------------------------------------------------------
// the two buffers
// ------------------------------------------------------------------

// Each buffer is ten 1024 x 18 slabs (one BSRAM each). One 9728 x 18
// array makes Gowin pick the 16K x 1 shape and use 18 BSRAM per buffer.
localparam SLABS = 10;
reg [17:0] rd_a [0:SLABS-1];
reg [17:0] rd_b [0:SLABS-1];
reg [13:0] rd_addr;    // word the shift register loads next
genvar gi;
generate
    for(gi = 0; gi < SLABS; gi = gi + 1) begin : slab
        (* syn_ramstyle = "block_ram" *) reg [17:0] ma [0:1023];
        (* syn_ramstyle = "block_ram" *) reg [17:0] mb [0:1023];
        always @(posedge clk_mac) begin
            if(wr_en && !wr_bank && wr_addr[13:10] == gi) ma[wr_addr[9:0]] <= wr_data;
            if(wr_en &&  wr_bank && wr_addr[13:10] == gi) mb[wr_addr[9:0]] <= wr_data;
        end
        always @(posedge clk_hdmi) begin
            rd_a[gi] <= ma[rd_addr[9:0]];
            rd_b[gi] <= mb[rd_addr[9:0]];
        end
    end
endgenerate

// ------------------------------------------------------------------
// HDMI side
// ------------------------------------------------------------------

// wr_bank into the HDMI clock domain
reg [1:0] wr_bank_s;
always @(posedge clk_hdmi) wr_bank_s <= { wr_bank_s[0], wr_bank };

// buffer HDMI shows: the one the Mac completed last, chosen just before
// the first picture line
reg rd_bank;
always @(posedge clk_hdmi)
    if(cx == 11'd0 && cy == Y0 - 2)
        rd_bank <= !wr_bank_s[1];

// The picture is read as the same continuous stream it was written as.
wire in_pic = cx >= X0 && cx < X0 + 512 && cy >= Y0 && cy < Y0 + 342;
wire pre_pic = cx == X0 - 1 && cy == Y0;       // clock before the first pixel
wire frame_start = cx == 11'd0 && cy == Y0 - 2;

reg [3:0] rd_slab;     // slab of the address the RAM output belongs to
always @(posedge clk_hdmi) rd_slab <= rd_addr[13:10];
wire [17:0] q_a = rd_a[rd_slab];
wire [17:0] q_b = rd_b[rd_slab];
wire [17:0] q = rd_bank ? q_b : q_a;

reg [17:0] sh;
reg [4:0]  cnt;        // pixels already shifted out of sh
wire load = pre_pic || (in_pic && cnt == 5'd17);

always @(posedge clk_hdmi) begin
    if(frame_start)
        rd_addr <= 14'd0;
    else if(load)
        rd_addr <= rd_addr + 14'd1;

    if(load) begin
        sh <= q;
        cnt <= 5'd0;
    end else if(in_pic) begin
        sh <= { sh[16:0], 1'b0 };
        cnt <= cnt + 5'd1;
    end
end

wire pic_pix = in_pic && sh[17];


// ------------------------------------------------------------------
// OSD on the HDMI side
// ------------------------------------------------------------------

// OSD commands come in on the Mac clock as a one clock strobe. Turn the
// strobe into a toggle, bring it over and turn it back into a strobe. The
// data bytes stay stable for many clocks after the strobe.
reg osd_tog;
always @(posedge clk_mac) begin
    if(reset_mac) osd_tog <= 1'b0;
    else if(osd_strobe) osd_tog <= !osd_tog;
end

reg [2:0] osd_tog_s;
reg       osd_start_h;
reg [7:0] osd_data_h;
always @(posedge clk_hdmi) begin
    osd_tog_s <= { osd_tog_s[1:0], osd_tog };
    osd_start_h <= osd_start;
    osd_data_h <= osd_data;
end
wire osd_strobe_h = osd_tog_s[2] ^ osd_tog_s[1];

// the OSD measures hsync/vsync to center itself
wire hs_o = !(cx >= 11'd656 && cx < 11'd752);
wire vs_o = !(cy >= 10'd490 && cy < 10'd492);

wire [5:0] osd_r, osd_g, osd_b;

osd_u8g2 #(.H_OFFSET(-32), .V_OFFSET(12)) osd_u8g2 (
    .clk(clk_hdmi),
    .reset(reset_hdmi),

    .data_in_strobe(osd_strobe_h),
    .data_in_start(osd_start_h),
    .data_in(osd_data_h),

    .hs(hs_o),
    .vs(vs_o),

    .r_in({6{pic_pix}}),
    .g_in({6{pic_pix}}),
    .b_in({6{pic_pix}}),

    .r_out(osd_r),
    .g_out(osd_g),
    .b_out(osd_b)
);

wire [23:0] osd_rgb = { osd_r, 2'b00, osd_g, 2'b00, osd_b, 2'b00 };

generate if(DEBUG) begin : dbgov
    reg [255:0] d1, d2;
    always @(posedge clk_hdmi) begin d1 <= dbg; d2 <= d1; end
    wire [10:0] dx = cx - 11'd64;
    wire [9:0]  dy = cy - 10'd4;
    wire in_grid = cx >= 11'd64 && cx < 11'd576 && cy >= 10'd4 && cy < 10'd68;
    wire in_sq = dx[3:0] >= 4'd2 && dx[3:0] <= 4'd13 && dy[2:0] >= 3'd1 && dy[2:0] <= 3'd6;
    wire [7:0] idx = { dy[5:3], 5'd0 } + (8'd31 - { 3'd0, dx[8:4] });
    wire bit_v = d2[idx];
    assign rgb = (in_grid && in_sq) ? (bit_v ? 24'hffffff : 24'h303030) : osd_rgb;
end else begin : nodbg
    assign rgb = osd_rgb;
end endgenerate

endmodule
