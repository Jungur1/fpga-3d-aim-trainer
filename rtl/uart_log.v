// Shot log over UART, 115200 8N1.  On `send`, transmits an 8-byte packet:
//   A5 | kind | mode | ms_hi | ms_lo | combo | hits_lo | checksum (sum of 1..6)
// kind: 0 miss, 1 hit, 2 reaction, 3 session end.  Packets during a busy
// transmission are dropped (one shot every ~0.7 ms is the limit).
`default_nettype none
module uart_log #(
    parameter CLK_HZ = 33_333_333,
    parameter BAUD   = 115200
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        send,
    input  wire [7:0]  kind,
    input  wire [1:0]  mode,
    input  wire [13:0] ms,
    input  wire [7:0]  combo,
    input  wire [9:0]  hits,
    output reg         tx
);
    localparam integer DIV = CLK_HZ / BAUD;

    reg [63:0] pkt;
    reg [3:0]  byte_i;      // bytes left
    reg [3:0]  bit_i;       // 0 start, 1..8 data, 9 stop
    reg [15:0] cnt;
    reg        busy;
    reg [7:0]  cur;

    wire [7:0] b1 = kind;
    wire [7:0] b2 = {6'd0, mode};
    wire [7:0] b3 = {2'd0, ms[13:8]};
    wire [7:0] b4 = ms[7:0];
    wire [7:0] b5 = combo;
    wire [7:0] b6 = hits[7:0];
    wire [7:0] cs = b1 + b2 + b3 + b4 + b5 + b6;

    always @(posedge clk) begin
        if (rst) begin
            tx     <= 1'b1;
            busy   <= 1'b0;
            byte_i <= 4'd0;
            bit_i  <= 4'd0;
            cnt    <= 16'd0;
        end else if (!busy) begin
            tx <= 1'b1;
            if (send) begin
                pkt    <= {8'hA5, b1, b2, b3, b4, b5, b6, cs};
                byte_i <= 4'd8;
                bit_i  <= 4'd0;
                cnt    <= 16'd0;
                busy   <= 1'b1;
            end
        end else begin
            if (cnt == 16'd0) begin
                case (bit_i)
                    4'd0: begin tx <= 1'b0; cur <= pkt[63:56]; end    // start bit
                    4'd9: tx <= 1'b1;                                 // stop bit
                    default: begin tx <= cur[0]; cur <= {1'b0, cur[7:1]}; end
                endcase
            end
            if (cnt == DIV - 1) begin
                cnt <= 16'd0;
                if (bit_i == 4'd9) begin
                    bit_i  <= 4'd0;
                    pkt    <= {pkt[55:0], 8'h00};
                    byte_i <= byte_i - 4'd1;
                    if (byte_i == 4'd1) busy <= 1'b0;
                end else begin
                    bit_i <= bit_i + 4'd1;
                end
            end else begin
                cnt <= cnt + 16'd1;
            end
        end
    end
endmodule
`default_nettype wire
