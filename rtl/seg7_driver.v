// 8-digit multiplexed 7-segment driver (lab board):
//   seg_data = {a,b,c,d,e,f,g,dp}, active high
//   seg_com  = digit select, active low; digit i -> seg_com[i]
// One digit per 1 ms tick -> 125 Hz refresh per digit.
`default_nettype none
module seg7_driver (
    input  wire        clk,
    input  wire        rst,
    input  wire        tick,
    input  wire [39:0] digits,      // 8 x {blank, hex}
    output reg  [7:0]  seg_data,
    output reg  [7:0]  seg_com
);
    reg [2:0] i;
    wire [4:0] dg = digits[5*i +: 5];

    function [7:0] enc;
        input [3:0] v;
        begin
            case (v)
                4'h0: enc = 8'b1111_1100;  4'h1: enc = 8'b0110_0000;
                4'h2: enc = 8'b1101_1010;  4'h3: enc = 8'b1111_0010;
                4'h4: enc = 8'b0110_0110;  4'h5: enc = 8'b1011_0110;
                4'h6: enc = 8'b1011_1110;  4'h7: enc = 8'b1110_0000;
                4'h8: enc = 8'b1111_1110;  4'h9: enc = 8'b1111_0110;
                4'hA: enc = 8'b1110_1110;  4'hB: enc = 8'b0011_1110;
                4'hC: enc = 8'b1001_1100;  4'hD: enc = 8'b0111_1010;
                4'hE: enc = 8'b1001_1110;  default: enc = 8'b1000_1110;
            endcase
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            i        <= 3'd0;
            seg_data <= 8'd0;
            seg_com  <= 8'hFF;
        end else if (tick) begin
            seg_data <= dg[4] ? 8'd0 : enc(dg[3:0]);
            seg_com  <= ~(8'd1 << i);
            i        <= i + 3'd1;
        end
    end
endmodule
`default_nettype wire
