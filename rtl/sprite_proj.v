// Projects up to 3 circular targets onto the screen once per frame.
// Target t is given in player-relative polar form: yaw phi, distance d (Q10
// cells), height z (Q10 cells, 512 = eye level).  Results stay valid until the
// next `start`.  Bit-exact twin: project_target() in tools/golden_model.py
`default_nettype none
module sprite_proj (
    input  wire               clk,
    input  wire               rst,
    input  wire               start,
    input  wire        [11:0] heading,
    input  wire signed [9:0]  hor,        // horizon shift in pixels (+ = down)
    input  wire        [10:0] rq,         // target radius, Q10 cells
    input  wire        [2:0]  act,
    input  wire        [35:0] phi_bus,    // 3 x 12
    input  wire        [38:0] d_bus,      // 3 x 13, Q10
    input  wire        [32:0] z_bus,      // 3 x 11, Q10
    output reg                busy,
    output reg         [2:0]  vis,
    output reg         [47:0] cx_bus,     // 3 x 16 signed
    output reg         [47:0] cy_bus,     // 3 x 16 signed
    output reg         [65:0] r2_bus,     // 3 x 22
    output reg         [32:0] ht_bus      // 3 x 11
);
    localparam [2:0] T_IDLE = 3'd0, T_TRIG = 3'd1, T_MUL = 3'd2, T_DIV = 3'd3,
                     T_DIVW = 3'd4, T_POS = 3'd5, T_SAVE = 3'd6;
    localparam [19:0] NUM = 20'd581632;

    reg [2:0]  st;
    reg [1:0]  t;
    reg [11:0] hd;
    reg signed [9:0] hv;
    reg [10:0] rr;

    // current target fields
    wire [11:0] phi = (t == 2'd0) ? phi_bus[11:0]  : (t == 2'd1) ? phi_bus[23:12] : phi_bus[35:24];
    wire [12:0] dd  = (t == 2'd0) ? d_bus[12:0]    : (t == 2'd1) ? d_bus[25:13]   : d_bus[38:26];
    wire [10:0] zz  = (t == 2'd0) ? z_bus[10:0]    : (t == 2'd1) ? z_bus[21:11]   : z_bus[32:22];
    wire        aa  = act[t];

    wire signed [15:0] s_al, c_al;
    trig12 u_trig (.a(phi - hd), .s(s_al), .c(c_al));

    reg signed [15:0] sv, cv;
    reg signed [19:0] depth, side;         // Q10 cells
    reg        [11:0] k;                   // px per cell, capped 2047
    reg signed [15:0] cx, cy;
    reg        [10:0] r;

    wire signed [29:0] p_depth = $signed({1'b0, dd}) * cv;
    wire signed [29:0] p_side  = $signed({1'b0, dd}) * sv;
    wire signed [31:0] p_offx  = side * $signed({1'b0, k});
    wire        [22:0] p_r     = rr * k;
    wire signed [12:0] zrel    = 13'sd512 - $signed({2'b00, zz});
    wire signed [25:0] p_offy  = zrel * $signed({1'b0, k});

    reg         div_start;
    wire [19:0] div_q;
    wire        div_done, div_busy;
    udiv #(.W(20)) u_div (
        .clk(clk), .rst(rst), .start(div_start), .num(NUM), .den(depth[19:0]),
        .quo(div_q), .done(div_done), .busy(div_busy)
    );

    wire signed [16:0] cx_m_r = cx - $signed({1'b0, r});
    wire signed [16:0] cx_p_r = cx + $signed({1'b0, r});
    wire               on_scr = (r != 11'd0) && (cx_p_r >= 0) && (cx_m_r < 17'sd800);

    always @(posedge clk) begin
        div_start <= 1'b0;
        if (rst) begin
            st   <= T_IDLE;
            busy <= 1'b0;
            vis  <= 3'b000;
        end else begin
            case (st)
            T_IDLE: if (start) begin
                hd   <= heading;
                hv   <= hor;
                rr   <= rq;
                t    <= 2'd0;
                busy <= 1'b1;
                st   <= T_TRIG;
            end
            T_TRIG: begin                       // trig of (phi - heading)
                sv <= s_al;
                cv <= c_al;
                st <= T_MUL;
            end
            T_MUL: begin
                depth <= p_depth >>> 14;
                side  <= p_side  >>> 14;
                st    <= T_DIV;
            end
            T_DIV: begin
                if (!aa || depth < 20'sd256) begin
                    vis[t] <= 1'b0;
                    st     <= T_SAVE;
                end else begin
                    div_start <= 1'b1;
                    st        <= T_DIVW;
                end
            end
            T_DIVW: if (div_done) begin
                k  <= (div_q > 20'd2047) ? 12'd2047 : div_q[11:0];
                st <= T_POS;
            end
            T_POS: begin
                cx <= 16'sd400 + (p_offx >>> 10);
                cy <= 16'sd240 + hv + (p_offy >>> 10);
                r  <= p_r[20:10];
                st <= T_SAVE;
            end
            T_SAVE: begin
                if (aa && depth >= 20'sd256) begin
                    vis[t] <= on_scr;
                    case (t)
                    2'd0: begin cx_bus[15:0]  <= cx; cy_bus[15:0]  <= cy; r2_bus[21:0]  <= r * r; ht_bus[10:0]  <= k[10:0]; end
                    2'd1: begin cx_bus[31:16] <= cx; cy_bus[31:16] <= cy; r2_bus[43:22] <= r * r; ht_bus[21:11] <= k[10:0]; end
                    default: begin cx_bus[47:32] <= cx; cy_bus[47:32] <= cy; r2_bus[65:44] <= r * r; ht_bus[32:22] <= k[10:0]; end
                    endcase
                end
                if (t == 2'd2) begin
                    busy <= 1'b0;
                    st   <= T_IDLE;
                end else begin
                    t  <= t + 2'd1;
                    st <= T_TRIG;
                end
            end
            default: st <= T_IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire
