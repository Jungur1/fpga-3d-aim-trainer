// Self-driving test wrapper (synthesizable, no testbench language needed):
//   1. reset, then start raycaster + sprite projector for heading HD
//   2. from cycle 100000, scan rows Y0..Y0+NROWS-1 through the render pipeline
// Outputs one pixel per clock (ox, oy, ovalid, r, g, b), aligned for the
// 3-clock render latency.  tools/check_sim.py runs it in Yosys `sim` and
// compares every pixel with tools/golden_model.py.
`default_nettype none
module tb_frame #(
    parameter [11:0] HD    = 12'd0,
    parameter        HOR   = 0,
    parameter [8:0]  Y0    = 9'd200,
    parameter [8:0]  NROWS = 9'd80
) (
    input  wire        clk,
    output reg  [9:0]  ox,
    output reg  [8:0]  oy,
    output reg         ovalid,
    output wire [7:0]  r,
    output wire [7:0]  g,
    output wire [7:0]  b,
    output wire [2:0]  vis,
    output wire [47:0] cx_bus,
    output wire [47:0] cy_bus,
    output wire [8:0]  center_h
);
    reg [19:0] cyc = 20'd0;
    always @(posedge clk) cyc <= cyc + 20'd1;
    wire rst   = (cyc < 20'd4);
    wire start = (cyc == 20'd8);

    wire signed [9:0] hor = HOR;

    // targets identical to golden_model.py main()
    wire [11:0] p0 = HD + 12'd120;
    wire [11:0] p1 = HD - 12'd200;
    wire [11:0] p2 = HD + 12'd30;
    wire [35:0] phi_bus = {p2, p1, p0};
    wire [38:0] d_bus   = {13'd6144, 13'd5120, 13'd3584};
    wire [32:0] z_bus   = {11'd700, 11'd380, 11'd512};

    wire        we, rc_busy;
    wire [9:0]  waddr;
    wire [15:0] wdata;
    raycaster u_rc (.clk(clk), .rst(rst), .start(start), .heading(HD),
                    .pos_x(15'd8192), .pos_y(15'd8192), .busy(rc_busy),
                    .we(we), .waddr(waddr), .wdata(wdata), .center_h(center_h));

    wire        sp_busy;
    wire [65:0] r2_bus;
    wire [32:0] ht_bus;
    sprite_proj u_sp (.clk(clk), .rst(rst), .start(start), .heading(HD), .hor(hor),
                      .rq(11'd256), .act(3'b111), .phi_bus(phi_bus), .d_bus(d_bus),
                      .z_bus(z_bus), .busy(sp_busy), .vis(vis), .cx_bus(cx_bus),
                      .cy_bus(cy_bus), .r2_bus(r2_bus), .ht_bus(ht_bus));

    // scan generator
    reg [9:0] sx = 10'd0;
    reg [8:0] sy = Y0;
    reg       scan = 1'b0;
    always @(posedge clk) begin
        if (cyc == 20'd100000) scan <= 1'b1;
        if (scan) begin
            if (sx == 10'd799) begin
                sx <= 10'd0;
                sy <= sy + 9'd1;
                if (sy == Y0 + NROWS - 9'd1) scan <= 1'b0;
            end else begin
                sx <= sx + 10'd1;
            end
        end
    end

    wire [15:0] colq;
    col_buf u_cb (.clk(clk), .we(we), .waddr({1'b0, waddr}), .wdata(wdata),
                  .raddr({1'b0, sx}), .rdata(colq));

    render u_r (.clk(clk), .px0(sx), .py0(sy), .colq(colq), .hor(hor), .vis(vis),
                .show(3'b111), .cx_bus(cx_bus), .cy_bus(cy_bus), .r2_bus(r2_bus),
                .ht_bus(ht_bus), .overlay(2'd0), .r(r), .g(g), .b(b));

    // align coordinates with the 3-clock render latency
    reg [9:0] x1, x2;
    reg [8:0] y1, y2;
    reg       v1, v2;
    always @(posedge clk) begin
        x1 <= sx;  y1 <= sy;  v1 <= scan;
        x2 <= x1;  y2 <= y1;  v2 <= v1;
        ox <= x2;  oy <= y2;  ovalid <= v2;
    end
endmodule
`default_nettype wire
