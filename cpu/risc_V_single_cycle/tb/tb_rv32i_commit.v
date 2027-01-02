`timescale 1ns/1ps
// Self-checking testbench for rv32i_commit (Verilog-2001)
// Simulation only: do not add this file to the Quartus project.
module tb_rv32i_commit;

    localparam [1:0]  SYS_NONE = 2'd0, SYS_ECALL = 2'd1, SYS_EBREAK = 2'd2;
    localparam [31:0] CAUSE_ECALL = 32'd11;   // machine mode; 8 = user mode

    reg         rst_n, reg_write, illegal, target_mis, misaligned;
    reg         lsu_en, mem_write, dmem_fault, trap_take;
    reg  [1:0]  sysop;
    reg  [3:0]  lsu_we;
    reg  [31:0] pc;
    wire        pc_en, rf_we, dmem_en, trap_req;
    wire [3:0]  dmem_we;
    wire [31:0] trap_cause, trap_pc;

    integer tests, errors, seed, i;

    rv32i_commit u_dut (
        .rst_n_i             (rst_n),
        .pc_i                (pc),
        .reg_write_i         (reg_write),
        .illegal_i           (illegal),
        .sysop_i             (sysop),
        .target_misaligned_i (target_mis),
        .misaligned_i        (misaligned),
        .lsu_en_i            (lsu_en),
        .lsu_we_i            (lsu_we),
        .mem_write_i         (mem_write),
        .dmem_fault_i        (dmem_fault),
        .trap_take_i         (trap_take),
        .pc_en_o             (pc_en),
        .rf_we_o             (rf_we),
        .dmem_en_o           (dmem_en),
        .dmem_we_o           (dmem_we),
        .trap_req_o          (trap_req),
        .trap_cause_o        (trap_cause),
        .trap_pc_o           (trap_pc)
    );

    // Compare one signal. !== also catches X and Z.
    task cmp;
        input [159:0] sig;
        input [31:0]  actual;
        input [31:0]  expected;
        begin
            tests = tests + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL t=%0t %0s expected=%h actual=%h | rst_n=%b reg_write=%b ill=%b sysop=%0d tgt_mis=%b mis=%b lsu_en=%b lsu_we=%b mem_write=%b fault=%b take=%b",
                         $time, sig, expected, actual,
                         rst_n, reg_write, illegal, sysop, target_mis, misaligned,
                         lsu_en, lsu_we, mem_write, dmem_fault, trap_take);
            end
        end
    endtask

    // No fault, no request
    task clear;
        begin
            rst_n = 1'b1; reg_write = 1'b0; illegal = 1'b0; sysop = SYS_NONE;
            target_mis = 1'b0; misaligned = 1'b0; lsu_en = 1'b0;
            lsu_we = 4'b0000; mem_write = 1'b0; dmem_fault = 1'b0;
            trap_take = 1'b0;
            pc = $random(seed); pc = {pc[31:2], 2'b00};
        end
    endtask

    // Everything passes through when there is no fault
    task normal;
        begin
            #10;
            cmp("trap_req", trap_req, 0);
            cmp("pc_en",    pc_en,    1);
            cmp("rf_we",    rf_we,    reg_write);
            cmp("dmem_en",  dmem_en,  lsu_en);
            cmp("dmem_we",  dmem_we,  lsu_we);
        end
    endtask

    // The fault inputs are already set. Try it waiting, then accepted.
    task trapped;
        input [31:0] cause;
        integer t;
        begin
            for (t = 0; t < 2; t = t + 1) begin
                trap_take = t;
                #10;
                cmp("trap_req",   trap_req,   1);
                cmp("trap_cause", trap_cause, cause);
                cmp("trap_pc",    trap_pc,    pc);
                cmp("pc_en",      pc_en,      t);
                cmp("rf_we",      rf_we,      0);
                // dmem_fault comes from the memory itself, so the request
                // may stay on. Every other fault must block the write.
                if (!dmem_fault) cmp("dmem_we", dmem_we, 0);
                if (misaligned)  cmp("dmem_en", dmem_en, 0);
            end
        end
    endtask

    initial begin
        $dumpfile("tb_rv32i_commit.vcd");
        $dumpvars(0, tb_rv32i_commit);
        tests = 0; errors = 0; seed = 1;
        clear;

        // ---- Normal instructions ----
        clear; reg_write = 1;                                       normal; // ALU
        clear; reg_write = 1; lsu_en = 1;                           normal; // load
        clear; lsu_en = 1; lsu_we = 4'b1111; mem_write = 1;         normal; // SW
        clear; lsu_en = 1; lsu_we = 4'b0010; mem_write = 1;         normal; // SB
        clear;                                                      normal; // branch
        for (i = 1; i < 16; i = i + 1) begin
            clear; lsu_en = 1; lsu_we = i; mem_write = 1;           normal;
        end

        // ---- One fault at a time (repeated with new PC values) ----
        // Combined faults are not tested: the spec gives no priority.
        for (i = 0; i < 20; i = i + 1) begin
            clear; target_mis = 1;                                  trapped(32'd0);
            clear; target_mis = 1; reg_write = 1;                   trapped(32'd0); // JAL, JALR
            clear; illegal = 1;                                     trapped(32'd2);
            clear; illegal = 1; reg_write = 1;                      trapped(32'd2);
            clear; illegal = 1; lsu_en = 1; lsu_we = 4'b1111;
                   mem_write = 1;                                   trapped(32'd2);
            clear; sysop = SYS_EBREAK;                              trapped(32'd3);
            clear; misaligned = 1; lsu_en = 1; reg_write = 1;       trapped(32'd4);
            clear; dmem_fault = 1; lsu_en = 1; reg_write = 1;       trapped(32'd5);
            clear; misaligned = 1; lsu_en = 1; lsu_we = 4'b1111;
                   mem_write = 1;                                   trapped(32'd6);
            clear; dmem_fault = 1; lsu_en = 1; lsu_we = 4'b1111;
                   mem_write = 1;                                   trapped(32'd7);
            clear; sysop = SYS_ECALL;                               trapped(CAUSE_ECALL);
        end

        // ---- Reset blocks register and memory writes ----
        clear; rst_n = 0; reg_write = 1;
        #10;
        cmp("rf_we in reset", rf_we, 0);
        clear; rst_n = 0; lsu_en = 1; lsu_we = 4'b1111; mem_write = 1;
        #10;
        cmp("dmem_we in reset", dmem_we, 0);

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
