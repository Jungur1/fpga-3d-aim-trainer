// 16x16 arena: border walls (alternating panels 1/2) + four pillars (3).
// Out-of-range cells (>15) read as wall so a ray can never escape.
// Mirrors arena_cell() in tools/golden_model.py
`default_nettype none
module arena_map (
    input  wire [4:0] mx,
    input  wire [4:0] my,
    output reg  [2:0] map_cell
);
    wire border = (mx == 5'd0) || (mx == 5'd15) || (my == 5'd0) || (my == 5'd15);
    wire pillar = ((mx == 5'd2) || (mx == 5'd13)) && ((my == 5'd2) || (my == 5'd13));
    always @* begin
        if (mx > 5'd15 || my > 5'd15) map_cell = 3'd1;
        else if (border)              map_cell = 3'd1 + {2'b00, mx[0] ^ my[0]};
        else if (pillar)              map_cell = 3'd3;
        else                          map_cell = 3'd0;
    end
endmodule
`default_nettype wire
