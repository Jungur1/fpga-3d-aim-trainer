// Clock-enable tick generators (no extra clock domains).
//   tick_ms  : 1 kHz   (game timers, keypad scan, 7-seg scan, motor)
//   tick_lcd : 10 kHz  (Text LCD state machine, 100 us per phase)
`default_nettype none
module ticks #(
    parameter CLK_HZ = 33_333_333
) (
    input  wire clk,
    input  wire rst,
    output reg  tick_ms,
    output reg  tick_lcd
);
    localparam integer DIV_MS  = CLK_HZ / 1000;
    localparam integer DIV_LCD = CLK_HZ / 10000;

    reg [17:0] c_ms;
    reg [15:0] c_lcd;
    always @(posedge clk) begin
        tick_ms  <= 1'b0;
        tick_lcd <= 1'b0;
        if (rst) begin
            c_ms  <= 18'd0;
            c_lcd <= 16'd0;
        end else begin
            if (c_ms == DIV_MS - 1) begin
                c_ms    <= 18'd0;
                tick_ms <= 1'b1;
            end else begin
                c_ms <= c_ms + 18'd1;
            end
            if (c_lcd == DIV_LCD - 1) begin
                c_lcd    <= 16'd0;
                tick_lcd <= 1'b1;
            end else begin
                c_lcd <= c_lcd + 16'd1;
            end
        end
    end
endmodule

// 2-flop synchroniser + rising-edge detector for buttons / DIP switches.
module sync_edge #(
    parameter W = 1
) (
    input  wire         clk,
    input  wire [W-1:0] din,
    output wire [W-1:0] level,
    output wire [W-1:0] rise
);
    reg [W-1:0] s0, s1, s2;
    always @(posedge clk) begin
        s0 <= din;
        s1 <= s0;
        s2 <= s1;
    end
    assign level = s1;
    assign rise  = s1 & ~s2;
endmodule

// 16-bit Galois LFSR (taps 0xB400), free running.
module lfsr16 (
    input  wire        clk,
    input  wire        rst,
    output reg  [15:0] q
);
    always @(posedge clk) begin
        if (rst) q <= 16'hACE1;
        else     q <= q[0] ? ((q >> 1) ^ 16'hB400) : (q >> 1);
    end
endmodule
`default_nettype wire
