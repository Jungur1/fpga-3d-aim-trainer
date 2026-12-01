// Piezo (passive buzzer) effects: square wave of a given pitch for a duration.
//   hit 1568 Hz 60 ms | miss 196 Hz 120 ms | spawn 2093 Hz 15 ms
//   go 1047 Hz 150 ms | end 523 Hz 400 ms
`default_nettype none
module sound #(
    parameter CLK_HZ = 33_333_333
) (
    input  wire clk,
    input  wire rst,
    input  wire tick_ms,
    input  wire mute,
    input  wire ev_hit,
    input  wire ev_miss,
    input  wire ev_spawn,
    input  wire ev_go,
    input  wire ev_end,
    output reg  piezo
);
    localparam integer H_HIT   = CLK_HZ / (2 * 1568);
    localparam integer H_MISS  = CLK_HZ / (2 * 196);
    localparam integer H_SPAWN = CLK_HZ / (2 * 2093);
    localparam integer H_GO    = CLK_HZ / (2 * 1047);
    localparam integer H_END   = CLK_HZ / (2 * 523);

    reg [17:0] half, cnt;
    reg [9:0]  dur;

    always @(posedge clk) begin
        if (rst) begin
            dur   <= 10'd0;
            cnt   <= 18'd0;
            half  <= 18'd1;
            piezo <= 1'b0;
        end else begin
            if (ev_end)        begin half <= H_END;   dur <= 10'd400; end
            else if (ev_miss)  begin half <= H_MISS;  dur <= 10'd120; end
            else if (ev_hit)   begin half <= H_HIT;   dur <= 10'd60;  end
            else if (ev_go)    begin half <= H_GO;    dur <= 10'd150; end
            else if (ev_spawn) begin half <= H_SPAWN; dur <= 10'd15;  end
            else if (tick_ms && dur != 10'd0) dur <= dur - 10'd1;

            if (dur == 10'd0 || mute) begin
                piezo <= 1'b0;
                cnt   <= 18'd0;
            end else if (cnt >= half - 18'd1) begin
                cnt   <= 18'd0;
                piezo <= ~piezo;
            end else begin
                cnt <= cnt + 18'd1;
            end
        end
    end
endmodule
`default_nettype wire
