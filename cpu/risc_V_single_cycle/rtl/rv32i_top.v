// RV32I single-cycle system top.
// rv32i_core + instruction BRAM (clk_i) + data BRAM (~clk_i).
// No trap handler: trap_take/trap_vector are tied to 0, so ECALL, EBREAK
// and faults hold the PC on the trapping instruction (trap_req_o stays 1).
// This is the intended way to end a test program.
//
// Memory map: imem and dmem are separate (Harvard). Each BRAM uses only
// address bits [ADDR_WIDTH+1:2]; higher address bits alias.
module rv32i_top #(
    parameter RESET_PC        = 32'h0000_0000,
    parameter IMEM_ADDR_WIDTH = 10,   // 1024 words = 4 KiB
    parameter DMEM_ADDR_WIDTH = 10,   // 1024 words = 4 KiB
    parameter IMEM_INIT_FILE  = "D:/MyProject/DigitalIPLibrary/cpu/risc_V_single_cycle/rtl/imem.hex",   // Program, hex, one 32-bit word per line
    parameter DMEM_INIT_FILE  = "D:/MyProject/DigitalIPLibrary/cpu/risc_V_single_cycle/rtl/dmem.hex"    // Optional initial data
) (
    input  wire        clk_i,
    input  wire        rst_n_i,       // Active-low, synchronous; hold 0 for >= 1 rising edge

    // ---------------- Status ----------------
    output wire        trap_req_o,    // 1 = core stopped on a trap (ECALL/EBREAK/fault)
    output wire [31:0] trap_cause_o,  // RISC-V cause number, valid when trap_req_o = 1
    output wire [31:0] trap_pc_o      // PC of the trapping instruction
);

    // ---------------- Wires ----------------
    wire [31:0] imem_addr, imem_rdata;

    wire        dmem_en;
    wire [3:0]  dmem_we;
    wire [31:0] dmem_addr, dmem_wdata, dmem_rdata;

    // Data BRAM accesses on the falling edge of clk_i
    wire dmem_clk = ~clk_i;

    // ---------------- Core ----------------
    rv32i_core #(.RESET_PC(RESET_PC)) u_core (
        .clk_i         (clk_i),
        .rst_n_i       (rst_n_i),
        .imem_addr_o   (imem_addr),
        .imem_rdata_i  (imem_rdata),
        .dmem_en_o     (dmem_en),
        .dmem_we_o     (dmem_we),
        .dmem_addr_o   (dmem_addr),
        .dmem_wdata_o  (dmem_wdata),
        .dmem_rdata_i  (dmem_rdata),
        .dmem_fault_i  (1'b0),          // BRAM never faults
        .trap_req_o    (trap_req_o),
        .trap_cause_o  (trap_cause_o),
        .trap_pc_o     (trap_pc_o),
        .trap_take_i   (1'b0),          // No trap handler
        .trap_vector_i (32'b0)
    );

    // ---------------- Instruction memory ----------------
    cmm_bram_sp #(
        .ADDR_WIDTH (IMEM_ADDR_WIDTH),
        .BYTE_WRITE (0),                // 32-bit read-only RAM, loads INIT_FILE
        .INIT_FILE  (IMEM_INIT_FILE)
    ) u_imem (
        .clk_i   (clk_i),
        .en_i    (1'b1),
        .we_i    (4'b0000),
        .addr_i  (imem_addr),
        .wdata_i (32'b0),
        .rdata_o (imem_rdata)
    );

    // ---------------- Data memory ----------------
    cmm_bram_sp #(
        .ADDR_WIDTH (DMEM_ADDR_WIDTH),
        .INIT_FILE  (DMEM_INIT_FILE)
    ) u_dmem (
        .clk_i   (dmem_clk),
        .en_i    (dmem_en),
        .we_i    (dmem_we),
        .addr_i  (dmem_addr),
        .wdata_i (dmem_wdata),
        .rdata_o (dmem_rdata)
    );

endmodule
