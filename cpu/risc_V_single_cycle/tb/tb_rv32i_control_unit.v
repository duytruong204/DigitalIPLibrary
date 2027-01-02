`timescale 1ns/1ps
// Self-checking testbench for rv32i_control_unit (Verilog-2001)
// An expected value of x means "don't care" for that instruction.
module tb_rv32i_control_unit;

    // Control values from the spec. Change them here if yours differ.
    localparam [2:0] IMM_I = 3'd0, IMM_S = 3'd1, IMM_B = 3'd2,
                     IMM_U = 3'd3, IMM_J = 3'd4;
    localparam [3:0] ADD = 4'b0000, SUB  = 4'b1000, SLL = 4'b0001,
                     SLT = 4'b0010, SLTU = 4'b0011, XOR = 4'b0100,
                     SRL = 4'b0101, SRA  = 4'b1101, OR  = 4'b0110,
                     AND = 4'b0111, PASS = 4'b1111;
    localparam [1:0] WB_ALU = 2'd0, WB_MEM = 2'd1, WB_PC4 = 2'd2, WB_CSR = 2'd3;
    localparam [1:0] PC_SEQ = 2'd0, PC_BR  = 2'd1, PC_JMP = 2'd2, PC_MRET = 2'd3;
    localparam [1:0] SYS_NONE = 2'd0, SYS_ECALL = 2'd1, SYS_EBREAK = 2'd2;

    // Bits that may change without changing the instruction
    localparam [31:0] F_REG = 32'h01FF8F80;   // rs2/shamt, rs1, rd
    localparam [31:0] F_IMM = 32'hFFFF8F80;   // everything except funct3, opcode
    localparam [31:0] F_UJ  = 32'hFFFFFF80;   // everything except opcode
    localparam [31:0] F_FEN = 32'h0FF00000;   // FENCE pred and succ
    localparam [31:0] F_NO  = 32'h00000000;
    localparam [31:0] F_CW  = 32'h000F8F80;   // CSRRW, CSRRWI: rs1/zimm, rd
    localparam [31:0] F_CS  = 32'h000F0F80;   // set, clear: rs1/zimm stays nonzero, rd
    localparam [31:0] F_CR  = 32'h00000F80;   // read only: rd

    reg  [31:0] instr;
    wire [2:0]  imm_sel, load_kind, branch_kind;
    wire [3:0]  alu_op;
    wire [1:0]  result_sel, store_kind, pc_kind, sysop;
    wire        alu_src_a, alu_src_b, reg_write, mem_read, mem_write, illegal;

    wire [1:0]  csr_op;
    wire        csr_imm, mret;
    reg  [1:0]  e_csr_op;     // expected, 0 except for CSR instructions and MRET
    reg         e_csr_imm, e_mret, known;

    integer tests, errors, i, n, seed;
    reg [63:0] name;

    // fence_pred_o and fence_succ_o are unused, so they are not connected
    rv32i_control_unit u_dut (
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
        .sysop_o       (sysop),
        .csr_op_o      (csr_op),
        .csr_imm_o     (csr_imm),
        .mret_o        (mret),
        .illegal_o     (illegal)
    );

    // Compare one signal. Skips the check when the expected value has an x.
    task cmp;
        input [87:0] sig;
        input [3:0]  actual;
        input [3:0]  expected;
        begin
            if ((^expected) !== 1'bx) begin
                tests = tests + 1;
                if (actual !== expected) begin
                    errors = errors + 1;
                    $display("FAIL %0s instr=%h %0s expected=%b actual=%b",
                             name, instr, sig, expected, actual);
                end
            end
        end
    endtask

    // Legal instruction: the base word, then 19 words with random free bits
    task legal;
        input [63:0] nm;
        input [31:0] base;
        input [31:0] free;
        input [2:0]  e_imm;
        input [3:0]  e_alu;
        input        e_a;
        input        e_b;
        input        e_rw;
        input [1:0]  e_wb;
        input        e_mr;
        input        e_mw;
        input [2:0]  e_lk;
        input [1:0]  e_sk;
        input [2:0]  e_bk;
        input [1:0]  e_pc;
        input [1:0]  e_sys;
        begin
            name = nm;
            n = (free == 32'd0) ? 1 : 20;
            for (i = 0; i < n; i = i + 1) begin
                instr = (i == 0) ? base : (base ^ ($random(seed) & free));
                #10;
                cmp("imm_sel",     imm_sel,     e_imm);
                cmp("alu_op",      alu_op,      e_alu);
                cmp("alu_src_a",   alu_src_a,   e_a);
                cmp("alu_src_b",   alu_src_b,   e_b);
                cmp("reg_write",   reg_write,   e_rw);
                cmp("result_sel",  result_sel,  e_wb);
                cmp("mem_read",    mem_read,    e_mr);
                cmp("mem_write",   mem_write,   e_mw);
                cmp("load_kind",   load_kind,   e_lk);
                cmp("store_kind",  store_kind,  e_sk);
                cmp("branch_kind", branch_kind, e_bk);
                cmp("pc_kind",     pc_kind,     e_pc);
                cmp("sysop",       sysop,       e_sys);
                cmp("illegal",     illegal,     1'b0);
                cmp("csr_op",      csr_op,      e_csr_op);
                cmp("csr_imm",     csr_imm,     e_csr_imm);
                cmp("mret",        mret,        e_mret);
            end
        end
    endtask

    // Illegal instruction: must be flagged and must not request a write
    task bad;
        input [31:0] word;
        begin
            name  = "ILLEGAL";
            instr = word;
            #10;
            cmp("illegal",   illegal,   1'b1);
            cmp("reg_write", reg_write, 1'b0);
            cmp("mem_write", mem_write, 1'b0);
            cmp("sysop",     sysop,     SYS_NONE);
            cmp("pc_kind",   pc_kind,   PC_SEQ);
            cmp("csr_op",    csr_op,    2'd0);
            cmp("mret",      mret,      1'b0);
        end
    endtask

    // Legal CSR instruction
    task legal_csr;
        input [63:0] nm;
        input [31:0] base;
        input [31:0] free;
        input [1:0]  op;
        input        im;
        begin
            e_csr_op = op; e_csr_imm = im;
            legal(nm, base, free, 3'bx, 4'bx, 1'bx, 1'bx, 1'b1, WB_CSR, 1'b0, 1'b0, 3'bx, 2'bx, 3'bx, PC_SEQ, SYS_NONE);
            e_csr_op = 2'd0; e_csr_imm = 1'bx;
        end
    endtask

    initial begin
        $dumpfile("tb_rv32i_control_unit.vcd");
        $dumpvars(0, tb_rv32i_control_unit);
        tests = 0; errors = 0; seed = 1; e_csr_op = 0; e_csr_imm = 1'bx; e_mret = 0; instr = 32'h00000013; name = "";

        //    name      base word     free   imm    alu   a     b     rw    wb      mr    mw    load    store  branch  pc      sysop
        // Register ALU (10)
        legal("ADD",    32'h00628233, F_REG, 3'bx,  ADD,  1'b0, 1'b0, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("SUB",    32'h40628233, F_REG, 3'bx,  SUB,  1'b0, 1'b0, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("SLL",    32'h00629233, F_REG, 3'bx,  SLL,  1'b0, 1'b0, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("SLT",    32'h0053A233, F_REG, 3'bx,  SLT,  1'b0, 1'b0, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("SLTU",   32'h0053B233, F_REG, 3'bx,  SLTU, 1'b0, 1'b0, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("XOR",    32'h0062C233, F_REG, 3'bx,  XOR,  1'b0, 1'b0, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("SRL",    32'h0063D233, F_REG, 3'bx,  SRL,  1'b0, 1'b0, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("SRA",    32'h4063D233, F_REG, 3'bx,  SRA,  1'b0, 1'b0, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("OR",     32'h0062E233, F_REG, 3'bx,  OR,   1'b0, 1'b0, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("AND",    32'h0062F233, F_REG, 3'bx,  AND,  1'b0, 1'b0, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        // Immediate ALU (9). Random immediates also test instr[30] = 1.
        legal("ADDI",   32'hFFC28213, F_IMM, IMM_I, ADD,  1'b0, 1'b1, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("SLTI",   32'h0053A213, F_IMM, IMM_I, SLT,  1'b0, 1'b1, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("SLTIU",  32'hFFF2B213, F_IMM, IMM_I, SLTU, 1'b0, 1'b1, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("XORI",   32'hFFF2C213, F_IMM, IMM_I, XOR,  1'b0, 1'b1, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("ORI",    32'h0032E213, F_IMM, IMM_I, OR,   1'b0, 1'b1, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("ANDI",   32'h00F2F213, F_IMM, IMM_I, AND,  1'b0, 1'b1, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("SLLI",   32'h00329213, F_REG, IMM_I, SLL,  1'b0, 1'b1, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("SRLI",   32'h0033D213, F_REG, IMM_I, SRL,  1'b0, 1'b1, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("SRAI",   32'h4033D213, F_REG, IMM_I, SRA,  1'b0, 1'b1, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        // Loads (5)
        legal("LB",     32'h00440203, F_IMM, IMM_I, ADD,  1'b0, 1'b1, 1'b1, WB_MEM, 1'b1, 1'b0, 3'b000, 2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("LH",     32'h00641203, F_IMM, IMM_I, ADD,  1'b0, 1'b1, 1'b1, WB_MEM, 1'b1, 1'b0, 3'b001, 2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("LW",     32'h00442203, F_IMM, IMM_I, ADD,  1'b0, 1'b1, 1'b1, WB_MEM, 1'b1, 1'b0, 3'b010, 2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("LBU",    32'h00444203, F_IMM, IMM_I, ADD,  1'b0, 1'b1, 1'b1, WB_MEM, 1'b1, 1'b0, 3'b100, 2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("LHU",    32'h00645203, F_IMM, IMM_I, ADD,  1'b0, 1'b1, 1'b1, WB_MEM, 1'b1, 1'b0, 3'b101, 2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        // Stores (3)
        legal("SB",     32'h009404A3, F_IMM, IMM_S, ADD,  1'b0, 1'b1, 1'b0, 2'bx,   1'b0, 1'b1, 3'bx,   2'b00, 3'bx,   PC_SEQ, SYS_NONE);
        legal("SH",     32'h00941523, F_IMM, IMM_S, ADD,  1'b0, 1'b1, 1'b0, 2'bx,   1'b0, 1'b1, 3'bx,   2'b01, 3'bx,   PC_SEQ, SYS_NONE);
        legal("SW",     32'h00942423, F_IMM, IMM_S, ADD,  1'b0, 1'b1, 1'b0, 2'bx,   1'b0, 1'b1, 3'bx,   2'b10, 3'bx,   PC_SEQ, SYS_NONE);
        // Branches (6)
        legal("BEQ",    32'h00628863, F_IMM, IMM_B, ADD,  1'b1, 1'b1, 1'b0, 2'bx,   1'b0, 1'b0, 3'bx,   2'bx,  3'b000, PC_BR,  SYS_NONE);
        legal("BNE",    32'hFE629CE3, F_IMM, IMM_B, ADD,  1'b1, 1'b1, 1'b0, 2'bx,   1'b0, 1'b0, 3'bx,   2'bx,  3'b001, PC_BR,  SYS_NONE);
        legal("BLT",    32'h0053C863, F_IMM, IMM_B, ADD,  1'b1, 1'b1, 1'b0, 2'bx,   1'b0, 1'b0, 3'bx,   2'bx,  3'b100, PC_BR,  SYS_NONE);
        legal("BGE",    32'h0053D863, F_IMM, IMM_B, ADD,  1'b1, 1'b1, 1'b0, 2'bx,   1'b0, 1'b0, 3'bx,   2'bx,  3'b101, PC_BR,  SYS_NONE);
        legal("BLTU",   32'h0053E863, F_IMM, IMM_B, ADD,  1'b1, 1'b1, 1'b0, 2'bx,   1'b0, 1'b0, 3'bx,   2'bx,  3'b110, PC_BR,  SYS_NONE);
        legal("BGEU",   32'h0053F863, F_IMM, IMM_B, ADD,  1'b1, 1'b1, 1'b0, 2'bx,   1'b0, 1'b0, 3'bx,   2'bx,  3'b111, PC_BR,  SYS_NONE);
        // Jumps (2) and upper immediate (2)
        legal("JAL",    32'h020000EF, F_UJ,  IMM_J, ADD,  1'b1, 1'b1, 1'b1, WB_PC4, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_JMP, SYS_NONE);
        legal("JALR",   32'h005500E7, F_IMM, IMM_I, ADD,  1'b0, 1'b1, 1'b1, WB_PC4, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_JMP, SYS_NONE);
        legal("LUI",    32'h12345237, F_UJ,  IMM_U, PASS, 1'bx, 1'b1, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("AUIPC",  32'h00001217, F_UJ,  IMM_U, ADD,  1'b1, 1'b1, 1'b1, WB_ALU, 1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        // FENCE and system (3)
        legal("FENCE",  32'h0330000F, F_FEN, 3'bx,  4'bx, 1'bx, 1'bx, 1'b0, 2'bx,   1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_NONE);
        legal("ECALL",  32'h00000073, F_NO,  3'bx,  4'bx, 1'bx, 1'bx, 1'b0, 2'bx,   1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_ECALL);
        legal("EBREAK", 32'h00100073, F_NO,  3'bx,  4'bx, 1'bx, 1'bx, 1'b0, 2'bx,   1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_SEQ, SYS_EBREAK);

        // ---- CSR instructions and MRET ----
        legal_csr("CSRRW",  32'h34029273, F_CW, 2'd1, 1'b0);
        legal_csr("CSRRS",  32'h3402A273, F_CS, 2'd2, 1'b0);
        legal_csr("CSRRC",  32'h3402B273, F_CS, 2'd3, 1'b0);
        legal_csr("CSRRWI", 32'h3402D273, F_CW, 2'd1, 1'b1);
        legal_csr("CSRRSI", 32'h3402E273, F_CS, 2'd2, 1'b1);
        legal_csr("CSRRCI", 32'h3402F273, F_CS, 2'd3, 1'b1);
        legal_csr("CSRRS r",  32'h34102273, F_CR, 2'd0, 1'b0);   // rs1/zimm = 0: no write
        legal_csr("CSRRC r",  32'h34203273, F_CR, 2'd0, 1'b0);   // rs1/zimm = 0: no write
        legal_csr("CSRRSI r", 32'hF1406273, F_CR, 2'd0, 1'b1);   // rs1/zimm = 0: no write
        legal_csr("CSRRCI r", 32'hF1107273, F_CR, 2'd0, 1'b1);   // rs1/zimm = 0: no write
        legal_csr("CSRRW 0",  32'h34001273, F_CR, 2'd1, 1'b0);   // CSRRW always writes
        e_mret = 1'b1;
        legal("MRET",   32'h30200073, F_NO,  3'bx,  4'bx, 1'bx, 1'bx, 1'b0, 2'bx,   1'b0, 1'b0, 3'bx,   2'bx,  3'bx,   PC_MRET, SYS_NONE);
        e_mret = 1'b0;

        // ---- All 4096 CSR addresses: read with CSRRS, write with CSRRW ----
        name = "CSR addr";
        for (i = 0; i < 4096; i = i + 1) begin
            known = (i == 12'h300 || i == 12'h301 || i == 12'h304 || i == 12'h305 ||
                     i == 12'h310 || (i >= 12'h340 && i <= 12'h344) ||
                     (i >= 12'hF11 && i <= 12'hF15));
            instr = {i[11:0], 5'd0, 3'b010, 5'd4, 7'b1110011};
            #10;
            cmp("illegal", illegal, !known);
            cmp("csr_op",  csr_op,  2'd0);
            instr = {i[11:0], 5'd5, 3'b001, 5'd4, 7'b1110011};
            #10;
            cmp("illegal",   illegal,   !(known && i < 12'hC00));
            cmp("reg_write", reg_write, known && i < 12'hC00);
            cmp("csr_op",    csr_op,    (known && i < 12'hC00) ? 2'd1 : 2'd0);
        end

        // ---- Illegal or unsupported instructions ----
        bad(32'h00000000);   // all zeros
        bad(32'hFFFFFFFF);   // all ones
        bad(32'h00628230);   // ADD with instr[1:0] = 00
        bad(32'h02628233);   // MUL (M extension)
        bad(32'h40629233);   // SLL with funct7 = 0100000
        bad(32'h4062F233);   // AND with funct7 = 0100000
        bad(32'h40329213);   // SLLI with funct7 = 0100000
        bad(32'h0233D213);   // SRLI with funct7 = 0000001
        bad(32'h00443203);   // load, funct3 = 011
        bad(32'h00446203);   // load, funct3 = 110
        bad(32'h00447203);   // load, funct3 = 111
        bad(32'h00943423);   // store, funct3 = 011
        bad(32'h00944423);   // store, funct3 = 100
        bad(32'h0062A863);   // branch, funct3 = 010
        bad(32'h0062B863);   // branch, funct3 = 011
        bad(32'h005510E7);   // JALR, funct3 = 001
        bad(32'h0000100F);   // FENCE.I (Zifencei)
        bad(32'hF1429073);   // CSRRW mhartid: read only
        bad(32'hF142A073);   // CSRRS mhartid, x5: read only
        bad(32'hF140E073);   // CSRRSI mhartid, 1: read only
        bad(32'h7C029073);   // CSRRW, unknown CSR
        bad(32'h30004073);   // SYSTEM, funct3 = 100
        bad(32'h302000F3);   // MRET with rd = 1
        bad(32'h30208073);   // MRET with rs1 = 1
        bad(32'h10200073);   // SRET
        bad(32'h10500073);   // WFI

        $display("%0d checks, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
