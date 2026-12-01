// 800x480 TFT timing, identical counters to the week-11 lab controller:
//   h: 0..1055, v: 0..524, active h 211..1010, v 23..502 (DE mode).
// Outputs pixel coordinates and the raw (un-delayed) control signals; the
// top level delays DE/HSYNC/VSYNC by the render pipeline latency.
`default_nettype none
module tft_timing (
    input  wire        clk,
    input  wire        rst,
    output reg  [10:0] h,
    output reg  [9:0]  v,
    output wire        active,       // inside 800x480 window
    output wire [9:0]  px,           // 0..799 when active
    output wire [8:0]  py,           // 0..479 when active
    output wire        hsync_n,      // low for one clock at h = 1055 (as in lab)
    output wire        vsync_n,      // low during line 524
    output wire        frame_start   // one clock at h = 0, v = 0
);
    always @(posedge clk) begin
        if (rst) begin
            h <= 11'd0;
            v <= 10'd0;
        end else if (h == 11'd1055) begin
            h <= 11'd0;
            v <= (v == 10'd524) ? 10'd0 : v + 10'd1;
        end else begin
            h <= h + 11'd1;
        end
    end

    wire act_h = (h > 11'd210) && (h <= 11'd1010);
    wire act_v = (v > 10'd22)  && (v <= 10'd502);
    assign active      = act_h && act_v;
    wire [10:0] pxw    = h - 11'd211;
    wire [9:0]  pyw    = v - 10'd23;
    assign px          = pxw[9:0];
    assign py          = pyw[8:0];
    assign hsync_n     = (h != 11'd1055);
    assign vsync_n     = (v != 10'd524);
    assign frame_start = (h == 11'd0) && (v == 10'd0);
endmodule
`default_nettype wire
