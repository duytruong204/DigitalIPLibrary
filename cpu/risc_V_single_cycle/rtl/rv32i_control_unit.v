// RV32I control unit. Combinational.
// Decodes the instruction into control signals.
module rv32i_control_unit (
    input  wire [31:0] instr_i,        // Current instruction
    output reg  [2:0]  imm_sel_o,      // 000 I, 001 S, 010 B, 011 U, 100 J
    output reg  [3:0]  alu_op_o,       // {alternate bit, funct3}; 1111 = LUI
    output reg         alu_src_a_o,    // 0 = rs1, 1 = pc
    output reg         alu_src_b_o,    // 0 = rs2, 1 = imm
    output wire        reg_write_o,    // 1 = instruction wants to write rd
    output reg  [1:0]  result_sel_o,   // 00 = ALU, 01 = load data, 10 = PC + 4, 11 = CSR
    output wire        mem_read_o,     // 1 = load
    output wire        mem_write_o,    // 1 = store
    output wire [2:0]  load_kind_o,    // LB 000, LH 001, LW 010, LBU 100, LHU 101
    output wire [1:0]  store_kind_o,   // SB 00, SH 01, SW 10
    output wire [2:0]  branch_kind_o,  // BEQ 000, BNE 001, BLT 100, BGE 101, BLTU 110, BGEU 111
    output wire [1:0]  pc_kind_o,      // 00 = sequential, 01 = branch, 10 = jump, 11 = MRET
    output wire [3:0]  fence_pred_o,   // FENCE predecessor, unused in this core
    output wire [3:0]  fence_succ_o,   // FENCE successor, unused in this core
    output reg  [1:0]  sysop_o,        // 00 none, 01 ECALL, 10 EBREAK
    output wire [1:0]  csr_op_o,       // 00 none, 01 write, 10 set, 11 clear
    output wire        csr_imm_o,      // 1 = CSR source is instr[19:15], 0 = rs1
    output wire        mret_o,         // 1 = MRET
    output wire        illegal_o       // 1 = instruction not supported
);

    // Opcodes
    localparam [6:0] OP_LUI    = 7'b0110111;
    localparam [6:0] OP_AUIPC  = 7'b0010111;
    localparam [6:0] OP_JAL    = 7'b1101111;
    localparam [6:0] OP_JALR   = 7'b1100111;
    localparam [6:0] OP_BRANCH = 7'b1100011;
    localparam [6:0] OP_LOAD   = 7'b0000011;
    localparam [6:0] OP_STORE  = 7'b0100011;
    localparam [6:0] OP_IMM    = 7'b0010011;
    localparam [6:0] OP_REG    = 7'b0110011;
    localparam [6:0] OP_FENCE  = 7'b0001111;
    localparam [6:0] OP_SYSTEM = 7'b1110011;

    // Immediate formats
    localparam [2:0] IMM_I = 3'b000;
    localparam [2:0] IMM_S = 3'b001;
    localparam [2:0] IMM_B = 3'b010;
    localparam [2:0] IMM_U = 3'b011;
    localparam [2:0] IMM_J = 3'b100;

    localparam [3:0] ALU_ADD = 4'b0000;
    localparam [3:0] ALU_LUI = 4'b1111;

    // ---------------- Instruction fields ----------------
    wire [2:0] funct3 = instr_i[14:12];
    wire [6:0] funct7 = instr_i[31:25];

    wire f7_zero  = ~(|funct7);                                  // 0000000
    wire f7_alt   = funct7[5] & ~(|{funct7[6], funct7[4:0]});    // 0100000
    wire is_shift = ~funct3[1] & funct3[0];                      // 001 or 101
    wire is_right = funct3[2] & is_shift;                        // 101
    wire is_add   = ~(|funct3);                                  // 000

    // ---------------- CSR access check ----------------
    wire [11:0] csr_addr  = instr_i[31:20];
    wire        is_csr    = |funct3[1:0];                       // not 000, 100
    wire        csr_write = ~funct3[1] | (|instr_i[19:15]);     // set/clear with 0 only read
    wire        csr_ro    = csr_addr[11] & csr_addr[10];        // read-only address range
    reg         csr_known;

    always @(*) begin
        case (csr_addr)
            12'h300, 12'h301, 12'h304, 12'h305,     // mstatus, misa, mie, mtvec
            12'h310,                                // mstatush
            12'h340, 12'h341, 12'h342, 12'h343,     // mscratch, mepc, mcause, mtval
            12'h344,                                // mip
            12'hF11, 12'hF12, 12'hF13, 12'hF14,     // mvendorid, marchid, mimpid, mhartid
            12'hF15: csr_known = 1'b1;              // mconfigptr
            default: csr_known = 1'b0;
        endcase
    end

    // ---------------- Main decode ----------------
    reg       legal;
    reg       reg_write;
    reg       mem_read;
    reg       mem_write;
    reg [1:0] pc_kind;
    reg [1:0] csr_op;
    reg       mret;

    always @(*) begin
        // Defaults: no side effects, illegal unless decoded below
        imm_sel_o    = IMM_I;
        alu_op_o     = ALU_ADD;
        alu_src_a_o  = 1'b0;
        alu_src_b_o  = 1'b0;
        result_sel_o = 2'b00;
        sysop_o      = 2'b00;
        reg_write    = 1'b0;
        mem_read     = 1'b0;
        mem_write    = 1'b0;
        pc_kind      = 2'b00;
        csr_op       = 2'b00;
        mret         = 1'b0;
        legal        = 1'b0;

        case (instr_i[6:0])
            OP_LUI: begin
                imm_sel_o   = IMM_U;
                alu_op_o    = ALU_LUI;
                alu_src_b_o = 1'b1;
                reg_write   = 1'b1;
                legal       = 1'b1;
            end
            OP_AUIPC: begin  // pc + imm
                imm_sel_o   = IMM_U;
                alu_src_a_o = 1'b1;
                alu_src_b_o = 1'b1;
                reg_write   = 1'b1;
                legal       = 1'b1;
            end
            OP_JAL: begin  // target = pc + imm
                imm_sel_o    = IMM_J;
                alu_src_a_o  = 1'b1;
                alu_src_b_o  = 1'b1;
                reg_write    = 1'b1;
                result_sel_o = 2'b10;
                pc_kind      = 2'b10;
                legal        = 1'b1;
            end
            OP_JALR: begin  // target = rs1 + imm
                alu_src_b_o  = 1'b1;
                reg_write    = 1'b1;
                result_sel_o = 2'b10;
                pc_kind      = 2'b10;
                legal        = is_add;  // funct3 must be 000
            end
            OP_BRANCH: begin  // target = pc + imm
                imm_sel_o   = IMM_B;
                alu_src_a_o = 1'b1;
                alu_src_b_o = 1'b1;
                pc_kind     = 2'b01;
                legal       = funct3[2] | ~funct3[1];  // not 010, 011
            end
            OP_LOAD: begin  // address = rs1 + imm
                alu_src_b_o  = 1'b1;
                reg_write    = 1'b1;
                result_sel_o = 2'b01;
                mem_read     = 1'b1;
                legal        = ~(funct3[1] & (funct3[0] | funct3[2]));  // not 011, 110, 111
            end
            OP_STORE: begin  // address = rs1 + imm
                imm_sel_o   = IMM_S;
                alu_src_b_o = 1'b1;
                mem_write   = 1'b1;
                legal       = ~funct3[2] & ~(funct3[1] & funct3[0]);  // 000, 001, 010
            end
            OP_IMM: begin
                // instr[30] is an immediate bit except for SRLI/SRAI
                alu_op_o    = {is_right & funct7[5], funct3};
                alu_src_b_o = 1'b1;
                reg_write   = 1'b1;
                legal       = ~is_shift | f7_zero | (is_right & f7_alt);
            end
            OP_REG: begin
                alu_op_o  = {funct7[5], funct3};
                reg_write = 1'b1;
                legal     = f7_zero | (f7_alt & (is_add | is_right));  // alt: SUB, SRA
            end
            OP_FENCE: legal = is_add;  // FENCE = no operation; FENCE.I is illegal
            OP_SYSTEM: begin
                if (is_csr) begin  // rd = old CSR value
                    reg_write    = 1'b1;
                    result_sel_o = 2'b11;
                    csr_op       = funct3[1:0] & {2{csr_write}};
                    legal        = csr_known & ~(csr_ro & csr_write);
                end else begin
                    case (instr_i[31:7])
                        25'h0000000: begin  // ECALL
                            sysop_o = 2'b01;
                            legal   = 1'b1;
                        end
                        25'h0002000: begin  // EBREAK
                            sysop_o = 2'b10;
                            legal   = 1'b1;
                        end
                        25'h0604000: begin  // MRET: next PC = mepc
                            pc_kind = 2'b11;
                            mret    = 1'b1;
                            legal   = 1'b1;
                        end
                        default: legal = 1'b0;  // WFI, SRET not supported
                    endcase
                end
            end
            default: legal = 1'b0;
        endcase
    end

    // ---------------- Outputs ----------------
    // An illegal instruction requests no write, memory access or jump
    assign illegal_o   = ~legal;
    assign reg_write_o = reg_write & legal;
    assign mem_read_o  = mem_read  & legal;
    assign mem_write_o = mem_write & legal;
    assign pc_kind_o   = pc_kind & {2{legal}};
    assign csr_op_o    = csr_op  & {2{legal}};
    assign mret_o      = mret    & legal;

    // Used only when the matching instruction type is active
    assign load_kind_o   = funct3;
    assign store_kind_o  = funct3[1:0];
    assign branch_kind_o = funct3;
    assign csr_imm_o     = funct3[2];
    assign fence_pred_o  = instr_i[27:24];
    assign fence_succ_o  = instr_i[23:20];

endmodule
