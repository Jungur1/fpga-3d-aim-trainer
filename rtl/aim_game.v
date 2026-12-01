// Game logic: modes, target spawning/movement, hit test, statistics.
//   mode 0 FLICK : 1 target at a time, 30 targets (60 s limit)
//   mode 1 GRID  : 3 targets at once, 60 s
//   mode 2 TRACK : 1 moving target (Lissajous), hold FIRE on it, 30 s
//   mode 3 REACT : screen turns red -> green after 1..4 s, press FIRE, 5 trials
// Targets are spawned only on frame ticks; a new target becomes hittable (and
// its timer starts) on the next frame tick, when it is actually on screen.
`default_nettype none
module aim_game (
    input  wire               clk,
    input  wire               rst,
    input  wire               frame_tick,
    input  wire               tick_ms,
    input  wire        [15:0] rnd,
    input  wire        [11:0] heading,
    input  wire               fire_level,
    input  wire               fire_rise,
    input  wire               start_rise,
    input  wire               stop_rise,
    input  wire        [1:0]  mode_sel,
    input  wire        [1:0]  diff,
    // targets as currently displayed (front buffer) for the hit test
    input  wire        [2:0]  vis,
    input  wire        [47:0] cx_bus,
    input  wire        [47:0] cy_bus,
    input  wire        [65:0] r2_bus,
    input  wire        [32:0] ht_bus,
    input  wire        [8:0]  center_h,
    // target parameters for the projector
    output reg         [2:0]  alive,
    output wire        [2:0]  show,
    output wire        [35:0] phi_bus,
    output wire        [38:0] d_bus,
    output wire        [32:0] z_bus,
    output wire        [10:0] rq,
    // state
    output reg         [1:0]  state,        // 0 title, 1 play, 2 result
    output reg         [1:0]  mode,
    output reg         [1:0]  overlay,
    output reg                react_go,
    // statistics
    output reg         [9:0]  shots,
    output reg         [9:0]  hits,
    output reg         [13:0] last_ms,
    output reg         [13:0] best_ms,
    output reg         [23:0] sum_ms,
    output reg         [7:0]  combo,
    output reg         [11:0] on_frames,
    output reg         [11:0] tot_frames,
    output reg         [6:0]  remain,       // targets (flick) or seconds left
    output reg         [16:0] elapsed_ms,
    output reg         [16:0] total_ms,
    output wire               session_on,
    // events (one-clock pulses)
    output reg                ev_hit,
    output reg                ev_miss,
    output reg                ev_spawn,
    output reg                ev_go,
    output reg                ev_end,
    output reg                log_send,
    output reg         [7:0]  log_kind,     // 0 miss, 1 hit, 2 reaction, 3 end
    output reg                track_on      // tracking: fire held and on target
);
    localparam [1:0] ST_TITLE = 2'd0, ST_PLAY = 2'd1, ST_RESULT = 2'd2;
    localparam [1:0] M_FLICK = 2'd0, M_GRID = 2'd1, M_TRACK = 2'd2, M_REACT = 2'd3;

    assign session_on = (state == ST_PLAY);
    assign rq = (diff == 2'd0) ? 11'd410 : (diff == 2'd1) ? 11'd256 : 11'd154;

    // ---------------- target storage ----------------
    reg [11:0] phi [0:2];
    reg [12:0] dd  [0:2];
    reg [10:0] zz  [0:2];
    reg [2:0]  hold;                    // spawned, not on screen yet
    reg [2:0]  pend;                    // waiting to be spawned
    reg [16:0] t_spawn [0:2];
    assign phi_bus = {phi[2], phi[1], phi[0]};
    assign d_bus   = {dd[2],  dd[1],  dd[0]};
    assign z_bus   = {zz[2],  zz[1],  zz[0]};
    assign show    = alive & ~hold;

    // ---------------- random spawn values ----------------
    wire [9:0]  r10  = rnd[9:0];
    wire [9:0]  r10m = (r10 >= 10'd683) ? (r10 - 10'd683) : r10;          // 0..682
    wire [11:0] yaw_ofs = {2'b00, r10m} - 12'd341;                         // -341..341
    wire [11:0] r12  = {rnd[15:10], rnd[5:0]};
    wire [12:0] dist_new = 13'd3072 + ((r12 >= 12'd3072) ? {1'b0, r12 - 12'd3072} : {1'b0, r12});
    wire [8:0]  r9   = {rnd[3:0], rnd[15:11]};
    wire [10:0] z_new = 11'd307 + ((r9 >= 9'd410) ? {2'b00, r9 - 9'd410} : {2'b00, r9});
    wire [11:0] r12b = rnd[11:0];
    wire [12:0] react_delay = 13'd1000 + ((r12b >= 12'd3000) ? {1'b0, r12b - 12'd3000} : {1'b0, r12b});

    // lowest pending slot
    wire [1:0] ps = pend[0] ? 2'd0 : pend[1] ? 2'd1 : 2'd2;

    // ---------------- tracking motion ----------------
    reg  [11:0] ph1, ph2, base_phi;
    wire signed [15:0] s1, c1u, s2, c2u;
    trig12 u_t1 (.a(ph1), .s(s1), .c(c1u));
    trig12 u_t2 (.a(ph2), .s(s2), .c(c2u));
    wire signed [24:0] m1 = s1 * 9'sd200;           // +-200 units yaw (+-17.6 deg)
    wire signed [24:0] m2 = s2 * 9'sd180;           // +-180/1024 cells height
    wire [11:0] trk_phi = base_phi + {m1[24], m1[24:14]};   // sign-extended offset
    wire signed [10:0] trk_dz = m2[24:14];
    wire [10:0] trk_z = 11'd512 + trk_dz;

    // ---------------- hit test against the displayed targets ----------------
    wire [2:0] ok;
    genvar t;
    generate
        for (t = 0; t < 3; t = t + 1) begin : g_hit
            wire signed [15:0] cx = cx_bus[16*t +: 16];
            wire signed [15:0] cy = cy_bus[16*t +: 16];
            wire signed [16:0] dx = 17'sd400 - cx;
            wire signed [16:0] dy = 17'sd240 - cy;
            wire signed [16:0] ndx = -dx;
            wire signed [16:0] ndy = -dy;
            wire far = (dx > 17'sd1023) || (dx < -17'sd1023) ||
                       (dy > 17'sd1023) || (dy < -17'sd1023);
            wire [9:0]  adx = dx[16] ? ndx[9:0] : dx[9:0];
            wire [9:0]  ady = dy[16] ? ndy[9:0] : dy[9:0];
            wire [20:0] d2  = adx * adx + ady * ady;
            assign ok[t] = vis[t] & alive[t] & ~hold[t] & ~far &
                           ({1'b0, d2} <= r2_bus[22*t +: 22]) &
                           (ht_bus[11*t +: 11] > {2'b00, center_h});
        end
    endgenerate

    wire [10:0] ht0 = ht_bus[10:0];
    wire [10:0] ht1 = ht_bus[21:11];
    wire [10:0] ht2 = ht_bus[32:22];
    reg         hit_any;
    reg  [1:0]  hit_idx;
    reg  [10:0] hbest;
    always @* begin
        hit_any = 1'b0; hit_idx = 2'd0; hbest = 11'd0;
        if (ok[0]) begin hit_any = 1'b1; hit_idx = 2'd0; hbest = ht0; end
        if (ok[1] && (!hit_any || ht1 > hbest)) begin hit_any = 1'b1; hit_idx = 2'd1; hbest = ht1; end
        if (ok[2] && (!hit_any || ht2 > hbest)) begin hit_any = 1'b1; hit_idx = 2'd2; hbest = ht2; end
    end

    // ---------------- timers ----------------
    reg [9:0]  ms_sub;                 // ms within the current second
    reg [12:0] rwait;                  // reaction: ms until GO
    reg [13:0] rcount;                 // reaction: ms since GO
    wire [16:0] kill_ms_w = elapsed_ms - t_spawn[hit_idx];
    wire [13:0] kill_ms = (kill_ms_w > 17'd9999) ? 14'd9999 : kill_ms_w[13:0];

    integer i;
    always @(posedge clk) begin
        ev_hit   <= 1'b0;
        ev_miss  <= 1'b0;
        ev_spawn <= 1'b0;
        ev_go    <= 1'b0;
        ev_end   <= 1'b0;
        log_send <= 1'b0;
        if (rst) begin
            state      <= ST_TITLE;
            mode       <= 2'd0;
            alive      <= 3'b000;
            hold       <= 3'b000;
            pend       <= 3'b000;
            overlay    <= 2'd0;
            react_go   <= 1'b0;
            shots      <= 10'd0;
            hits       <= 10'd0;
            last_ms    <= 14'd0;
            best_ms    <= 14'd9999;
            sum_ms     <= 24'd0;
            combo      <= 8'd0;
            on_frames  <= 12'd0;
            tot_frames <= 12'd0;
            remain     <= 7'd0;
            elapsed_ms <= 17'd0;
            total_ms   <= 17'd0;
            track_on   <= 1'b0;
            ms_sub     <= 10'd0;
            rwait      <= 13'd1000;
            rcount     <= 14'd0;
            log_kind   <= 8'd0;
            ph1 <= 12'd0; ph2 <= 12'd0; base_phi <= 12'd0;
            for (i = 0; i < 3; i = i + 1) begin
                phi[i] <= 12'd0; dd[i] <= 13'd4096; zz[i] <= 11'd512; t_spawn[i] <= 17'd0;
            end
        end else begin
            case (state)
            // ------------------------------------------------ TITLE
            ST_TITLE: begin
                overlay <= 2'd0;
                alive   <= 3'b000;
                if (start_rise) begin
                    state      <= ST_PLAY;
                    mode       <= mode_sel;
                    shots      <= 10'd0;
                    hits       <= 10'd0;
                    last_ms    <= 14'd0;
                    best_ms    <= 14'd9999;
                    sum_ms     <= 24'd0;
                    combo      <= 8'd0;
                    on_frames  <= 12'd0;
                    tot_frames <= 12'd0;
                    elapsed_ms <= 17'd0;
                    ms_sub     <= 10'd0;
                    hold       <= 3'b000;
                    react_go   <= 1'b0;
                    case (mode_sel)
                    M_FLICK: begin total_ms <= 17'd60000; remain <= 7'd30; pend <= 3'b001; end
                    M_GRID:  begin total_ms <= 17'd60000; remain <= 7'd60; pend <= 3'b111; end
                    M_TRACK: begin total_ms <= 17'd30000; remain <= 7'd30; pend <= 3'b000;
                                   base_phi <= heading; ph1 <= 12'd0; ph2 <= 12'd0;
                                   alive <= 3'b001; hold <= 3'b001;
                                   dd[0] <= 13'd4608; zz[0] <= 11'd512; phi[0] <= heading; end
                    default: begin total_ms <= 17'd0; remain <= 7'd0; pend <= 3'b000;
                                   rwait <= react_delay; overlay <= 2'd1; end
                    endcase
                end
            end
            // ------------------------------------------------ PLAY
            ST_PLAY: begin
                // ---- time ----
                if (tick_ms) begin
                    elapsed_ms <= elapsed_ms + 17'd1;
                    if (ms_sub == 10'd999) begin
                        ms_sub <= 10'd0;
                        if ((mode == M_GRID || mode == M_TRACK) && remain != 7'd0)
                            remain <= remain - 7'd1;
                    end else begin
                        ms_sub <= ms_sub + 10'd1;
                    end
                    if (mode == M_REACT) begin
                        if (!react_go) begin
                            if (rwait <= 13'd1) begin
                                react_go <= 1'b1;
                                overlay  <= 2'd2;
                                rcount   <= 14'd0;
                                ev_go    <= 1'b1;
                            end else begin
                                rwait <= rwait - 13'd1;
                            end
                        end else if (rcount != 14'd9999) begin
                            rcount <= rcount + 14'd1;
                        end
                    end
                end

                // ---- frame tick: show new targets, spawn, move ----
                if (frame_tick) begin
                    for (i = 0; i < 3; i = i + 1)
                        if (hold[i]) t_spawn[i] <= elapsed_ms;
                    hold <= 3'b000;
                    if (pend != 3'b000 && mode != M_TRACK && mode != M_REACT) begin
                        phi[ps]   <= heading + yaw_ofs;
                        dd[ps]    <= dist_new;
                        zz[ps]    <= z_new;
                        alive[ps] <= 1'b1;
                        hold[ps]  <= 1'b1;
                        pend[ps]  <= 1'b0;
                        ev_spawn  <= 1'b1;
                    end
                    if (mode == M_TRACK) begin
                        ph1    <= ph1 + 12'd27;           // ~0.40 Hz at 60 fps
                        ph2    <= ph2 + 12'd19;           // ~0.28 Hz
                        phi[0] <= trk_phi;
                        zz[0]  <= trk_z;
                        track_on <= fire_level & hit_any;
                        if (fire_level) begin
                            if (tot_frames != 12'hFFF) tot_frames <= tot_frames + 12'd1;
                            if (hit_any && on_frames != 12'hFFF) on_frames <= on_frames + 12'd1;
                        end
                    end
                end

                // ---- fire ----
                if (fire_rise) begin
                    if (mode == M_FLICK || mode == M_GRID) begin
                        if (shots != 10'd999) shots <= shots + 10'd1;
                        if (hit_any) begin
                            if (hits != 10'd999) hits <= hits + 10'd1;
                            last_ms  <= kill_ms;
                            sum_ms   <= sum_ms + {10'd0, kill_ms};
                            if (kill_ms < best_ms) best_ms <= kill_ms;
                            if (combo != 8'd255) combo <= combo + 8'd1;
                            alive[hit_idx] <= 1'b0;
                            ev_hit   <= 1'b1;
                            log_send <= 1'b1;
                            log_kind <= 8'd1;
                            if (mode == M_GRID) begin
                                pend[hit_idx] <= 1'b1;
                            end else if (remain > 7'd1) begin
                                remain        <= remain - 7'd1;
                                pend[hit_idx] <= 1'b1;
                            end else begin
                                remain   <= 7'd0;
                                state    <= ST_RESULT;
                                ev_end   <= 1'b1;
                            end
                        end else begin
                            combo    <= 8'd0;
                            ev_miss  <= 1'b1;
                            log_send <= 1'b1;
                            log_kind <= 8'd0;
                        end
                    end else if (mode == M_REACT) begin
                        if (!react_go) begin              // too early: restart wait
                            ev_miss <= 1'b1;
                            rwait   <= react_delay;
                        end else begin
                            last_ms  <= rcount;
                            sum_ms   <= sum_ms + {10'd0, rcount};
                            if (rcount < best_ms) best_ms <= rcount;
                            hits     <= hits + 10'd1;
                            ev_hit   <= 1'b1;
                            log_send <= 1'b1;
                            log_kind <= 8'd2;
                            react_go <= 1'b0;
                            if (hits == 10'd4) begin
                                state   <= ST_RESULT;
                                ev_end  <= 1'b1;
                                overlay <= 2'd0;
                            end else begin
                                overlay <= 2'd1;
                                rwait   <= react_delay;
                            end
                        end
                    end
                end

                // ---- end conditions ----
                if (stop_rise || (total_ms != 17'd0 && elapsed_ms >= total_ms)) begin
                    state   <= ST_RESULT;
                    ev_end  <= 1'b1;
                    overlay <= 2'd0;
                end
            end
            // ------------------------------------------------ RESULT
            default: begin
                alive    <= 3'b000;
                pend     <= 3'b000;
                overlay  <= 2'd0;
                track_on <= 1'b0;
                if (start_rise) state <= ST_TITLE;
            end
            endcase
        end
    end
endmodule
`default_nettype wire
