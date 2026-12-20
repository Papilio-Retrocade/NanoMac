// Testbench for src/tang/retrocade/fb_video.sv
//
// Drives the frame buffer with a synthetic Mac video stream (704x370 timing from
// videoTimer.v, hsync low for xpos 526..529, vsync low for ypos 342..346, picture
// pixels seen LAT clocks late as with the real core) and checks that the 512x342
// picture comes out of the HDMI side exactly at x 64.., y 69.. of 640x480.
//
// iverilog -g2012 -o fb_video_tb.vvp fb_video_tb.sv ../src/tang/retrocade/fb_video.sv osd_u8g2_sim.v
// vvp fb_video_tb.vvp
// (iverilog -P fb_video_tb.Y_INIT=150 tries another phase between the Mac and HDMI frames)
//
// iverilog does not accept osd_u8g2.v as is (names used before their declaration);
// osd_u8g2_sim.v is a copy with those declarations moved up.
// Result Dec 17 2026: 175104 picture pixels checked, 0 wrong, 0 non black border pixels.

`timescale 1ns/1ps

module fb_video_tb;

parameter Y_INIT = 0;  // starting line of the Mac video, to try different phases between the two frame rates
parameter LAT = 6;   // the pixel appears LAT+1 = 7 clocks after xpos, as the upstream analyzer constants imply

reg clk_mac = 0, clk_hdmi = 0;
always #32.05 clk_mac = ~clk_mac;     // 15.6 MHz
always #19.84 clk_hdmi = ~clk_hdmi;   // 25.2 MHz

// ---- Mac video ----
reg [9:0] xpos = 0;
reg [8:0] ypos = Y_INIT;
reg hs_n = 1, vs_n = 1;

// frame number, to find out if a displayed frame is a mix of two Mac frames (a tear)
reg [7:0] fno = 0;

function pic(input [9:0] x, input [9:0] y, input [7:0] f);
    // 1 pixel frame, plus a pseudo random pattern that changes with every frame,
    // plus the frame number in three marker pixels in line 1
    pic = (x == 0 || x == 511 || y == 0 || y == 341) ? 1'b1 :
          (y == 1 && x == 1) ? f[0] :
          (y == 1 && x == 2) ? f[1] :
          (y == 1 && x == 3) ? f[2] :
          ((((x * 7 + y * 13 + (x >> 3) * (y >> 2)) % 5) == 0) ^ (f[0] && ((x + y) % 7 == 0)) ^ (f[1] && ((x * 3 + y) % 11 == 0)) ^ (f[2] && ((x + 2 * y) % 13 == 0)));
endfunction

reg pix = 0;
reg [LAT:0] pipe = 0;     // delay line for the pixel
always @(posedge clk_mac) begin
    if(xpos == 703) begin
        xpos <= 0;
        ypos <= (ypos == 369) ? 0 : ypos + 1;
        if(ypos == 369) fno <= fno + 1;
    end else
        xpos <= xpos + 1;

    hs_n <= ~(xpos >= 526 && xpos <= 529);
    vs_n <= ~(ypos >= 342 && ypos <= 346);

    pipe <= { pipe[LAT-1:0], (xpos < 512 && ypos < 342) ? pic(xpos, ypos, fno) : 1'b0 };
    pix <= pipe[LAT-1];
end

// ---- HDMI timing, as hdmi_640x480 counts ----
reg [10:0] cx = 0;
reg [9:0]  cy = 0;
always @(posedge clk_hdmi) begin
    if(cx == 799) begin
        cx <= 0;
        cy <= (cy == 524) ? 0 : cy + 1;
    end else
        cx <= cx + 1;
end

wire [23:0] rgb;
reg reset = 1;
initial begin #1000; reset = 0; end

fb_video dut (
    .clk_mac(clk_mac), .reset_mac(reset), .pix(pix), .hs_n(hs_n), .vs_n(vs_n),
    .clk_hdmi(clk_hdmi), .reset_hdmi(reset), .cx(cx), .cy(cy), .rgb(rgb),
    .osd_strobe(1'b0), .osd_start(1'b0), .osd_data(8'h00)
);

// ---- check the HDMI frames 3 to 12: every one must be exactly one Mac frame ----
integer frame = 0;
integer errors = 0, checked = 0, border_errors = 0, tears = 0, frames_ok = 0;
reg [7:0] seen_f;
reg [7:0] pic_mem [0:1];
reg [0:0] hdmi_pix [0:511][0:341];   // the displayed picture, collected during the frame
integer ix, iy, mism;
reg [10:0] pcx; reg [9:0] pcy;
always @(posedge clk_hdmi) begin
    if(cx == 0 && cy == 0) begin
        // evaluate the frame that just ended
        if(frame >= 3 && frame <= 12) begin
            seen_f = { 5'd0, hdmi_pix[3][1], hdmi_pix[2][1], hdmi_pix[1][1] };
            mism = 0;
            for(iy = 0; iy < 342; iy = iy + 1)
                for(ix = 0; ix < 512; ix = ix + 1)
                    if(hdmi_pix[ix][iy] !== pic(ix, iy, seen_f)) mism = mism + 1;
            checked = checked + 512*342;
            errors = errors + mism;
            if(mism != 0) begin tears = tears + 1; $display("HDMI frame %0d is not a single Mac frame (marker says Mac frame %0d), %0d pixels differ", frame, seen_f, mism); end
            else frames_ok = frames_ok + 1;
        end
        frame <= frame + 1;
    end
    if(cx >= 64 && cx < 576 && cy >= 69 && cy < 411)
        hdmi_pix[cx - 64][cy - 69] = (rgb[23:16] != 0);
    else if(frame >= 3 && rgb != 0)
        border_errors = border_errors + 1;
    if(frame == 14) begin
        $display("LAT=%0d: %0d HDMI frames fully correct, %0d torn, %0d wrong pixels of %0d, %0d non black border pixels", LAT, frames_ok, tears, errors, checked, border_errors);
        if(frames_ok != 10 || tears != 0 || errors != 0 || border_errors != 0)
            $fatal(1, "fb_video_tb FAILED");
        $finish;
    end
end

endmodule
