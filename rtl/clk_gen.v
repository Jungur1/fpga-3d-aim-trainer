// Clock generation.
//   USE_MMCM = 1 : board clock switch on F (50 MHz) -> MMCM -> 33.333 MHz
//                  (VCO = 50 x 20 = 1000 MHz, /30) -> 60.1 fps
//   USE_MMCM = 0 : the board clock is used directly (e.g. switch E = 25 MHz
//                  -> 45 fps).  Set CLK_HZ in aim_top accordingly.
// Define SIM to bypass the Xilinx primitives in simulation.
`default_nettype none
module clk_gen #(
    parameter USE_MMCM = 1
) (
    input  wire clk_in,
    output wire clk,
    output wire locked
);
`ifdef SIM
    assign clk    = clk_in;
    assign locked = 1'b1;
`else
    generate
        if (USE_MMCM) begin : g_mmcm
            wire fb, fb_buf, c0;
            MMCME2_BASE #(
                .BANDWIDTH        ("OPTIMIZED"),
                .CLKIN1_PERIOD    (20.0),
                .DIVCLK_DIVIDE    (1),
                .CLKFBOUT_MULT_F  (20.0),
                .CLKOUT0_DIVIDE_F (30.0),
                .CLKOUT0_PHASE    (0.0),
                .CLKOUT0_DUTY_CYCLE (0.5)
            ) u_mmcm (
                .CLKIN1   (clk_in),
                .CLKFBIN  (fb_buf),
                .CLKFBOUT (fb),
                .CLKFBOUTB(),
                .CLKOUT0  (c0),
                .CLKOUT0B (),
                .CLKOUT1  (), .CLKOUT1B (),
                .CLKOUT2  (), .CLKOUT2B (),
                .CLKOUT3  (), .CLKOUT3B (),
                .CLKOUT4  (), .CLKOUT5  (), .CLKOUT6 (),
                .LOCKED   (locked),
                .PWRDWN   (1'b0),
                .RST      (1'b0)
            );
            BUFG u_bfb (.I(fb), .O(fb_buf));
            BUFG u_bc0 (.I(c0), .O(clk));
        end else begin : g_direct
            BUFG u_bc (.I(clk_in), .O(clk));
            assign locked = 1'b1;
        end
    endgenerate
`endif
endmodule

// Forwards the pixel clock to the TFT pin through an ODDR (same phase as the
// lab design, where disp_clk = clk).
module clk_fwd (
    input  wire clk,
    output wire pin
);
`ifdef SIM
    assign pin = clk;
`else
    ODDR #(
        .DDR_CLK_EDGE("OPPOSITE_EDGE"),
        .INIT(1'b0),
        .SRTYPE("SYNC")
    ) u_oddr (
        .Q(pin), .C(clk), .CE(1'b1), .D1(1'b1), .D2(1'b0), .R(1'b0), .S(1'b0)
    );
`endif
endmodule
`default_nettype wire
