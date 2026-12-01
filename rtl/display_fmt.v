// Builds the 16x2 Text LCD contents (ASCII) and the 8 seven-segment digits.
// text[255:128] = line 1, text[127:0] = line 2, first character in the MSBs.
// digits: 8 x 5 bit {blank, hex}, digit 7 = leftmost (seg_com[7]).
`default_nettype none
module display_fmt (
    input  wire [1:0]   state,
    input  wire [1:0]   mode,
    input  wire [1:0]   mode_sel,
    input  wire         react_go,
    input  wire [9:0]   shots,
    input  wire [9:0]   hits,
    input  wire [13:0]  last_ms,
    input  wire [13:0]  best_ms,
    input  wire [13:0]  avg_ms,
    input  wire [6:0]   acc_pct,
    input  wire [6:0]   trk_pct,
    input  wire [6:0]   remain,
    output reg  [255:0] text,
    output reg  [39:0]  digits
);
    // ---- binary -> 4 BCD digits (double dabble), input clamped to 9999 ----
    function [15:0] bcd4;
        input [13:0] v_in;
        reg   [29:0] s;
        integer k;
        begin
            s = {16'd0, (v_in > 14'd9999) ? 14'd9999 : v_in};
            for (k = 0; k < 14; k = k + 1) begin
                if (s[17:14] >= 4'd5) s[17:14] = s[17:14] + 4'd3;
                if (s[21:18] >= 4'd5) s[21:18] = s[21:18] + 4'd3;
                if (s[25:22] >= 4'd5) s[25:22] = s[25:22] + 4'd3;
                if (s[29:26] >= 4'd5) s[29:26] = s[29:26] + 4'd3;
                s = s << 1;
            end
            bcd4 = s[29:14];
        end
    endfunction

    function [31:0] asc4;               // 4 ASCII digits
        input [13:0] v;
        reg [15:0] b;
        begin
            b = bcd4(v);
            asc4 = {4'h3, b[15:12], 4'h3, b[11:8], 4'h3, b[7:4], 4'h3, b[3:0]};
        end
    endfunction

    function [23:0] asc3;               // 3 ASCII digits (0..999)
        input [13:0] v;
        reg [15:0] b;
        begin
            b = bcd4(v);
            asc3 = {4'h3, b[11:8], 4'h3, b[7:4], 4'h3, b[3:0]};
        end
    endfunction

    function [39:0] name5;
        input [1:0] m;
        begin
            case (m)
                2'd0: name5 = "FLICK";
                2'd1: name5 = "GRID ";
                2'd2: name5 = "TRACK";
                default: name5 = "REACT";
            endcase
        end
    endfunction

    wire [15:0] b_last = bcd4(last_ms);
    wire [15:0] b_rem  = bcd4({7'd0, remain});
    wire [15:0] b_hits = bcd4({4'd0, hits});
    wire [15:0] b_trk  = bcd4({7'd0, trk_pct});

    reg [127:0] l1, l2;
    always @* begin
        if (state == 2'd0) begin
            l1 = "AIM TRAINER  *GO";
            l2 = {"MODE ", name5(mode_sel), " DIP12"};
        end else begin
            // ---- line 1 ----
            if (state == 2'd2)
                l1 = {"END ", name5(mode), " *NEXT "};
            else case (mode)
                2'd2:    l1 = "TRACK  HOLD FIRE";
                2'd3:    l1 = {"REACT T", 4'h3, b_hits[3:0], "/5 ", react_go ? "GO! " : "WAIT", " "};
                default: l1 = {name5(mode), " H", asc3({4'd0, hits}), "/S", asc3({4'd0, shots}), " "};
            endcase
            // ---- line 2 ----
            case (mode)
                // "LEFT 25s ON 085%"  (leading digit of the seconds replaced by a space)
                2'd2:    l2 = {"LEFT", (asc3({7'd0, remain}) & 24'h00FFFF) | 24'h200000, "s ON ",
                               asc3({7'd0, trk_pct}), "%"};
                2'd3:    l2 = {"AV ", asc4(avg_ms), " BS ", asc4(best_ms), " "};
                default: l2 = {"AV ", asc4(avg_ms), "  AC ", asc3({7'd0, acc_pct}), "%"};
            endcase
        end
        text = {l1, l2};

        // ---- 7-segment: [7:4] last time (ms), [3:0] remaining / trials ----
        if (state == 2'd0) begin
            digits = {5'h10, 5'h10, 5'h10, 5'h10, 5'h10, 5'h10, 5'h10, {3'b000, mode_sel} + 5'd1};
        end else begin
            digits[39:20] = {1'b0, b_last[15:12], 1'b0, b_last[11:8], 1'b0, b_last[7:4], 1'b0, b_last[3:0]};
            case (mode)
                2'd2:    digits[19:0] = {5'h10, 1'b0, b_trk[11:8], 1'b0, b_trk[7:4], 1'b0, b_trk[3:0]};
                2'd3:    digits[19:0] = {5'h10, 5'h10, 5'h10, 1'b0, b_hits[3:0]};
                default: digits[19:0] = {5'h10, 1'b0, b_rem[11:8], 1'b0, b_rem[7:4], 1'b0, b_rem[3:0]};
            endcase
        end
    end
endmodule
`default_nettype wire
