// Derived statistics with one shared sequential divider, refreshed every ms:
//   avg_ms  = sum_ms / hits
//   acc_pct = hits * 100 / shots          (FLICK / GRID)
//   trk_pct = on_frames * 100 / tot_frames (TRACK)
`default_nettype none
module stats_calc (
    input  wire        clk,
    input  wire        rst,
    input  wire        tick_ms,
    input  wire [23:0] sum_ms,
    input  wire [9:0]  hits,
    input  wire [9:0]  shots,
    input  wire [11:0] on_frames,
    input  wire [11:0] tot_frames,
    output reg  [13:0] avg_ms,
    output reg  [6:0]  acc_pct,
    output reg  [6:0]  trk_pct
);
    reg  [1:0]  ph;
    reg         start;
    reg  [23:0] num, den;
    wire [23:0] q;
    wire        done, busy;
    udiv #(.W(24)) u_div (.clk(clk), .rst(rst), .start(start), .num(num), .den(den),
                          .quo(q), .done(done), .busy(busy));

    always @(posedge clk) begin
        start <= 1'b0;
        if (rst) begin
            ph      <= 2'd0;
            avg_ms  <= 14'd0;
            acc_pct <= 7'd0;
            trk_pct <= 7'd0;
        end else begin
            if (tick_ms && !busy) begin
                start <= 1'b1;
                case (ph)
                    2'd0: begin num <= sum_ms;                  den <= {14'd0, hits}; end
                    2'd1: begin num <= {14'd0, hits} * 24'd100; den <= {14'd0, shots}; end
                    default: begin num <= {12'd0, on_frames} * 24'd100; den <= {12'd0, tot_frames}; end
                endcase
            end
            if (done) begin
                case (ph)
                    2'd0: avg_ms  <= (hits == 10'd0) ? 14'd0 : (q > 24'd9999) ? 14'd9999 : q[13:0];
                    2'd1: acc_pct <= (shots == 10'd0) ? 7'd0 : (q > 24'd100) ? 7'd100 : q[6:0];
                    default: trk_pct <= (tot_frames == 12'd0) ? 7'd0 : (q > 24'd100) ? 7'd100 : q[6:0];
                endcase
                ph <= (ph == 2'd2) ? 2'd0 : ph + 2'd1;
            end
        end
    end
endmodule
`default_nettype wire
