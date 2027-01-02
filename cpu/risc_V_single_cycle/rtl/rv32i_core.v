// RV32I single-cycle core.
// One instruction is fetched, decoded, executed and retired per clock.
//   - Instruction BRAM is external, clocked on clk_i, addressed by pc_d
//     (the value the PC is about to load), so instr arrives with its pc.
//   - Data BRAM is external, clocked on ~clk_i (reads/writes mid-cycle).
//   - State lives only in the PC, the register file and the trap unit (CSRs).
// ECALL, EBREAK and faults jump to the handler at mtvec. MRET returns to mepc.
module rv32i_core #(
    parameter RESET_PC    = 32'h0000_0000,
    parameter TRAP_VECTOR = 32'h0000_0080    // Reset value of mtvec
) (
    input  wire        clk_i,
    input  wire        rst_n_i,         // Active-low, synchronous reset

    // ---------------- Instruction memory ----------------
    output wire [31:0] imem_addr_o,     // Byte address of the next fetch
    input  wire [31:0] imem_rdata_i,    // Instruction at pc

    // ---------------- Data memory ----------------
    output wire        dmem_en_o,
    output wire [3:0]  dmem_we_o,       // Byte write enables, bit n = byte lane n
    output wire [31:0] dmem_addr_o,     // Word-aligned byte address
    output wire [31:0] dmem_wdata_o,
    input  wire [31:0] dmem_rdata_i,
    input  wire        dmem_fault_i,    // Tie to 0 with BRAM

    // ---------------- Trap status ----------------
    output wire        trap_req_o,      // 1 = the current instruction traps
    output wire [31:0] trap_cause_o,    // Its cause number
    output wire [31:0] trap_pc_o,       // Its address
    output wire        trapped_o,       // 1 after the first trap, until reset
    output wire [31:0] mepc_o,          // CSR mepc
    output wire [31:0] mcause_o         // CSR mcause
);

    // ---------------- Wires ----------------
    wire [31:0] pc, pc_d, pc_next, pc_plus4;
    wire        pc_en;

    wire [31:0] instr = imem_rdata_i;

    wire [2:0]  imm_sel;
    wire [3:0]  alu_op;
    wire        alu_src_a, alu_src_b;
    wire        reg_write;
    wire [1:0]  result_sel;
    wire        mem_read, mem_write;
    wire [2:0]  load_kind;
    wire [1:0]  store_kind;
    wire [2:0]  branch_kind;
    wire [1:0]  pc_kind;
    wire [1:0]  sysop;
    wire        illegal;
    wire [1:0]  csr_op;
    wire        csr_imm;
    wire        mret;

    wire [31:0] rs1, rs2, imm;
    wire [31:0] alu_a, alu_b, alu_result;
    wire        branch_taken;
    wire        target_misaligned;

    wire        lsu_en;
    wire [3:0]  lsu_we;
    wire        misaligned;
    wire [31:0] load_data;

    wire        rf_we;
    wire [31:0] wb_data;

    wire        trap_take;
    wire [31:0] trap_vector;
    wire [31:0] csr_rdata;

    // ---------------- Fetch ----------------
    rv32i_pc_reg #(.RESET_PC(RESET_PC)) u_pc_reg (
        .clk_i     (clk_i),
        .rst_n_i   (rst_n_i),
        .pc_en_i   (pc_en),
        .pc_next_i (pc_next),
        .pc_d_o    (pc_d),
        .pc_o      (pc)
    );

    assign imem_addr_o = pc_d;

    // ---------------- Decode ----------------
    rv32i_control_unit u_control_unit (
        .instr_i       (instr),
        .imm_sel_o     (imm_sel),
        .alu_op_o      (alu_op),
        .alu_src_a_o   (alu_src_a),
        .alu_src_b_o   (alu_src_b),
        .reg_write_o   (reg_write),
        .result_sel_o  (result_sel),
        .mem_read_o    (mem_read),
        .mem_write_o   (mem_write),
        .load_kind_o   (load_kind),
        .store_kind_o  (store_kind),
        .branch_kind_o (branch_kind),
        .pc_kind_o     (pc_kind),
        .fence_pred_o  (),              // FENCE is a no-op: memory system is in order
        .fence_succ_o  (),
        .sysop_o       (sysop),
        .csr_op_o      (csr_op),
        .csr_imm_o     (csr_imm),
        .mret_o        (mret),
        .illegal_o     (illegal)
    );

    rv32i_regfile u_regfile (
        .clk_i      (clk_i),
        .rst_n_i    (rst_n_i),
        .we_i       (rf_we),
        .rd_addr_i  (instr[11:7]),
        .rs1_addr_i (instr[19:15]),
        .rs2_addr_i (instr[24:20]),
        .rd_data_i  (wb_data),
        .rs1_data_o (rs1),
        .rs2_data_o (rs2)
    );

    rv32i_imm_gen u_imm_gen (
        .instr_i   (instr),
        .imm_sel_i (imm_sel),
        .imm_o     (imm)
    );

    // ---------------- Execute ----------------
    // ALU input A: 0 = rs1, 1 = pc
    cmn_mux #(.DATA_WIDTH(32), .SEL_WIDTH(1), .N_INPUTS(2)) u_mux_a (
        .data_i ({pc, rs1}),
        .sel_i  (alu_src_a),
        .data_o (alu_a)
    );

    // ALU input B: 0 = rs2, 1 = imm
    cmn_mux #(.DATA_WIDTH(32), .SEL_WIDTH(1), .N_INPUTS(2)) u_mux_b (
        .data_i ({imm, rs2}),
        .sel_i  (alu_src_b),
        .data_o (alu_b)
    );

    rv32i_alu u_alu (
        .a_i       (alu_a),
        .b_i       (alu_b),
        .alu_op_i  (alu_op),
        .alu_out_o (alu_result)
    );

    rv32i_branch_comp u_branch_cmp (
        .rs1_i          (rs1),
        .rs2_i          (rs2),
        .branch_kind_i  (branch_kind),
        .branch_taken_o (branch_taken)
    );

    // ---------------- Memory ----------------
    rv32i_lsu u_lsu (
        .addr_i       (alu_result),
        .store_data_i (rs2),
        .mem_read_i   (mem_read),
        .mem_write_i  (mem_write),
        .load_kind_i  (load_kind),
        .store_kind_i ({1'b0, store_kind}),
        .dmem_rdata_i (dmem_rdata_i),
        .lsu_en_o     (lsu_en),
        .lsu_we_o     (lsu_we),
        .dmem_addr_o  (dmem_addr_o),
        .dmem_wdata_o (dmem_wdata_o),
        .load_data_o  (load_data),
        .misaligned_o (misaligned)
    );

    // ---------------- Writeback ----------------
    // 0 = ALU, 1 = load data, 2 = PC + 4, 3 = CSR (old value)
    cmn_mux #(.DATA_WIDTH(32), .SEL_WIDTH(2), .N_INPUTS(4)) u_mux_wb (
        .data_i ({csr_rdata, pc_plus4, load_data, alu_result}),
        .sel_i  (result_sel),
        .data_o (wb_data)
    );

    // ---------------- Next PC ----------------
    rv32i_next_pc u_next_pc (
        .pc_i                (pc),
        .alu_result_i        (alu_result),
        .pc_kind_i           (pc_kind),
        .branch_taken_i      (branch_taken),
        .mepc_i              (mepc_o),
        .trap_take_i         (trap_take),
        .trap_vector_i       (trap_vector),
        .pc_plus4_o          (pc_plus4),
        .pc_next_o           (pc_next),
        .target_misaligned_o (target_misaligned)
    );

    // ---------------- Commit ----------------
    rv32i_commit u_commit (
        .rst_n_i             (rst_n_i),
        .pc_i                (pc),
        .reg_write_i         (reg_write),
        .illegal_i           (illegal),
        .sysop_i             (sysop),
        .mem_write_i         (mem_write),
        .target_misaligned_i (target_misaligned),
        .misaligned_i        (misaligned),
        .lsu_en_i            (lsu_en),
        .lsu_we_i            (lsu_we),
        .dmem_fault_i        (dmem_fault_i),
        .trap_take_i         (trap_take),
        .pc_en_o             (pc_en),
        .rf_we_o             (rf_we),
        .dmem_en_o           (dmem_en_o),
        .dmem_we_o           (dmem_we_o),
        .trap_req_o          (trap_req_o),
        .trap_cause_o        (trap_cause_o),
        .trap_pc_o           (trap_pc_o)
    );

    // ---------------- Trap unit and CSRs ----------------
    rv32i_trap #(.TRAP_VECTOR(TRAP_VECTOR)) u_trap (
        .clk_i         (clk_i),
        .rst_n_i       (rst_n_i),
        .trap_req_i    (trap_req_o),
        .trap_cause_i  (trap_cause_o),
        .trap_pc_i     (trap_pc_o),
        .trap_take_o   (trap_take),
        .trap_vector_o (trap_vector),
        .mret_i        (mret),
        .mepc_o        (mepc_o),
        .mcause_o      (mcause_o),
        .csr_addr_i    (instr[31:20]),
        .csr_op_i      (csr_op),
        .csr_imm_i     (csr_imm),
        .rs1_data_i    (rs1),
        .zimm_i        (instr[19:15]),
        .csr_rdata_o   (csr_rdata),
        .trapped_o     (trapped_o)
    );

endmodule
