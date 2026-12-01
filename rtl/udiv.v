// Unsigned restoring divider, one quotient bit per clock (W clocks).
// Pulse `start` with num/den; `done` pulses for one clock when quo is valid.
// den == 0 returns all ones.
`default_nettype none
module udiv #(
    parameter W = 20
) (
    input  wire         clk,
    input  wire         rst,
    input  wire         start,
    input  wire [W-1:0] num,
    input  wire [W-1:0] den,
    output reg  [W-1:0] quo,
    output reg          done,
    output wire         busy
);
    reg [W-1:0] q, d;
    reg [W:0]   r;
    reg [6:0]   cnt;
    reg         run;
    reg [W:0]   rs;          // combinational temp
    reg         bit_q;

    assign busy = run;

    always @(posedge clk) begin
        done <= 1'b0;
        if (rst) begin
            run <= 1'b0;
            cnt <= 7'd0;
        end else if (start) begin
            q   <= num;
            d   <= den;
            r   <= {(W+1){1'b0}};
            cnt <= W;
            run <= 1'b1;
        end else if (run) begin
            rs = {r[W-1:0], q[W-1]};
            if (rs >= {1'b0, d}) begin
                r     <= rs - {1'b0, d};
                bit_q = 1'b1;
            end else begin
                r     <= rs;
                bit_q = 1'b0;
            end
            q   <= {q[W-2:0], bit_q};
            cnt <= cnt - 7'd1;
            if (cnt == 7'd1) begin
                run  <= 1'b0;
                done <= 1'b1;
                quo  <= {q[W-2:0], bit_q};
            end
        end
    end
endmodule
`default_nettype wire
