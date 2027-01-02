# Timing constraints for rv32i_top (Quartus Timing Analyzer)
# Port names must match rv32i_top: clk_i, rst_n_i, trap_req_o

# Board clock. 20.000 ns = 50 MHz.
# Set this to the REAL clock on your board: period = 1000 / MHz.
create_clock -name clk -period 20.000 [get_ports {clk_i}]

# Clocks made by a PLL, if the design has one
derive_pll_clocks

# Clock jitter and uncertainty
derive_clock_uncertainty

# u_dmem uses ~clk_i. No extra clock is needed: Quartus sees the inversion
# and checks the half-cycle paths (10 ns at 50 MHz) automatically.

# Reset button: asynchronous to clk. Use only with a 2-flip-flop synchronizer.
set_false_path -from [get_ports {rst_n_i}]

# LED output: its timing does not matter
set_false_path -to [get_ports {trap_req_o}]
