// 3x4 keypad scanner (rows driven one-hot high, columns read; manual pin names
// KEYPAD_R0..R3 / KEYPAD_C0..C2).  One row per 1 ms tick -> full scan 4 ms.
// pressed[i]: i = row*3 + col, i.e. keys 1,2,3,4,5,6,7,8,9,*,0,#
// code: 0..9 digits, 10 = '*', 11 = '#', 15 = none (lowest index wins)
`default_nettype none
module keypad_scan (
    input  wire        clk,
    input  wire        rst,
    input  wire        tick,
    input  wire [2:0]  col,
    output reg  [3:0]  row,
    output reg  [11:0] pressed,
    output reg  [3:0]  code
);
    reg [2:0]  c0, c1;                 // synchroniser
    reg [1:0]  ri;
    reg [11:0] mat;

    always @(posedge clk) begin
        c0 <= col;
        c1 <= c0;
    end

    function [3:0] idx2code;
        input [3:0] i;
        begin
            case (i)
                4'd0: idx2code = 4'd1;   4'd1: idx2code = 4'd2;   4'd2: idx2code = 4'd3;
                4'd3: idx2code = 4'd4;   4'd4: idx2code = 4'd5;   4'd5: idx2code = 4'd6;
                4'd6: idx2code = 4'd7;   4'd7: idx2code = 4'd8;   4'd8: idx2code = 4'd9;
                4'd9: idx2code = 4'd10;  4'd10: idx2code = 4'd0;  4'd11: idx2code = 4'd11;
                default: idx2code = 4'd15;
            endcase
        end
    endfunction

    reg [11:0] nm;
    reg [3:0]  ncode;
    integer k;
    always @(posedge clk) begin
        if (rst) begin
            ri      <= 2'd0;
            row     <= 4'b0001;
            mat     <= 12'd0;
            pressed <= 12'd0;
            code    <= 4'd15;
        end else if (tick) begin
            // sample the columns of the row that has been driven for 1 ms
            nm = mat;
            nm[ri*3 +: 3] = c1;
            mat <= nm;
            if (ri == 2'd3) begin
                pressed <= nm;
                ncode = 4'd15;
                for (k = 11; k >= 0; k = k - 1)
                    if (nm[k]) ncode = idx2code(k[3:0]);
                code <= ncode;
            end
            ri  <= ri + 2'd1;
            row <= 4'b0001 << (ri + 2'd1);
        end
    end
endmodule
`default_nettype wire
