// sin / cos of a 12-bit angle (4096 units per turn), Q1.14 signed.
// Quarter-wave table rom_sinq holds sin for 0..1024 units.
`default_nettype none
module trig12 (
    input  wire        [11:0] a,
    output wire signed [15:0] s,
    output wire signed [15:0] c
);
    wire [11:0] ac = a + 12'd1024;          // cos(a) = sin(a + 90 deg)

    wire [10:0] s_idx = a[10]  ? (11'd1024 - {1'b0, a[9:0]})  : {1'b0, a[9:0]};
    wire [10:0] c_idx = ac[10] ? (11'd1024 - {1'b0, ac[9:0]}) : {1'b0, ac[9:0]};
    wire [14:0] s_mag, c_mag;

    rom_sinq u_s (.addr(s_idx), .data(s_mag));
    rom_sinq u_c (.addr(c_idx), .data(c_mag));

    assign s = a[11]  ? -$signed({1'b0, s_mag}) : $signed({1'b0, s_mag});
    assign c = ac[11] ? -$signed({1'b0, c_mag}) : $signed({1'b0, c_mag});
endmodule
`default_nettype wire
