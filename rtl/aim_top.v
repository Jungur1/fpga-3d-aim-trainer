// =============================================================================
// FPGA 3D Aim Trainer -- top level (Spartan-7 xc7s75fgga484-1 lab board)
//
// Controls
//   keypad 1-9 : aim (8 directions, accelerating), 5 = re-centre pitch
//   keypad *   : start / next          keypad # : stop session
//   SW_A       : reset                 SW_B     : FIRE
//   SW_H       : start (same as *)     SW_G     : stop (same as #)
//   DIP1-2     : mode 0 FLICK, 1 GRID, 2 TRACK, 3 REACT
//   DIP3-4     : target size  (0 large, 1 medium, 2/3 small)
//   DIP5-6     : aim speed    (0 slow, 1 normal, 2/3 fast)
//   DIP7       : mute piezo   DIP8 : UART shot log on
// =============================================================================
`default_nettype none
module aim_top #(
    parameter USE_MMCM      = 1,             // 1: 50 MHz in -> 33.33 MHz
    parameter CLK_HZ        = 33_333_333,    // system clock after clk_gen
    parameter STEPS_PER_REV = 400
) (
    input  wire        clk_in,               // B6, clock switch = F (50 MHz)
    input  wire [7:0]  btn,                  // SW_A..SW_H, active high
    input  wire [7:0]  dip,                  // DIPSW1..8, up = 1
    output wire [7:0]  led,
    // keypad
    output wire [3:0]  key_row,
    input  wire [2:0]  key_col,
    // 7-segment
    output wire [7:0]  seg_data,
    output wire [7:0]  seg_com,
    // Text LCD
    output wire        lcd_e,
    output wire        lcd_rs,
    output wire        lcd_rw,
    output wire [7:0]  lcd_d,
    // TFT LCD
    output wire [7:0]  tft_r,
    output wire [7:0]  tft_g,
    output wire [7:0]  tft_b,
    output wire        tft_dclk,
    output wire        tft_den,
    output wire        tft_hsync,
    output wire        tft_vsync,
    output wire        tft_disp,
    // misc
    output wire        piezo,
    output wire [3:0]  rgb_r,
    output wire [3:0]  rgb_g,
    output wire [3:0]  rgb_b,
    output wire [3:0]  step_coil,            // {A, B, /A, /B}
    input  wire        step_sensor,
    output wire        uart_tx
);
    // ------------------------------------------------------------ clock/reset
    wire clk, locked;
    clk_gen #(.USE_MMCM(USE_MMCM)) u_clk (.clk_in(clk_in), .clk(clk), .locked(locked));

    wire [7:0] btn_l, btn_r;
    sync_edge #(.W(8)) u_btn (.clk(clk), .din(btn), .level(btn_l), .rise(btn_r));
    wire [7:0] dip_l, dip_r_unused;
    sync_edge #(.W(8)) u_dip (.clk(clk), .din(dip), .level(dip_l), .rise(dip_r_unused));

    reg [3:0] rst_sr = 4'hF;
    always @(posedge clk) rst_sr <= {rst_sr[2:0], (~locked) | btn_l[0]};
    wire rst = rst_sr[3];

    wire tick_ms, tick_lcd;
    ticks #(.CLK_HZ(CLK_HZ)) u_ticks (.clk(clk), .rst(rst), .tick_ms(tick_ms), .tick_lcd(tick_lcd));

    wire [15:0] rnd;
    lfsr16 u_lfsr (.clk(clk), .rst(rst), .q(rnd));

    // ------------------------------------------------------------ TFT timing
    wire [10:0] h;
    wire [9:0]  v;
    wire        active, hs_n, vs_n, frame_start;
    wire [9:0]  px;
    wire [8:0]  py;
    tft_timing u_tim (.clk(clk), .rst(rst), .h(h), .v(v), .active(active), .px(px), .py(py),
                      .hsync_n(hs_n), .vsync_n(vs_n), .frame_start(frame_start));

    // ------------------------------------------------------------ input
    wire [11:0] pressed;
    wire [3:0]  key_code;
    keypad_scan u_key (.clk(clk), .rst(rst), .tick(tick_ms), .col(key_col),
                       .row(key_row), .pressed(pressed), .code(key_code));
    reg  [3:0] key_code_d;
    always @(posedge clk) key_code_d <= key_code;
    wire key_new   = (key_code != key_code_d);
    wire key_start = key_new && (key_code == 4'd10);      // '*'
    wire key_stop  = key_new && (key_code == 4'd11);      // '#'

    wire start_rise = key_start | btn_r[7];
    wire stop_rise  = key_stop  | btn_r[6];
    wire fire_level = btn_l[1];
    wire fire_rise  = btn_r[1];

    wire [11:0]       heading;
    wire signed [9:0] hor;
    wire [1:0]        state;
    aim_ctrl u_aim (.clk(clk), .rst(rst), .frame_tick(frame_start), .enable(1'b1),
                    .pressed(pressed), .sens(dip_l[5:4]), .heading(heading), .hor(hor));

    // ------------------------------------------------------------ raycaster + col_buf
    reg         bank;                        // bank shown on screen
    wire        rc_busy, rc_we;
    wire [9:0]  rc_waddr;
    wire [15:0] rc_wdata;
    wire [8:0]  rc_center;
    raycaster u_rc (.clk(clk), .rst(rst), .start(frame_start), .heading(heading),
                    .pos_x(15'd8192), .pos_y(15'd8192), .busy(rc_busy),
                    .we(rc_we), .waddr(rc_waddr), .wdata(rc_wdata), .center_h(rc_center));

    wire [15:0] colq;
    col_buf u_cb (.clk(clk), .we(rc_we), .waddr({~bank, rc_waddr}), .wdata(rc_wdata),
                  .raddr({bank, px}), .rdata(colq));

    // ------------------------------------------------------------ targets
    wire [2:0]  alive, show;
    wire [35:0] phi_bus;
    wire [38:0] d_bus;
    wire [32:0] z_bus;
    wire [10:0] rq;
    wire        sp_busy;
    wire [2:0]  sp_vis;
    wire [47:0] sp_cx, sp_cy;
    wire [65:0] sp_r2;
    wire [32:0] sp_ht;
    sprite_proj u_sp (.clk(clk), .rst(rst), .start(frame_start), .heading(heading), .hor(hor),
                      .rq(rq), .act(alive), .phi_bus(phi_bus), .d_bus(d_bus), .z_bus(z_bus),
                      .busy(sp_busy), .vis(sp_vis), .cx_bus(sp_cx), .cy_bus(sp_cy),
                      .r2_bus(sp_r2), .ht_bus(sp_ht));

    // horizon used by the frame being computed now (latched with the projector)
    reg signed [9:0] hor_used;
    always @(posedge clk) if (frame_start) hor_used <= hor;

    // front copies (what is on screen this frame)
    reg  [2:0]  f_vis;
    reg  [47:0] f_cx, f_cy;
    reg  [65:0] f_r2;
    reg  [32:0] f_ht;
    reg  [8:0]  f_center;
    reg  signed [9:0] f_hor;
    always @(posedge clk) begin
        if (rst) begin
            bank  <= 1'b0;
            f_vis <= 3'b000;
            f_hor <= 10'sd0;
        end else if (frame_start) begin
            // previous frame's work is finished long before (< 70k of 554k clocks)
            bank     <= ~bank;
            f_vis    <= sp_vis;
            f_cx     <= sp_cx;
            f_cy     <= sp_cy;
            f_r2     <= sp_r2;
            f_ht     <= sp_ht;
            f_center <= rc_center;
            f_hor    <= hor_used;
        end
    end
    // ------------------------------------------------------------ game
    wire [1:0]  mode, overlay;
    wire        react_go, session_on, track_on;
    wire [9:0]  shots, hits;
    wire [13:0] last_ms, best_ms;
    wire [23:0] sum_ms;
    wire [7:0]  combo;
    wire [11:0] on_frames, tot_frames;
    wire [6:0]  remain;
    wire [16:0] elapsed_ms, total_ms;
    wire        ev_hit, ev_miss, ev_spawn, ev_go, ev_end, log_send;
    wire [7:0]  log_kind;
    aim_game u_game (
        .clk(clk), .rst(rst), .frame_tick(frame_start), .tick_ms(tick_ms), .rnd(rnd),
        .heading(heading), .fire_level(fire_level), .fire_rise(fire_rise),
        .start_rise(start_rise), .stop_rise(stop_rise),
        .mode_sel(dip_l[1:0]), .diff(dip_l[3:2]),
        .vis(f_vis), .cx_bus(f_cx), .cy_bus(f_cy), .r2_bus(f_r2), .ht_bus(f_ht), .center_h(f_center),
        .alive(alive), .show(show), .phi_bus(phi_bus), .d_bus(d_bus), .z_bus(z_bus), .rq(rq),
        .state(state), .mode(mode), .overlay(overlay), .react_go(react_go),
        .shots(shots), .hits(hits), .last_ms(last_ms), .best_ms(best_ms), .sum_ms(sum_ms),
        .combo(combo), .on_frames(on_frames), .tot_frames(tot_frames), .remain(remain),
        .elapsed_ms(elapsed_ms), .total_ms(total_ms), .session_on(session_on),
        .ev_hit(ev_hit), .ev_miss(ev_miss), .ev_spawn(ev_spawn), .ev_go(ev_go), .ev_end(ev_end),
        .log_send(log_send), .log_kind(log_kind), .track_on(track_on));

    // ------------------------------------------------------------ pixels
    wire [7:0] pr, pg, pb;
    render u_rend (.clk(clk), .px0(px), .py0(py), .colq(colq), .hor(f_hor),
                   .vis(f_vis), .show(show), .cx_bus(f_cx), .cy_bus(f_cy), .r2_bus(f_r2),
                   .ht_bus(f_ht), .overlay(overlay), .r(pr), .g(pg), .b(pb));

    // control signals delayed by the 3-clock render latency
    reg [2:0] act_d, hs_d, vs_d;
    always @(posedge clk) begin
        act_d <= {act_d[1:0], active};
        hs_d  <= {hs_d[1:0],  hs_n};
        vs_d  <= {vs_d[1:0],  vs_n};
    end
    assign tft_r     = act_d[2] ? pr : 8'd0;
    assign tft_g     = act_d[2] ? pg : 8'd0;
    assign tft_b     = act_d[2] ? pb : 8'd0;
    assign tft_den   = act_d[2];
    assign tft_hsync = hs_d[2];
    assign tft_vsync = vs_d[2];
    assign tft_disp  = 1'b1;
    clk_fwd u_fwd (.clk(clk), .pin(tft_dclk));

    // ------------------------------------------------------------ text / 7-seg
    wire [13:0] avg_ms;
    wire [6:0]  acc_pct, trk_pct;
    stats_calc u_stats (.clk(clk), .rst(rst), .tick_ms(tick_ms), .sum_ms(sum_ms), .hits(hits),
                        .shots(shots), .on_frames(on_frames), .tot_frames(tot_frames),
                        .avg_ms(avg_ms), .acc_pct(acc_pct), .trk_pct(trk_pct));

    wire [255:0] text;
    wire [39:0]  digits;
    display_fmt u_fmt (.state(state), .mode(mode), .mode_sel(dip_l[1:0]), .react_go(react_go),
                       .shots(shots), .hits(hits), .last_ms(last_ms), .best_ms(best_ms),
                       .avg_ms(avg_ms), .acc_pct(acc_pct), .trk_pct(trk_pct), .remain(remain),
                       .text(text), .digits(digits));
    seg7_driver u_seg (.clk(clk), .rst(rst), .tick(tick_ms), .digits(digits),
                       .seg_data(seg_data), .seg_com(seg_com));
    lcd_driver u_lcd (.clk(clk), .rst(rst), .tick(tick_lcd), .text(text),
                      .lcd_e(lcd_e), .lcd_rs(lcd_rs), .lcd_rw(lcd_rw), .lcd_d(lcd_d));

    // ------------------------------------------------------------ feedback
    sound #(.CLK_HZ(CLK_HZ)) u_snd (.clk(clk), .rst(rst), .tick_ms(tick_ms), .mute(dip_l[6]),
                .ev_hit(ev_hit), .ev_miss(ev_miss), .ev_spawn(ev_spawn), .ev_go(ev_go),
                .ev_end(ev_end), .piezo(piezo));

    // RGB LEDs: green flash on hit, red on miss, reaction red/green, idle blue
    reg [7:0] fl_hit, fl_miss;
    always @(posedge clk) begin
        if (rst) begin
            fl_hit  <= 8'd0;
            fl_miss <= 8'd0;
        end else begin
            if (ev_hit)               fl_hit  <= 8'd150;
            else if (tick_ms && fl_hit != 8'd0)  fl_hit  <= fl_hit - 8'd1;
            if (ev_miss)              fl_miss <= 8'd150;
            else if (tick_ms && fl_miss != 8'd0) fl_miss <= fl_miss - 8'd1;
        end
    end
    wire c_red   = (fl_miss != 8'd0) || (overlay == 2'd1);
    wire c_green = (fl_hit  != 8'd0) || (overlay == 2'd2) || track_on;
    wire c_blue  = (state != 2'd1) && !c_red && !c_green;
    assign rgb_r = {4{c_red}};
    assign rgb_g = {4{c_green}};
    assign rgb_b = {4{c_blue}};

    // LEDs: combo bar while playing, selected mode on the title screen
    genvar li;
    generate
        for (li = 0; li < 8; li = li + 1) begin : g_led
            assign led[li] = (state == 2'd0) ? ((li < 4) && (dip_l[1:0] == li))
                                             : (combo > li);
        end
    endgenerate

    stepper #(.STEPS_PER_REV(STEPS_PER_REV)) u_step (
        .clk(clk), .rst(rst), .tick_ms(tick_ms), .run(session_on), .total_ms(total_ms),
        .sensor(step_sensor), .coil(step_coil));

    wire [13:0] log_ms = (log_kind == 8'd0) ? 14'd0 : last_ms;
    uart_log #(.CLK_HZ(CLK_HZ)) u_uart (.clk(clk), .rst(rst), .send(log_send & dip_l[7]),
                .kind(log_kind), .mode(mode), .ms(log_ms), .combo(combo), .hits(hits),
                .tx(uart_tx));
endmodule
`default_nettype wire
