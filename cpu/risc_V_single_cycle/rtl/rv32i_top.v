// RV32I single-cycle system top.
// rv32i_core + instruction BRAM (clk_i) + data BRAM (~clk_i).
// The trap unit is inside the core. ECALL, EBREAK and faults jump to the handler
// at TRAP_VECTOR, which can return with MRET.
//
// Memory map: imem and dmem are separate (Harvard). Each BRAM uses only
// address bits [ADDR_WIDTH+1:2]; higher address bits alias.
module rv32i_top #(
    parameter RESET_PC        = 32'h0000_0000,
    parameter TRAP_VECTOR     = 32'h0000_0080,   // Address of the trap handler code
    parameter IMEM_ADDR_WIDTH = 10,   // 1024 words = 4 KiB
    parameter DMEM_ADDR_WIDTH = 10,   // 1024 words = 4 KiB
    parameter IMEM_INIT_FILE  = "D:/MyProject/DigitalIPLibrary/cpu/risc_V_single_cycle/sw/imem.hex"   // Program, hex, one 32-bit word per line
) (
    input  wire        clk_i,
    input  wire        rst_n_i,       // Active-low; synchronized to clk_cpu below

    // ---------------- Status ----------------
    output wire        trap_req_o,    // 1 = a trap has happened; stays 1 until reset
    output wire [31:0] trap_cause_o,  // CSR mcause: cause of the last trap
    output wire [31:0] trap_pc_o      // CSR mepc: trap PC; the handler can change it
);

    // ---------------- Wires ----------------
    wire        clk_cpu;
    wire        pll_locked;
    wire        rst_async_n, rst_n;
    wire [31:0] imem_addr, imem_rdata;

    wire        dmem_en;
    wire [3:0]  dmem_we;
    wire [31:0] dmem_addr, dmem_wdata, dmem_rdata;

    // ---------------- Clocking ----------------
    cmn_pll #(
        .INPUT_FREQ  (50_000_000),    // board clock in Hz
        .OUTPUT_FREQ (10_000_000)     // CPU clock in Hz
    ) u_pll (
        .clk_i   (clk_i),
        .rst_n_i (rst_n_i),
        .clk_o   (clk_cpu),
        .locked_o(pll_locked)
    );

    // ---------------- Reset synchronizer ----------------
    // Reset starts at once and ends on a clk_cpu edge, two clocks after the
    // button is released and the PLL is locked.
    reg [1:0] rst_sync;

    assign rst_async_n = rst_n_i & pll_locked;
    assign rst_n       = rst_sync[1];

    always @(posedge clk_cpu or negedge rst_async_n) begin
        if (!rst_async_n)
            rst_sync <= 2'b00;
        else
            rst_sync <= {rst_sync[0], 1'b1};
    end

    // Data BRAM accesses on the falling edge of clk_cpu, so the CPU can read the data on the next rising edge.
    wire dmem_clk = ~clk_cpu;

    // ---------------- Core ----------------
    rv32i_core #(.RESET_PC(RESET_PC), .TRAP_VECTOR(TRAP_VECTOR)) u_core (
        .clk_i         (clk_cpu),
        .rst_n_i       (rst_n),
        .imem_addr_o   (imem_addr),
        .imem_rdata_i  (imem_rdata),
        .dmem_en_o     (dmem_en),
        .dmem_we_o     (dmem_we),
        .dmem_addr_o   (dmem_addr),
        .dmem_wdata_o  (dmem_wdata),
        .dmem_rdata_i  (dmem_rdata),
        .dmem_fault_i  (1'b0),          // BRAM never faults
        .trap_req_o    (),              // one clock per trap; for simulation
        .trap_cause_o  (),
        .trap_pc_o     (),
        .trapped_o     (trap_req_o),
        .mepc_o        (trap_pc_o),
        .mcause_o      (trap_cause_o)
    );

    // ---------------- Instruction memory ----------------
    cmn_bram_sp #(
        .ADDR_WIDTH (IMEM_ADDR_WIDTH),
        .BYTE_WRITE (0),                // 32-bit read-only RAM, loads INIT_FILE
        .INIT_FILE  (IMEM_INIT_FILE)
    ) u_imem (
        .clk_i   (clk_cpu),
        .en_i    (1'b1),
        .we_i    (4'b0000),
        .addr_i  (imem_addr),
        .wdata_i (32'b0),
        .rdata_o (imem_rdata)
    );

    // ---------------- Data memory ----------------
    cmn_bram_sp #(
        .ADDR_WIDTH (DMEM_ADDR_WIDTH),
        .BYTE_WRITE (1)                // 32-bit read/write RAM
    ) u_dmem (
        .clk_i   (dmem_clk),
        .en_i    (dmem_en),
        .we_i    (dmem_we),
        .addr_i  (dmem_addr),
        .wdata_i (dmem_wdata),
        .rdata_o (dmem_rdata)
    );

endmodule
