// Step motor as a session timer dial (1-2 phase / half-step drive).
//   * idle: return to home (magnetic sensor), then de-energise the coils
//   * session: one full revolution over total_ms (Bresenham, no divider)
// STEPS_PER_REV is not documented for the lab board: measure it and set it.
`default_nettype none
module stepper #(
    parameter integer STEPS_PER_REV     = 400,  // half-steps per revolution
    parameter integer STEP_MS           = 3,    // min ms between steps
    parameter         SENSOR_ACTIVE_LOW = 1,
    parameter         DIR_INVERT        = 0
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        tick_ms,
    input  wire        run,            // session active
    input  wire [16:0] total_ms,       // 0 = do not move
    input  wire        sensor,
    output reg  [3:0]  coil            // {A, B, /A, /B}
);
    reg [2:0]  phase;
    reg        homed;
    reg [15:0] home_cnt;
    reg [17:0] acc;
    reg [7:0]  pend;
    reg [3:0]  gap;
    reg [7:0]  idle_ms;
    reg        run_d;
    reg [1:0]  s_sync;

    always @(posedge clk) s_sync <= {s_sync[0], sensor};
    wire at_home = SENSOR_ACTIVE_LOW ? ~s_sync[1] : s_sync[1];

    function [3:0] pattern;              // {A, B, /A, /B}
        input [2:0] p;
        begin
            case (p)
                3'd0: pattern = 4'b1000;  3'd1: pattern = 4'b1100;
                3'd2: pattern = 4'b0100;  3'd3: pattern = 4'b0110;
                3'd4: pattern = 4'b0010;  3'd5: pattern = 4'b0011;
                3'd6: pattern = 4'b0001;  default: pattern = 4'b1001;
            endcase
        end
    endfunction

    wire want_home = !run && !homed;
    wire do_step   = tick_ms && (gap == 4'd0) && (want_home || (run && pend != 8'd0));

    always @(posedge clk) begin
        if (rst) begin
            phase    <= 3'd0;
            homed    <= 1'b0;
            home_cnt <= 16'd0;
            acc      <= 18'd0;
            pend     <= 8'd0;
            gap      <= 4'd0;
            idle_ms  <= 8'd0;
            run_d    <= 1'b0;
            coil     <= 4'b0000;
        end else begin
            run_d <= run;
            if (run && !run_d) begin            // session start
                acc   <= 18'd0;
                pend  <= 8'd0;
                homed <= 1'b0;                  // go home again afterwards
            end
            if (tick_ms) begin
                if (gap != 4'd0) gap <= gap - 4'd1;
                // timer dial: STEPS_PER_REV steps spread over total_ms
                if (run && total_ms != 17'd0) begin
                    if (acc + STEPS_PER_REV >= total_ms) begin
                        acc <= acc + STEPS_PER_REV - total_ms;
                        if (pend != 8'hFF) pend <= pend + 8'd1;
                    end else begin
                        acc <= acc + STEPS_PER_REV;
                    end
                end
                if (do_step) begin
                    phase   <= DIR_INVERT ? phase - 3'd1 : phase + 3'd1;
                    gap     <= STEP_MS - 1;
                    idle_ms <= 8'd0;
                    if (run) pend <= pend - 8'd1 + ((acc + STEPS_PER_REV >= total_ms) ? 8'd1 : 8'd0);
                    if (want_home) begin
                        if (at_home && home_cnt > 16'd8) begin
                            homed    <= 1'b1;
                            home_cnt <= 16'd0;
                        end else if (home_cnt > (STEPS_PER_REV + STEPS_PER_REV / 4)) begin
                            homed    <= 1'b1;           // sensor not found: give up
                            home_cnt <= 16'd0;
                        end else begin
                            home_cnt <= home_cnt + 16'd1;
                        end
                    end
                end else if (idle_ms != 8'd255) begin
                    idle_ms <= idle_ms + 8'd1;
                end
            end
            // energise only while moving (coils off after 200 ms idle)
            coil <= (idle_ms < 8'd200) ? pattern(phase) : 4'b0000;
        end
    end
endmodule
`default_nettype wire
