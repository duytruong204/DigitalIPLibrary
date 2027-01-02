`timescale 1ns/1ps
// Self-checking testbench for rv32i_core, the whole CPU (Verilog-2001)
// Simulation only: do not add this file to the Quartus project.
//
// Uses only the ports of rv32i_core. The memories are inside this file.
// Each test: reset, set x1-x10, run ONE instruction at 0x100, then store
// x0-x10 to memory and compare every register and data word.
module tb_rv32i_core;

    localparam [31:0] RESET_PC    = 32'h000000D4;  // setup code, ends at 0x100
    localparam [31:0] TEST_PC     = 32'h00000100;
    localparam [31:0] VECTOR      = 32'h00000080;  // trap handler address
    localparam [31:0] ECALL       = 32'h00000073;
    localparam [31:0] CAUSE_ECALL = 32'd11;        // machine mode; 8 = user mode

    reg         clk, rst_n, fault_on;
    wire [31:0] imem_addr, dmem_addr, dmem_wdata, trap_cause, trap_pc, mepc, mcause;
    wire        dmem_en, trap_req, trapped;
    wire [3:0]  dmem_we;
    reg  [31:0] instr, rdata, pc;
    wire        dmem_fault;

    reg [31:0] imem [0:1023];
    reg [31:0] dmem [0:1023];     // address 0x1000 is word 0
    reg [31:0] ereg [0:10];       // expected x0 to x10
    reg [31:0] emem [0:3];        // expected words 0x1000 to 0x100C

    integer tests, errors, err0, i, n;
    reg [127:0] name;

    rv32i_core #(.RESET_PC(RESET_PC), .TRAP_VECTOR(VECTOR)) u_dut (
        .clk_i         (clk),
        .rst_n_i       (rst_n),
        .imem_addr_o   (imem_addr),
        .imem_rdata_i  (instr),
        .dmem_en_o     (dmem_en),
        .dmem_we_o     (dmem_we),
        .dmem_addr_o   (dmem_addr),
        .dmem_wdata_o  (dmem_wdata),
        .dmem_rdata_i  (rdata),
        .dmem_fault_i  (dmem_fault),
        .trap_req_o    (trap_req),
        .trap_cause_o  (trap_cause),
        .trap_pc_o     (trap_pc),
        .trapped_o     (trapped),
        .mepc_o        (mepc),
        .mcause_o      (mcause)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Instruction memory: reads on the rising edge. pc = address of instr.
    always @(posedge clk) begin
        instr <= imem[imem_addr[11:2]];
        pc    <= imem_addr;
    end

    // Data memory: reads or writes on the falling edge
    always @(negedge clk) begin
        if (dmem_en === 1'b1 && !dmem_fault) begin
            rdata <= dmem[dmem_addr[11:2]];
            if (dmem_we[0]) dmem[dmem_addr[11:2]][7:0]   <= dmem_wdata[7:0];
            if (dmem_we[1]) dmem[dmem_addr[11:2]][15:8]  <= dmem_wdata[15:8];
            if (dmem_we[2]) dmem[dmem_addr[11:2]][23:16] <= dmem_wdata[23:16];
            if (dmem_we[3]) dmem[dmem_addr[11:2]][31:24] <= dmem_wdata[31:24];
        end
    end

    // Memory error, only while the tested instruction is running
    assign dmem_fault = fault_on && (pc == TEST_PC);

    task cmp;
        input [159:0] sig;
        input [31:0]  actual;
        input [31:0]  expected;
        begin
            tests = tests + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL %0s: %0s expected=%h actual=%h | t=%0t pc=%h instr=%h",
                         name, sig, expected, actual, $time, pc, instr);
            end
        end
    endtask

    // Go to the middle of the low half of the cycle, when all is settled
    task settle;
        begin
            @(negedge clk);
            #1;
        end
    endtask

    // sw xN, 64+4N(x8) for x0 to x10, then ecall
    task put_epilogue;
        input [31:0] at;
        integer r;
        reg [11:0] imm;
        reg [4:0]  rn;
        begin
            for (r = 0; r < 11; r = r + 1) begin
                imm = 64 + 4 * r;
                rn  = r;
                imem[at[11:2] + r] = {imm[11:5], rn, 5'd8, 3'b010, imm[4:0], 7'b0100011};
            end
            imem[at[11:2] + 11] = ECALL;
        end
    endtask

    // Starting state from the spec. x1 to x4 get marker values.
    task prepare;
        input [127:0] nm;
        input [31:0]  word;
        begin
            name = nm;
            err0 = errors;
            fault_on = 1'b0;
            for (i = 0; i < 1024; i = i + 1) begin
                imem[i] = ECALL;
                dmem[i] = 32'hDEADDEAD;
            end
            imem[53] = 32'h01100093;  ereg[1]  = 32'h00000011; // addi x1, x0, 0x11
            imem[54] = 32'h02200113;  ereg[2]  = 32'h00000022; // addi x2, x0, 0x22
            imem[55] = 32'h03300193;  ereg[3]  = 32'h00000033; // addi x3, x0, 0x33
            imem[56] = 32'h04400213;  ereg[4]  = 32'h00000044; // addi x4, x0, 0x44
            imem[57] = 32'h01400293;  ereg[5]  = 32'h00000014; // addi x5, x0, 20
            imem[58] = 32'h00300313;  ereg[6]  = 32'h00000003; // addi x6, x0, 3
            imem[59] = 32'hFF800393;  ereg[7]  = 32'hFFFFFFF8; // addi x7, x0, -8
            imem[60] = 32'h00001437;  ereg[8]  = 32'h00001000; // lui  x8, 0x1
            imem[61] = 32'h112234B7;                           // lui  x9, 0x11223
            imem[62] = 32'h34448493;  ereg[9]  = 32'h11223344; // addi x9, x9, 0x344
            imem[63] = 32'h20000513;  ereg[10] = 32'h00000200; // addi x10, x0, 0x200
            imem[64] = word;          ereg[0]  = 32'h00000000;
            dmem[0] = 32'h01020304;   emem[0]  = 32'h01020304;
            dmem[1] = 32'h80F17FA5;   emem[1]  = 32'h80F17FA5;
            dmem[2] = 32'hCAFEF00D;   emem[2]  = 32'hCAFEF00D;
            dmem[3] = 32'h55667788;   emem[3]  = 32'h55667788;
        end
    endtask

    // Reset, then run the setup code until the instruction at 0x100
    task start;
        begin
            rst_n = 1'b0;
            settle;
            settle;
            cmp("dmem_we in reset", dmem_we, 0);
            cmp("reset address", imem_addr, RESET_PC);
            cmp("trapped in reset", trapped, 0);
            @(posedge clk);
            #1;
            rst_n = 1'b1;
            settle;
            for (n = 0; n < 20 && pc !== TEST_PC; n = n + 1)
                settle;
            cmp("setup: reached 0x100", pc, TEST_PC);
        end
    endtask

    // Run the epilogue to its ecall, then compare all registers and memory
    task finish_case;
        begin
            settle;
            for (n = 0; n < 20 && trap_req !== 1'b1; n = n + 1)
                settle;
            cmp("final trap_req", trap_req, 1);
            cmp("x0",  dmem[16], ereg[0]);
            cmp("x1",  dmem[17], ereg[1]);
            cmp("x2",  dmem[18], ereg[2]);
            cmp("x3",  dmem[19], ereg[3]);
            cmp("x4",  dmem[20], ereg[4]);
            cmp("x5",  dmem[21], ereg[5]);
            cmp("x6",  dmem[22], ereg[6]);
            cmp("x7",  dmem[23], ereg[7]);
            cmp("x8",  dmem[24], ereg[8]);
            cmp("x9",  dmem[25], ereg[9]);
            cmp("x10", dmem[26], ereg[10]);
            cmp("mem 0x1000", dmem[0], emem[0]);
            cmp("mem 0x1004", dmem[1], emem[1]);
            cmp("mem 0x1008", dmem[2], emem[2]);
            cmp("mem 0x100C", dmem[3], emem[3]);
            if (errors == err0) $display("ok   %0s", name);
        end
    endtask

    // Call after prepare. The instruction at 0x100 must not trap.
    task run_ok;
        input [31:0] e_next;
        input [3:0]  e_we;
        begin
            start;
            if (pc === TEST_PC) begin
                cmp("trap_req", trap_req, 0);
                cmp("next PC",  imem_addr, e_next);
                cmp("dmem_we",  dmem_we, e_we);
                if (imem_addr === e_next) begin
                    put_epilogue(e_next);
                    finish_case;
                end
            end
        end
    endtask

    // Call after prepare. The instruction at 0x100 must trap, jump to VECTOR
    // on the next clock, and change no register or memory.
    task run_trap;
        input [31:0] e_cause;
        input        fault;
        begin
            fault_on = fault;
            start;
            if (pc === TEST_PC) begin
                cmp("trap_req",   trap_req,   1);
                cmp("trap_cause", trap_cause, e_cause);
                cmp("trap_pc",    trap_pc,    TEST_PC);
                cmp("next PC = vector", imem_addr, VECTOR);
                if (!fault) cmp("dmem_we", dmem_we, 0);
                put_epilogue(VECTOR);
                settle;
                cmp("trap_req after trap", trap_req, 0);
                cmp("mepc",    mepc,    TEST_PC);
                cmp("mcause",  mcause,  e_cause);
                cmp("trapped", trapped, 1);
                finish_case;
            end
        end
    endtask

    // Call after prepare and after loading a program at 0x100. Runs it until
    // the PC reaches e_end, where x0 to x10 are stored and compared.
    task run_seq;
        input [31:0] e_end;
        begin
            put_epilogue(e_end);
            start;
            for (n = 0; n < 100 && pc !== e_end; n = n + 1)
                settle;
            cmp("reached the end", pc, e_end);
            if (pc === e_end) finish_case;
        end
    endtask

    // Instruction that writes one register
    task t_reg;
        input [127:0] nm;
        input [31:0]  word;
        input [31:0]  e_next;
        input [3:0]   rd;
        input [31:0]  value;
        begin
            prepare(nm, word);
            ereg[rd] = value;
            run_ok(e_next, 4'b0000);
        end
    endtask

    // Store to the word at 0x1008
    task t_store;
        input [127:0] nm;
        input [31:0]  word;
        input [3:0]   we;
        input [31:0]  value;
        begin
            prepare(nm, word);
            emem[2] = value;
            run_ok(32'h00000104, we);
        end
    endtask

    // Instruction that changes only the PC
    task t_pc;
        input [127:0] nm;
        input [31:0]  word;
        input [31:0]  e_next;
        begin
            prepare(nm, word);
            run_ok(e_next, 4'b0000);
        end
    endtask

    task t_trap;
        input [127:0] nm;
        input [31:0]  word;
        input [31:0]  cause;
        input         fault;
        begin
            prepare(nm, word);
            run_trap(cause, fault);
        end
    endtask

    initial begin
        $dumpfile("tb_rv32i_core.vcd");
        $dumpvars(0, tb_rv32i_core);
        tests = 0; errors = 0; rst_n = 0; fault_on = 0;

        // ================= 1. All 40 instructions =================
        //     name      word          next PC       rd     value
        t_reg("ADD",    32'h00628233, 32'h00000104, 4'd4, 32'h00000017);
        t_reg("SUB",    32'h40628233, 32'h00000104, 4'd4, 32'h00000011);
        t_reg("SLL",    32'h00629233, 32'h00000104, 4'd4, 32'h000000A0);
        t_reg("SLT",    32'h0053A233, 32'h00000104, 4'd4, 32'h00000001);
        t_reg("SLTU",   32'h0053B233, 32'h00000104, 4'd4, 32'h00000000);
        t_reg("XOR",    32'h0062C233, 32'h00000104, 4'd4, 32'h00000017);
        t_reg("SRL",    32'h0063D233, 32'h00000104, 4'd4, 32'h1FFFFFFF);
        t_reg("SRA",    32'h4063D233, 32'h00000104, 4'd4, 32'hFFFFFFFF);
        t_reg("OR",     32'h0062E233, 32'h00000104, 4'd4, 32'h00000017);
        t_reg("AND",    32'h0062F233, 32'h00000104, 4'd4, 32'h00000000);
        t_reg("ADDI",   32'hFFC28213, 32'h00000104, 4'd4, 32'h00000010);
        t_reg("SLTI",   32'h0053A213, 32'h00000104, 4'd4, 32'h00000001);
        t_reg("SLTIU",  32'hFFF2B213, 32'h00000104, 4'd4, 32'h00000001);
        t_reg("XORI",   32'hFFF2C213, 32'h00000104, 4'd4, 32'hFFFFFFEB);
        t_reg("ORI",    32'h0032E213, 32'h00000104, 4'd4, 32'h00000017);
        t_reg("ANDI",   32'h00F2F213, 32'h00000104, 4'd4, 32'h00000004);
        t_reg("SLLI",   32'h00329213, 32'h00000104, 4'd4, 32'h000000A0);
        t_reg("SRLI",   32'h0033D213, 32'h00000104, 4'd4, 32'h1FFFFFFF);
        t_reg("SRAI",   32'h4033D213, 32'h00000104, 4'd4, 32'hFFFFFFFF);
        t_reg("LB",     32'h00440203, 32'h00000104, 4'd4, 32'hFFFFFFA5);
        t_reg("LH",     32'h00641203, 32'h00000104, 4'd4, 32'hFFFF80F1);
        t_reg("LW",     32'h00442203, 32'h00000104, 4'd4, 32'h80F17FA5);
        t_reg("LBU",    32'h00444203, 32'h00000104, 4'd4, 32'h000000A5);
        t_reg("LHU",    32'h00645203, 32'h00000104, 4'd4, 32'h000080F1);
        t_store("SB",   32'h009404A3, 4'b0010, 32'hCAFE440D);
        t_store("SH",   32'h00941523, 4'b1100, 32'h3344F00D);
        t_store("SW",   32'h00942423, 4'b1111, 32'h11223344);
        t_pc("BEQ",     32'h00628863, 32'h00000104);
        t_pc("BNE",     32'hFE629CE3, 32'h000000F8);
        t_pc("BLT",     32'h0053C863, 32'h00000110);
        t_pc("BGE",     32'h0053D863, 32'h00000104);
        t_pc("BLTU",    32'h0053E863, 32'h00000104);
        t_pc("BGEU",    32'h0053F863, 32'h00000110);
        t_reg("JAL",    32'h020000EF, 32'h00000120, 4'd1, 32'h00000104);
        t_reg("JALR",   32'h005500E7, 32'h00000204, 4'd1, 32'h00000104);
        t_reg("LUI",    32'h12345237, 32'h00000104, 4'd4, 32'h12345000);
        t_reg("AUIPC",  32'h00001217, 32'h00000104, 4'd4, 32'h00001100);
        t_pc("FENCE",   32'h0330000F, 32'h00000104);
        t_trap("ECALL", 32'h00000073, CAUSE_ECALL, 1'b0);
        t_trap("EBREAK", 32'h00100073, 32'd3, 1'b0);

        // ================= 2. Special cases =================
        t_pc("write to x0",    32'h00128013, 32'h00000104); // addi x0, x5, 1
        t_pc("BEQ+18 not taken", 32'h00628963, 32'h00000104); // no fault
        t_trap("LW misaligned",  32'h00642203, 32'd4, 1'b0); // lw  x4, 6(x8)
        t_trap("LH misaligned",  32'h00541203, 32'd4, 1'b0); // lh  x4, 5(x8)
        t_trap("SW misaligned",  32'h00942323, 32'd6, 1'b0); // sw  x9, 6(x8)
        t_trap("SH misaligned",  32'h009414A3, 32'd6, 1'b0); // sh  x9, 9(x8)
        t_trap("JALR misaligned", 32'h006500E7, 32'd0, 1'b0); // jalr x1, 6(x10)
        t_trap("JAL misaligned", 32'h022000EF, 32'd0, 1'b0); // jal x1, 34
        t_trap("BNE misaligned", 32'h00629963, 32'd0, 1'b0); // bne x5, x6, 18
        t_trap("illegal 0",      32'h00000000, 32'd2, 1'b0);
        t_trap("illegal F",      32'hFFFFFFFF, 32'd2, 1'b0);
        t_trap("illegal MUL",    32'h02628233, 32'd2, 1'b0);
        t_trap("LW mem fault",   32'h00442203, 32'd5, 1'b1);
        t_trap("SW mem fault",   32'h00942423, 32'd7, 1'b1);

        // A store at the reset address must not write during reset
        prepare("store in reset", ECALL);
        imem[53] = 32'h00942423;          // sw x9, 8(x8), registers still set
        rst_n = 1'b0;
        for (n = 0; n < 4; n = n + 1) begin
            settle;
            cmp("dmem_we", dmem_we, 0);
        end
        cmp("mem 0x1008", dmem[2], 32'hCAFEF00D);
        if (errors == err0) $display("ok   %0s", name);

        // ================= 3. CSRs, trap and return =================
        t_trap("CSR unknown",    32'h7C029273, 32'd2, 1'b0); // csrrw x4, 0x7C0, x5
        t_trap("CSR read only",  32'hF1429273, 32'd2, 1'b0); // csrrw x4, mhartid, x5

        prepare("CSR operations", 32'h34029273);
        imem[64] = 32'h34029273;  // 0x100 csrrw  x4, mscratch, x5
        imem[65] = 32'h340320F3;  // 0x104 csrrs  x1, mscratch, x6
        imem[66] = 32'h3402B173;  // 0x108 csrrc  x2, mscratch, x5
        imem[67] = 32'h340FD1F3;  // 0x10C csrrwi x3, mscratch, 31
        imem[68] = 32'h3402F373;  // 0x110 csrrci x6, mscratch, 5
        imem[69] = 32'h3400E3F3;  // 0x114 csrrsi x7, mscratch, 1
        imem[70] = 32'h34002573;  // 0x118 csrrs  x10, mscratch, x0
        ereg[4] = 32'h00000000;
        ereg[1] = 32'h00000014;
        ereg[2] = 32'h00000017;
        ereg[3] = 32'h00000003;
        ereg[6] = 32'h0000001F;
        ereg[7] = 32'h0000001A;
        ereg[10] = 32'h0000001B;
        run_seq(32'h0000011C);

        prepare("trap and return", 32'h00900193);
        imem[64] = 32'h00900193;  // 0x100 addi x3, x0, 9
        imem[65] = 32'h05500F93;  // 0x104 addi x31, x0, 0x55
        imem[66] = 32'h00000073;  // 0x108 ecall
        imem[67] = 32'h00700113;  // 0x10C addi x2, x0, 7
        imem[68] = 32'h00202183;  // 0x110 lw x3, 2(x0): trap, x3 stays 9
        imem[69] = 32'h00000000;  // 0x114 illegal word
        imem[70] = 32'h000F8233;  // 0x118 add x4, x31, x0
        imem[71] = 32'h341020F3;  // 0x11C csrrs x1, mepc, x0
        imem[32] = 32'h340F9073;  // 0x080 csrrw x0, mscratch, x31
        imem[33] = 32'h34202FF3;  // 0x084 csrrs x31, mcause, x0
        imem[34] = 32'h01F02023;  // 0x088 sw x31, 0(x0)
        imem[35] = 32'h34102FF3;  // 0x08C csrrs x31, mepc, x0
        imem[36] = 32'h004F8F93;  // 0x090 addi x31, x31, 4
        imem[37] = 32'h341F9073;  // 0x094 csrrw x0, mepc, x31
        imem[38] = 32'h34002FF3;  // 0x098 csrrs x31, mscratch, x0
        imem[39] = 32'h30200073;  // 0x09C mret
        ereg[3] = 32'h00000009;
        ereg[2] = 32'h00000007;
        ereg[4] = 32'h00000055;
        ereg[1] = 32'h00000118;
        emem[0] = 32'd2;                   // last cause
        run_seq(32'h00000120);

        prepare("new mtvec", 32'h30000093);
        imem[64] = 32'h30000093;  // 0x100 addi x1, x0, 0x300
        imem[65] = 32'h30509273;  // 0x104 csrrw x4, mtvec, x1
        imem[66] = 32'h00000073;  // 0x108 ecall: must go to 0x300
        ereg[1] = 32'h00000300;
        ereg[4] = 32'h00000080;
        run_seq(32'h00000300);

        prepare("mstatus", 32'h30046173);
        imem[64] = 32'h30046173;  // 0x100 csrrsi x2, mstatus, 8
        imem[65] = 32'h00000073;  // 0x104 ecall
        imem[66] = 32'h300020F3;  // 0x108 csrrs x1, mstatus, x0
        imem[32] = 32'h30002273;  // 0x080 csrrs x4, mstatus, x0
        imem[33] = 32'h341021F3;  // 0x084 csrrs x3, mepc, x0
        imem[34] = 32'h00418193;  // 0x088 addi x3, x3, 4
        imem[35] = 32'h34119073;  // 0x08C csrrw x0, mepc, x3
        imem[36] = 32'h30200073;  // 0x090 mret
        ereg[2] = 32'h00001800;
        ereg[4] = 32'h00001880;
        ereg[3] = 32'h00000108;
        ereg[1] = 32'h00001888;
        run_seq(32'h0000010C);

        prepare("mret only", 32'h18000093);
        imem[64] = 32'h18000093;  // 0x100 addi x1, x0, 0x180
        imem[65] = 32'h34109073;  // 0x104 csrrw x0, mepc, x1
        imem[66] = 32'h30200073;  // 0x108 mret: next PC 0x180
        ereg[1] = 32'h00000180;
        run_seq(32'h00000180);

        prepare("mhartid, misa", 32'hF1402273);
        imem[64] = 32'hF1402273;  // 0x100 csrrs x4, mhartid, x0
        imem[65] = 32'h301020F3;  // 0x104 csrrs x1, misa, x0
        imem[66] = 32'h34029073;  // 0x108 csrrw x0, mscratch, x5
        imem[67] = 32'hF1429173;  // 0x10C csrrw x2, mhartid, x5: trap
        ereg[4] = 32'h00000000;
        ereg[1] = 32'h40000100;
        run_seq(32'h00000080);

        // ================= 4. Program: loop, memory, function call =================
        prepare("program", 32'h00000093);  // 0x100 addi x1, x0, 0
        imem[65] = 32'h00A00113;           // 0x104 addi x2, x0, 10
        imem[66] = 32'h002080B3;           // 0x108 loop: add x1, x1, x2
        imem[67] = 32'hFFF10113;           // 0x10C addi x2, x2, -1
        imem[68] = 32'hFE011CE3;           // 0x110 bne x2, x0, loop
        imem[69] = 32'h000011B7;           // 0x114 lui x3, 0x1
        imem[70] = 32'h0011A023;           // 0x118 sw x1, 0(x3)
        imem[71] = 32'h0001A203;           // 0x11C lw x4, 0(x3)
        imem[72] = 32'h00C002EF;           // 0x120 jal x5, func
        imem[73] = 32'h0061A223;           // 0x124 sw x6, 4(x3)
        imem[74] = 32'h00000073;           // 0x128 ecall
        imem[75] = 32'h00120313;           // 0x12C func: addi x6, x4, 1
        imem[76] = 32'h00028067;           // 0x130 jalr x0, 0(x5)
        ereg[1] = 32'd55;  ereg[2] = 32'd0;          ereg[3] = 32'h00001000;
        ereg[4] = 32'd55;  ereg[5] = 32'h00000124;   ereg[6] = 32'd56;
        emem[0] = 32'd55;  emem[1] = 32'd56;
        start;
        for (i = 0; i < 100 && trap_req !== 1'b1; i = i + 1)
            settle;
        cmp("instructions", i, 39);        // one per clock
        cmp("trap_req",   trap_req,   1);
        cmp("trap_cause", trap_cause, CAUSE_ECALL);
        cmp("trap_pc",    trap_pc,    32'h00000128);
        put_epilogue(VECTOR);
        finish_case;

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
