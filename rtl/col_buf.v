// Double-buffered column buffer: 2 banks x 1024 x 16 bit, simple dual port.
// Infers one RAMB36 in Vivado.  Read data is registered (1 clock latency).
`default_nettype none
module col_buf (
    input  wire        clk,
    input  wire        we,
    input  wire [10:0] waddr,      // {bank, column}
    input  wire [15:0] wdata,
    input  wire [10:0] raddr,
    output reg  [15:0] rdata
);
    (* ram_style = "block" *) reg [15:0] mem [0:2047];

    integer i;
    initial begin
        for (i = 0; i < 2048; i = i + 1) mem[i] = 16'd0;
    end

    always @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end
endmodule
`default_nettype wire
