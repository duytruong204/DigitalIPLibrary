// cmn_pll: one clock generator for Quartus, Vivado and simulation.
//   Quartus : ALTPLL       (Cyclone IV, Cyclone 10 LP, MAX 10)
//   Vivado  : MMCME2_BASE  (Artix-7, Spartan-7, Kintex-7, Zynq-7000)
//   Other   : simulation model, clk_o = clk_i
// Frequencies must be whole MHz. In Vivado, use OUTPUT_FREQ >= 10 MHz.
module cmn_pll #(
    parameter INPUT_FREQ  = 50_000_000,   // board clock in Hz
    parameter OUTPUT_FREQ = 10_000_000    // CPU clock in Hz
) (
    input  wire clk_i,
    input  wire rst_n_i,     // active-low PLL reset
    output wire clk_o,
    output wire locked_o     // 1 = clk_o is stable
);
    // Constants only: these create no hardware
    localparam IN_MHZ  = INPUT_FREQ  / 1_000_000;
    localparam OUT_MHZ = OUTPUT_FREQ / 1_000_000;

`ifdef ALTERA_RESERVED_QIS
    // ---------------- Quartus (macro set by Quartus synthesis) ----------------
    wire [4:0] pll_clk;

    altpll #(
        .operation_mode         ("NORMAL"),
        .compensate_clock       ("CLK0"),
        .inclk0_input_frequency (1_000_000 / IN_MHZ),   // period in ps
        .clk0_multiply_by       (OUT_MHZ),
        .clk0_divide_by         (IN_MHZ),
        .clk0_duty_cycle        (50),
        .clk0_phase_shift       ("0"),
        .width_clock            (5),
        .lpm_type               ("altpll")
    ) u_pll (
        .inclk  ({1'b0, clk_i}),
        .areset (~rst_n_i),
        .clk    (pll_clk),
        .locked (locked_o)
    );

    assign clk_o = pll_clk[0];

`else
`ifdef SYNTHESIS
    // ---------------- Vivado (macro set by Vivado synthesis) ------------------
    localparam MULT = 1000 / IN_MHZ;              // internal VCO near 1000 MHz
    localparam DIV  = (IN_MHZ * MULT) / OUT_MHZ;  // maximum 128

    wire clk_fb, clk_pll;

    MMCME2_BASE #(
        .CLKIN1_PERIOD    (1000.0 / IN_MHZ),      // ns
        .DIVCLK_DIVIDE    (1),
        .CLKFBOUT_MULT_F  (MULT * 1.0),
        .CLKOUT0_DIVIDE_F (DIV * 1.0)
    ) u_pll (
        .CLKIN1    (clk_i),
        .RST       (~rst_n_i),
        .PWRDWN    (1'b0),
        .CLKFBIN   (clk_fb),
        .CLKFBOUT  (clk_fb),
        .CLKFBOUTB (),
        .CLKOUT0   (clk_pll),
        .CLKOUT0B  (),
        .CLKOUT1   (),
        .CLKOUT1B  (),
        .CLKOUT2   (),
        .CLKOUT2B  (),
        .CLKOUT3   (),
        .CLKOUT3B  (),
        .CLKOUT4   (),
        .CLKOUT5   (),
        .CLKOUT6   (),
        .LOCKED    (locked_o)
    );

    BUFG u_bufg (.I(clk_pll), .O(clk_o));

`else
    // ---------------- Simulation: no frequency change -------------------------
    assign clk_o    = clk_i;
    assign locked_o = rst_n_i;
`endif
`endif
endmodule
