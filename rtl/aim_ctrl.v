// Keypad as an 8-way aiming stick with an acceleration curve (updated once per
// frame).  Keys: 1 up-left, 2 up, 3 up-right, 4 left, 6 right, 7 down-left,
// 8 down, 9 down-right, 5 = re-centre pitch.  Several keys may be held.
//   held frames n < 8 : 1 unit / frame (fine aim, 1 unit = 0.088 deg = 1 px)
//   n >= 8            : n - 6 units / frame, up to MAX (16 / 24 / 32)
// Pitch is emulated by shifting the horizon (y-shearing), limited to +-160 px.
`default_nettype none
module aim_ctrl (
    input  wire               clk,
    input  wire               rst,
    input  wire               frame_tick,
    input  wire               enable,
    input  wire        [11:0] pressed,     // from keypad_scan
    input  wire        [1:0]  sens,        // DIP: max speed select
    output reg         [11:0] heading,
    output reg  signed [9:0]  hor
);
    wire left  = pressed[0] | pressed[3] | pressed[6];
    wire right = pressed[2] | pressed[5] | pressed[8];
    wire up    = pressed[0] | pressed[1] | pressed[2];
    wire down  = pressed[6] | pressed[7] | pressed[8];
    wire hmove = left ^ right;
    wire vmove = up ^ down;

    reg  [7:0] n;
    wire [7:0] maxs = (sens == 2'd0) ? 8'd16 : (sens == 2'd1) ? 8'd24 : 8'd32;
    wire [7:0] ramp = (n < 8'd8) ? 8'd1 : (n - 8'd6);
    wire [7:0] spd  = (ramp > maxs) ? maxs : ramp;

    wire signed [10:0] hor_up = hor + $signed({3'b000, spd});
    wire signed [10:0] hor_dn = hor - $signed({3'b000, spd});

    always @(posedge clk) begin
        if (rst) begin
            heading <= 12'd0;
            hor     <= 10'sd0;
            n       <= 8'd0;
        end else if (frame_tick) begin
            if (enable && (hmove || vmove)) begin
                if (n != 8'd255) n <= n + 8'd1;
            end else begin
                n <= 8'd0;
            end
            if (enable) begin
                if (hmove) heading <= right ? heading + {4'd0, spd} : heading - {4'd0, spd};
                if (pressed[4])
                    hor <= 10'sd0;
                else if (vmove) begin
                    // looking up moves the scene down the screen (+hor)
                    if (up) hor <= (hor_up > 11'sd160)  ? 10'sd160  : hor_up[9:0];
                    else    hor <= (hor_dn < -11'sd160) ? -10'sd160 : hor_dn[9:0];
                end
            end
        end
    end
endmodule
`default_nettype wire
