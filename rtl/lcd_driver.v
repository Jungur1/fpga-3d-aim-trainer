// HD44780-compatible 16x2 Text LCD driver (8-bit bus, write only, RW = 0).
// Runs on a 10 kHz clock enable (100 us per phase) instead of the slow clock
// the week-11 lab module assumed, so it works inside the 33 MHz design.
//   power-up wait 50 ms -> 0x38, 0x38, 0x0C, 0x06, 0x01 -> refresh loop
//   refresh loop: 0x80, 16 chars of line 1, 0xC0, 16 chars of line 2 (~10 ms)
`default_nettype none
module lcd_driver (
    input  wire         clk,
    input  wire         rst,
    input  wire         tick,          // 10 kHz
    input  wire [255:0] text,
    output reg          lcd_e,
    output reg          lcd_rs,
    output wire         lcd_rw,
    output reg  [7:0]   lcd_d
);
    assign lcd_rw = 1'b0;

    localparam [1:0] P_POWER = 2'd0, P_INIT = 2'd1, P_LOOP = 2'd2;
    reg [1:0]  phase;
    reg [9:0]  wait_cnt;
    reg [2:0]  init_i;
    reg [5:0]  loop_i;                 // 0..33
    reg [1:0]  wr;                     // 0 setup, 1 E high, 2 E low, 3 done/wait

    // what to write next
    reg        n_rs;
    reg [7:0]  n_d;
    reg [9:0]  n_wait;                 // extra ticks after the write
    always @* begin
        n_rs = 1'b0; n_d = 8'h00; n_wait = 10'd1;
        if (phase == P_INIT) begin
            case (init_i)
                3'd0: begin n_d = 8'h38; n_wait = 10'd50; end   // 5 ms
                3'd1: begin n_d = 8'h38; n_wait = 10'd2;  end
                3'd2: begin n_d = 8'h0C; n_wait = 10'd2;  end
                3'd3: begin n_d = 8'h06; n_wait = 10'd2;  end
                default: begin n_d = 8'h01; n_wait = 10'd30; end // clear: 3 ms
            endcase
        end else begin
            if (loop_i == 6'd0)       begin n_d = 8'h80; end
            else if (loop_i == 6'd17) begin n_d = 8'hC0; end
            else if (loop_i < 6'd17)  begin n_rs = 1'b1; n_d = text[255 - 8*(loop_i - 6'd1) -: 8]; end
            else                      begin n_rs = 1'b1; n_d = text[127 - 8*(loop_i - 6'd18) -: 8]; end
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            phase    <= P_POWER;
            wait_cnt <= 10'd500;          // 50 ms
            init_i   <= 3'd0;
            loop_i   <= 6'd0;
            wr       <= 2'd0;
            lcd_e    <= 1'b0;
            lcd_rs   <= 1'b0;
            lcd_d    <= 8'h00;
        end else if (tick) begin
            if (phase == P_POWER) begin
                if (wait_cnt == 10'd0) phase <= P_INIT;
                else wait_cnt <= wait_cnt - 10'd1;
            end else begin
                case (wr)
                2'd0: begin lcd_rs <= n_rs; lcd_d <= n_d; lcd_e <= 1'b0; wr <= 2'd1; end
                2'd1: begin lcd_e <= 1'b1; wr <= 2'd2; end
                2'd2: begin lcd_e <= 1'b0; wait_cnt <= n_wait; wr <= 2'd3; end
                default: begin
                    if (wait_cnt > 10'd1) begin
                        wait_cnt <= wait_cnt - 10'd1;
                    end else begin
                        wr <= 2'd0;
                        if (phase == P_INIT) begin
                            if (init_i == 3'd4) phase <= P_LOOP;
                            else init_i <= init_i + 3'd1;
                        end else begin
                            loop_i <= (loop_i == 6'd33) ? 6'd0 : loop_i + 6'd1;
                        end
                    end
                end
                endcase
            end
        end
    end
endmodule
`default_nettype wire
