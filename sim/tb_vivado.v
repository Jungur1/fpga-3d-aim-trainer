// Vivado simulator (xsim) testbench: clocks sim/tb_frame.v and writes every
// rendered pixel to pixels.txt ("x y r g b").  Compare with the Python model:
//   python tools/golden_model.py   (writes sim/golden_frame.png for the picture)
`timescale 1ns / 1ps
module tb_vivado;
    reg clk = 1'b0;
    always #15 clk = ~clk;               // 33.33 MHz

    wire [9:0]  ox;
    wire [8:0]  oy;
    wire        ovalid;
    wire [7:0]  r, g, b;
    wire [2:0]  vis;
    wire [47:0] cx_bus, cy_bus;
    wire [8:0]  center_h;

    tb_frame #(.HD(12'd0), .HOR(0), .Y0(9'd200), .NROWS(9'd80)) dut (
        .clk(clk), .ox(ox), .oy(oy), .ovalid(ovalid), .r(r), .g(g), .b(b),
        .vis(vis), .cx_bus(cx_bus), .cy_bus(cy_bus), .center_h(center_h));

    integer f;
    integer n = 0;
    initial begin
        f = $fopen("pixels.txt", "w");
        #(30 * (100000 + 800 * 80 + 50));
        $display("pixels written: %0d, centre column height %0d, visible targets %b",
                 n, center_h, vis);
        $fclose(f);
        $finish;
    end
    always @(posedge clk) begin
        if (ovalid) begin
            $fdisplay(f, "%0d %0d %0d %0d %0d", ox, oy, r, g, b);
            n = n + 1;
        end
    end
endmodule
