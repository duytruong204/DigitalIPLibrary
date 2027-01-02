// RV32I next-PC logic. Combinational.
// Priority: trap vector > MRET / jump / taken branch target > PC + 4.
module rv32i_next_pc (
    input  wire [31:0] pc_i,                 // Current PC
    input  wire [31:0] alu_result_i,         // Branch or jump target; bit 0 is cleared here
    input  wire [1:0]  pc_kind_i,            // 00 sequential, 01 branch, 10 jump, 11 MRET
    input  wire        branch_taken_i,       // 1 = branch condition is true
    input  wire [31:0] mepc_i,               // Return address for MRET
    input  wire        trap_take_i,          // 1 = select trap_vector_i
    input  wire [31:0] trap_vector_i,        // Trap handler address
    output wire [31:0] pc_plus4_o,           // PC + 4, link value for JAL/JALR
    output wire [31:0] pc_next_o,            // Next PC
    output wire        target_misaligned_o   // 1 = normal next PC is not a multiple of 4
);

    // ---------------- PC + 4 ----------------
    cmn_adder #(.DATA_WIDTH(32)) u_pc_plus4 (
        .a_i     (pc_i),
        .b_i     (32'd4),
        .carry_i (1'b0),
        .sum_o   (pc_plus4_o),
        .carry_o ()
    );

    // ---------------- Normal target ----------------
    // Clearing bit 0 is required for JALR and harmless for branches and JAL
    wire [31:0] jump_target = {alu_result_i[31:1], 1'b0};
    wire        is_branch   = ~pc_kind_i[1] &  pc_kind_i[0];
    wire        is_jump     =  pc_kind_i[1] & ~pc_kind_i[0];
    wire        is_mret     =  pc_kind_i[1] &  pc_kind_i[0];
    wire        tgt_sel     = is_jump | (is_branch & branch_taken_i);
    wire [31:0] target;

    // mux PC: 0 = pc_plus4, 1 = jump_target, 2 = mepc_i, 3 = never selected
    cmn_mux #(.DATA_WIDTH(32), .SEL_WIDTH(2), .N_INPUTS(4)) u_mux_pc (
        .data_i ({32'b0, mepc_i, jump_target, pc_plus4_o}),
        .sel_i  ({is_mret, tgt_sel}),
        .data_o (target)
    );

    // Does not depend on trap_take_i, so no loop through rv32i_commit
    assign target_misaligned_o = |target[1:0];

    // mux TR: 0 = target, 1 = trap_vector_i
    cmn_mux #(.DATA_WIDTH(32), .SEL_WIDTH(1), .N_INPUTS(2)) u_mux_tr (
        .data_i ({trap_vector_i, target}),
        .sel_i  (trap_take_i),
        .data_o (pc_next_o)
    );

endmodule
