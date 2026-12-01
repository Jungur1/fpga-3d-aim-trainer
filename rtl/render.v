// Pixel pipeline: walls (from col_buf), up to 3 targets, crosshair, overlays.
// Latency: px0/py0 presented with the col_buf read address at clock E0,
//          RGB valid after E3  -> delay DE/HSYNC/VSYNC by 3 clocks.
// Bit-exact twin: pixel_colour() in tools/golden_model.py
`default_nettype none
module render (
    input  wire               clk,
    input  wire        [9:0]  px0,
    input  wire        [8:0]  py0,
    input  wire        [15:0] colq,      // col_buf read data (arrives at E1)
    input  wire signed [9:0]  hor,
    input  wire        [2:0]  vis,
    input  wire        [2:0]  show,      // game mask: alive & on display
    input  wire        [47:0] cx_bus,
    input  wire        [47:0] cy_bus,
    input  wire        [65:0] r2_bus,
    input  wire        [32:0] ht_bus,
    input  wire        [1:0]  overlay,   // 0 none, 1 red, 2 green
    output reg         [7:0]  r,
    output reg         [7:0]  g,
    output reg         [7:0]  b
);
    // ---------------- stage 1: coordinates aligned with colq ----------------
    reg [9:0] x1;
    reg [8:0] y1;
    always @(posedge clk) begin
        x1 <= px0;
        y1 <= py0;
    end

    wire [8:0] h1    = colq[8:0];
    wire       side1 = colq[12];
    wire [2:0] typ1  = colq[15:13];

    wire signed [11:0] hc   = 12'sd240 + hor;
    wire signed [11:0] top  = hc - $signed({3'b000, h1[8:1]});
    wire signed [11:0] bot  = hc + $signed({3'b000, h1[8:1]});
    wire signed [11:0] ys   = $signed({3'b000, y1});
    wire signed [11:0] dyf  = ys - hc;
    wire [7:0]  dyf_c = (dyf > 12'sd255) ? 8'd255 : (dyf < 12'sd0) ? 8'd0 : dyf[7:0];
    wire [8:0]  f_raw = (h1 > 9'd175) ? 9'd255 : (9'd80 + h1);
    wire [7:0]  f_wall = side1 ? (f_raw[7:0] - {2'b00, f_raw[7:2]}) : f_raw[7:0];

    // ---------------- stage 2 registers ----------------
    reg [9:0] x2;
    reg [8:0] y2;
    reg [8:0] h2;
    reg [2:0] typ2;
    reg [1:0] region2;                     // 0 ceiling, 1 wall, 2 floor
    reg [5:0] fs2;                         // floor shade
    reg [7:0] f2;                          // wall fog factor
    always @(posedge clk) begin
        x2      <= x1;
        y2      <= y1;
        h2      <= h1;
        typ2    <= typ1;
        region2 <= (ys < top) ? 2'd0 : (ys >= bot) ? 2'd2 : 2'd1;
        fs2     <= dyf_c[7:2];
        f2      <= f_wall;
    end

    // ---------------- per-target circle tests ----------------
    wire [2:0] in_t, inner_t, core_t;
    genvar t;
    generate
        for (t = 0; t < 3; t = t + 1) begin : g_spr
            wire signed [15:0] cx = cx_bus[16*t +: 16];
            wire signed [15:0] cy = cy_bus[16*t +: 16];
            wire        [21:0] r2 = r2_bus[22*t +: 22];
            wire        [10:0] ht = ht_bus[11*t +: 11];
            wire signed [16:0] dx = $signed({7'b0000000, x1}) - cx;
            wire signed [16:0] dy = $signed({8'b00000000, y1}) - cy;
            wire signed [16:0] ndx = -dx;
            wire signed [16:0] ndy = -dy;
            wire far = (dx > 17'sd1023) || (dx < -17'sd1023) ||
                       (dy > 17'sd1023) || (dy < -17'sd1023);
            wire [9:0]  adx = dx[16] ? ndx[9:0] : dx[9:0];
            wire [9:0]  ady = dy[16] ? ndy[9:0] : dy[9:0];
            wire [20:0] d2  = adx * adx + ady * ady;
            reg  [20:0] d2_r;
            reg         far_r;
            always @(posedge clk) begin
                d2_r  <= d2;
                far_r <= far;
            end
            assign in_t[t]    = vis[t] & show[t] & ~far_r &
                                ({1'b0, d2_r} <= r2) & (ht > {2'b00, h2});
            assign inner_t[t] = ({1'b0, d2_r} <= {2'b00, r2[21:2]});
            assign core_t[t]  = ({1'b0, d2_r} <= {4'b0000, r2[21:4]});
        end
    endgenerate

    wire [10:0] ht0 = ht_bus[10:0];
    wire [10:0] ht1 = ht_bus[21:11];
    wire [10:0] ht2 = ht_bus[32:22];

    // ---------------- stage 3: colour ----------------
    reg  [1:0]  best;
    reg         hit;
    reg  [10:0] bh;
    reg  [7:0]  br, bg, bb;
    reg  [15:0] mr, mg, mb;
    reg  [7:0]  nr, ng, nb;
    reg  [9:0]  ax;
    reg  [8:0]  ay;
    reg  [4:0]  gy;
    always @* begin
        // nearest visible target (largest ht, ties -> lower index)
        hit = 1'b0; best = 2'd0; bh = 11'd0;
        if (in_t[0]) begin hit = 1'b1; best = 2'd0; bh = ht0; end
        if (in_t[1] && (!hit || ht1 > bh)) begin hit = 1'b1; best = 2'd1; bh = ht1; end
        if (in_t[2] && (!hit || ht2 > bh)) begin hit = 1'b1; best = 2'd2; bh = ht2; end

        case (typ2)
            3'd1:    begin br = 8'd176; bg = 8'd176; bb = 8'd196; end
            3'd2:    begin br = 8'd140; bg = 8'd156; bb = 8'd196; end
            3'd3:    begin br = 8'd210; bg = 8'd150; bb = 8'd80;  end
            default: begin br = 8'd200; bg = 8'd200; bb = 8'd200; end
        endcase
        mr = br * f2;
        mg = bg * f2;
        mb = bb * f2;

        ax = (x2 >= 10'd400) ? (x2 - 10'd400) : (10'd400 - x2);
        ay = (y2 >= 9'd240)  ? (y2 - 9'd240)  : (9'd240 - y2);
        gy = y2[8:4];

        if ((ay <= 9'd1 && ax >= 10'd4 && ax <= 10'd12) ||
            (ax <= 10'd1 && ay >= 9'd4 && ay <= 9'd12)) begin
            nr = 8'd60;  ng = 8'd255; nb = 8'd60;                 // crosshair
        end else if (overlay == 2'd1) begin
            nr = 8'd150; ng = 8'd20;  nb = 8'd20;
        end else if (overlay == 2'd2) begin
            nr = 8'd20;  ng = 8'd160; nb = 8'd40;
        end else if (hit) begin
            if (core_t[best] || !inner_t[best]) begin
                nr = 8'd230; ng = 8'd40; nb = 8'd40;              // red ring / bullseye
            end else begin
                nr = 8'd255; ng = 8'd255; nb = 8'd255;            // white ring
            end
        end else if (region2 == 2'd0) begin
            nr = 8'd28 + {3'b000, gy};
            ng = 8'd32 + {3'b000, gy};
            nb = 8'd44 + {3'b000, gy};
        end else if (region2 == 2'd2) begin
            nr = 8'd50 + {2'b00, fs2};
            ng = 8'd42 + {2'b00, fs2};
            nb = 8'd34 + {3'b000, fs2[5:1]};
        end else begin
            nr = mr[15:8];
            ng = mg[15:8];
            nb = mb[15:8];
        end
    end

    always @(posedge clk) begin
        r <= nr;
        g <= ng;
        b <= nb;
    end
endmodule
`default_nettype wire
