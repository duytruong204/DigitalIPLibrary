// RV32I commit unit. Combinational.
// Decides whether the current instruction updates state or raises a trap.
module rv32i_commit (
    // ---------------- Reset and PC ----------------
    input  wire        rst_n_i,              // Active-low reset: 0 blocks all writes
    input  wire [31:0] pc_i,                 // Current PC, from rv32i_pc_reg

    // ---------------- From rv32i_control_unit ----------------
    input  wire        reg_write_i,          // 1 = instruction wants to write rd
    input  wire        illegal_i,            // 1 = illegal instruction
    input  wire [1:0]  sysop_i,              // 00 none, 01 ECALL, 10 EBREAK, 11 reserved (illegal)
    input  wire        mem_write_i,          // Data fault cause: 1 = store, 0 = load

    // ---------------- From rv32i_next_pc ----------------
    input  wire        target_misaligned_i,  // 1 = taken branch/jump target is misaligned

    // ---------------- From rv32i_lsu ----------------
    input  wire        misaligned_i,         // 1 = load/store address is misaligned
    input  wire        lsu_en_i,             // 1 = memory access requested
    input  wire [3:0]  lsu_we_i,             // Requested byte writes, bit n = byte lane n

    // ---------------- From data memory and trap handler ----------------
    input  wire        dmem_fault_i,         // 1 = data memory error; tie to 0 with BRAM
    input  wire        trap_take_i,          // 1 = trap accepted, PC may move to the vector

    // ---------------- To PC and register file ----------------
    output wire        pc_en_o,              // 1 = PC may change, 0 = hold (reset or trap waiting)
    output wire        rf_we_o,              // Final register file write enable

    // ---------------- To data memory ----------------
    output wire        dmem_en_o,            // Final data memory enable
    output wire [3:0]  dmem_we_o,            // Final byte write enables, bit n = byte lane n

    // ---------------- To trap handler ----------------
    output wire        trap_req_o,           // 1 = fault, ECALL or EBREAK on this instruction
    output wire [31:0] trap_cause_o,         // RISC-V cause number, valid when trap_req_o = 1
    output wire [31:0] trap_pc_o             // PC of the trapping instruction, valid when trap_req_o = 1
);

    // ---------------- Exception detect ----------------
    wire ecall       = ~sysop_i[1] &  sysop_i[0];
    wire ebreak      =  sysop_i[1] & ~sysop_i[0];
    wire illegal_all = illegal_i | (&sysop_i);  // reserved sysop is illegal

    // Known before the memory access
    wire early_trap = illegal_all | ecall | ebreak |
                      target_misaligned_i | misaligned_i;

    // ---------------- Data memory ----------------
    // Must not depend on dmem_fault_i or trap_take_i (combinational loop)
    assign dmem_en_o = rst_n_i & lsu_en_i & ~early_trap;
    assign dmem_we_o = lsu_we_i & {4{dmem_en_o}};

    // ---------------- Trap request ----------------
    wire access_fault = dmem_en_o & dmem_fault_i;

    assign trap_req_o = rst_n_i & (early_trap | access_fault);
    assign trap_pc_o  = pc_i;

    reg [3:0] cause;

    always @(*) begin
        cause = 4'd0;  // default, also instruction address misaligned
        if (trap_req_o) begin
            if (illegal_all)              cause = 4'd2;
            else if (ecall)               cause = 4'd11;  // ECALL from M-mode
            else if (ebreak)              cause = 4'd3;
            else if (target_misaligned_i) cause = 4'd0;
            else if (misaligned_i)        cause = mem_write_i ? 4'd6 : 4'd4;
            else                          cause = mem_write_i ? 4'd7 : 4'd5;
        end
    end

    assign trap_cause_o = {28'b0, cause};

    // ---------------- Commit ----------------
    assign rf_we_o = rst_n_i & reg_write_i & ~trap_req_o;
    assign pc_en_o = rst_n_i & (~trap_req_o | trap_take_i);

endmodule