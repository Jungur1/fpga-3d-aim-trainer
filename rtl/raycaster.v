// Column raycaster: on `start`, casts 800 rays (one per screen column) through
// the arena with DDA and writes {typ, side, h} for each column to col_buf.
// About 40..70 clocks per column -> < 60k clocks per frame (frame = 554,400).
// Bit-exact twin: raycast_column() in tools/golden_model.py
`default_nettype none
module raycaster (
    input  wire        clk,
    input  wire        rst,
    input  wire        start,          // one-clock pulse at frame start
    input  wire [11:0] heading,        // 4096 units per turn
    input  wire [14:0] pos_x,          // Q5.10 cells
    input  wire [14:0] pos_y,
    output reg         busy,
    output reg         we,             // col_buf write strobe
    output reg  [9:0]  waddr,
    output reg  [15:0] wdata,          // {typ[2:0], side, 3'b0, h[8:0]}
    output reg  [8:0]  center_h        // wall height under the crosshair (x = 400)
);
    localparam [3:0] S_IDLE = 4'd0, S_ANG = 4'd1, S_DD = 4'd2, S_INIT = 4'd3,
                     S_STEP = 4'd4, S_CHK = 4'd5, S_PERP = 4'd6, S_DIVW = 4'd7,
                     S_WR = 4'd8;
    localparam [19:0] NUM = 20'd581632;  // 568 px * 1024

    reg [3:0]  st;
    reg [9:0]  x;
    reg [11:0] hd;
    reg [14:0] px, py;
    reg [11:0] a;
    reg [12:0] cosv;
    reg        sxp, syp;               // step direction is +1
    reg [17:0] dX, dY;
    reg [21:0] sideX, sideY, dist;
    reg [4:0]  mx, my;
    reg        side;
    reg [2:0]  typ;
    reg [5:0]  steps;

    // ---- ROMs (combinational) ----
    wire [11:0] ofs;
    wire [12:0] cos_ofs;
    rom_atan_ofs u_atan (.addr(x), .data(ofs));
    rom_cos_ofs  u_cos  (.addr(x), .data(cos_ofs));

    wire [1:0]  q  = a[11:10];
    wire [10:0] m  = {1'b0, a[9:0]};
    wire [10:0] mi = 11'd1024 - m;
    wire [17:0] dd_x, dd_y;
    rom_ddist u_ddx (.addr(q[0] ? mi : m), .data(dd_x));
    rom_ddist u_ddy (.addr(q[0] ? m : mi), .data(dd_y));

    wire [2:0] map_cell;
    arena_map u_map (.mx(mx), .my(my), .map_cell(map_cell));

    // ---- products ----
    wire [9:0]  fx = px[9:0];
    wire [9:0]  fy = py[9:0];
    wire [10:0] gx = sxp ? (11'd1024 - {1'b0, fx}) : {1'b0, fx};
    wire [10:0] gy = syp ? (11'd1024 - {1'b0, fy}) : {1'b0, fy};
    wire [28:0] init_x = gx * dX;
    wire [28:0] init_y = gy * dY;
    wire [34:0] perp_p = dist * cosv;
    wire [19:0] perp_raw = perp_p[31:12];
    wire [19:0] perp = (perp_raw == 20'd0) ? 20'd1 : perp_raw;

    // ---- divider: h = 581632 / perp ----
    reg         div_start;
    wire [19:0] div_q;
    wire        div_done;
    wire        div_busy;
    udiv #(.W(20)) u_div (
        .clk(clk), .rst(rst), .start(div_start), .num(NUM), .den(perp),
        .quo(div_q), .done(div_done), .busy(div_busy)
    );
    wire [8:0] h = (div_q > 20'd480) ? 9'd480 : div_q[8:0];

    always @(posedge clk) begin
        we        <= 1'b0;
        div_start <= 1'b0;
        if (rst) begin
            st       <= S_IDLE;
            busy     <= 1'b0;
            x        <= 10'd0;
            center_h <= 9'd0;
        end else begin
            case (st)
            S_IDLE: if (start) begin
                hd   <= heading;
                px   <= pos_x;
                py   <= pos_y;
                x    <= 10'd0;
                busy <= 1'b1;
                st   <= S_ANG;
            end
            S_ANG: begin                       // ROMs addressed by x
                a    <= hd + ofs;
                cosv <= cos_ofs;
                st   <= S_DD;
            end
            S_DD: begin                        // ddist ROMs addressed by a
                sxp <= (q == 2'd0) || (q == 2'd3);
                syp <= (q == 2'd0) || (q == 2'd1);
                dX  <= dd_x;
                dY  <= dd_y;
                st  <= S_INIT;
            end
            S_INIT: begin
                sideX <= {3'b000, init_x[28:10]};
                sideY <= {3'b000, init_y[28:10]};
                mx    <= px[14:10];
                my    <= py[14:10];
                steps <= 6'd0;
                st    <= S_STEP;
            end
            S_STEP: begin
                if (sideX < sideY) begin
                    dist  <= sideX;
                    sideX <= sideX + {4'b0000, dX};
                    mx    <= sxp ? mx + 5'd1 : mx - 5'd1;
                    side  <= 1'b0;
                end else begin
                    dist  <= sideY;
                    sideY <= sideY + {4'b0000, dY};
                    my    <= syp ? my + 5'd1 : my - 5'd1;
                    side  <= 1'b1;
                end
                steps <= steps + 6'd1;
                st    <= S_CHK;
            end
            S_CHK: begin                       // arena_map addressed by mx,my
                if (map_cell != 3'd0 || steps >= 6'd63) begin
                    typ <= (map_cell != 3'd0) ? map_cell : 3'd1;
                    st  <= S_PERP;
                end else begin
                    st  <= S_STEP;
                end
            end
            S_PERP: begin
                div_start <= 1'b1;
                st        <= S_DIVW;
            end
            S_DIVW: if (div_done) st <= S_WR;
            S_WR: begin
                we    <= 1'b1;
                waddr <= x;
                wdata <= {typ, side, 3'b000, h};
                if (x == 10'd400) center_h <= h;
                if (x == 10'd799) begin
                    busy <= 1'b0;
                    st   <= S_IDLE;
                end else begin
                    x  <= x + 10'd1;
                    st <= S_ANG;
                end
            end
            default: st <= S_IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire
