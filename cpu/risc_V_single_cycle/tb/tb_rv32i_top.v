`timescale 1ns/1ps
// Self-checking testbench for rv32i_top (Verilog-2001)
// Simulation only: do not add this file to the Quartus project.
//
// Runs the program in sw/imem.hex and follows it one instruction at a time,
// through three traps, the handler at 0x80 and the returns with MRET.
// It watches the ports of rv32i_core inside the top module.
// If your core instance is not called u_core, change this line:
`define CORE u_dut.u_core

module tb_rv32i_top;

    reg  clk, rst_n;
    wire trap_req;
    wire [31:0] trap_cause, trap_pc;

    integer tests, errors, err0, run, n, loops, stores, traps, count;
    reg [31:0] pc, e_next, e_word, e_cause, e_ret;
    reg        stop;

    rv32i_top u_dut (
        .clk_i        (clk),
        .rst_n_i      (rst_n),
        .trap_req_o   (trap_req),
        .trap_cause_o (trap_cause),
        .trap_pc_o    (trap_pc)
    );

    initial clk = 1'b0;
    always #10 clk = ~clk;        // 50 MHz

    task cmp;
        input [159:0] sig;
        input [31:0]  actual;
        input [31:0]  expected;
        begin
            tests = tests + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL run %0d: %0s expected=%h actual=%h | t=%0t pc=%h instr=%h",
                         run, sig, expected, actual, $time, pc, `CORE.imem_rdata_i);
            end
        end
    endtask

    task settle;
        begin
            @(negedge `CORE.clk_i);
            #1;
        end
    endtask

    // Program in imem.hex
    function [31:0] program_word;
        input [31:0] a;
        begin
            case (a)
                32'h000: program_word = 32'h1000006F; // start: jal x0, 0x100
                32'h080: program_word = 32'h340F9073; // csrrw x0, mscratch, x31
                32'h084: program_word = 32'h34202FF3; // csrrs x31, mcause, x0
                32'h088: program_word = 32'h01F02023; // sw x31, 0(x0)
                32'h08c: program_word = 32'h34102FF3; // csrrs x31, mepc, x0
                32'h090: program_word = 32'h004F8F93; // addi x31, x31, 4
                32'h094: program_word = 32'h341F9073; // csrrw x0, mepc, x31
                32'h098: program_word = 32'h34002FF3; // csrrs x31, mscratch, x0
                32'h09c: program_word = 32'h30200073; // mret
                32'h100: program_word = 32'h00000093; // addi x1, x0, 0
                32'h104: program_word = 32'h00A00113; // addi x2, x0, 10
                32'h108: program_word = 32'h002080B3; // loop: add x1, x1, x2
                32'h10c: program_word = 32'hFFF10113; // addi x2, x2, -1
                32'h110: program_word = 32'hFE011CE3; // bne x2, x0, loop
                32'h114: program_word = 32'h000011B7; // lui x3, 0x1
                32'h118: program_word = 32'h0011A023; // sw x1, 0(x3)
                32'h11c: program_word = 32'h0001A203; // lw x4, 0(x3)
                32'h120: program_word = 32'h01C002EF; // jal x5, func
                32'h124: program_word = 32'h0061A223; // sw x6, 4(x3)
                32'h128: program_word = 32'h00000073; // ecall (trap, cause 11)
                32'h12c: program_word = 32'h00202383; // lw x7, 2(x0) (trap, cause 4)
                32'h130: program_word = 32'h00000000; // illegal word (trap, cause 2)
                32'h134: program_word = 32'h00002383; // lw x7, 0(x0) (reads the last cause, 2)
                32'h138: program_word = 32'h0000006F; // end: jal x0, 0 (loop here)
                32'h13c: program_word = 32'h00120313; // func: addi x6, x4, 1
                32'h140: program_word = 32'h00028067; // jalr x0, 0(x5)
                default: program_word = 32'h00000013; // nop
            endcase
        end
    endfunction

    task check_store;
        input [31:0] addr;
        input [31:0] data;
        begin
            stores = stores + 1;
            cmp("dmem_en",    `CORE.dmem_en_o,    1);
            cmp("dmem_we",    `CORE.dmem_we_o,    4'b1111);
            cmp("dmem_addr",  `CORE.dmem_addr_o,  addr);
            cmp("dmem_wdata", `CORE.dmem_wdata_o, data);
        end
    endtask

    task run_program;
        begin
            err0 = errors;
            // ---- Reset ----
            pc = 32'd0;
            @(posedge clk);
            #1;
            rst_n = 1'b0;
            for (n = 0; n < 5; n = n + 1) settle;
            cmp("core reset active", `CORE.rst_n_i,   0);
            cmp("dmem_we in reset",  `CORE.dmem_we_o, 0);
            cmp("trap_req_o in reset", trap_req, 0);
            pc = `CORE.imem_addr_o;
            @(posedge clk);
            #1;
            rst_n = 1'b1;

            // ---- Wait for the core to leave reset (synchronizer, PLL) ----
            settle;
            for (n = 0; n < 1000 && `CORE.rst_n_i !== 1'b1; n = n + 1)
                settle;
            cmp("core left reset", `CORE.rst_n_i, 1);

            // ---- Follow the program ----
            stop = 1'b0; loops = 0; stores = 0; traps = 0; count = 0;
            e_cause = 32'd0; e_ret = 32'd0;
            for (n = 0; n < 300 && !stop; n = n + 1) begin
                e_word = program_word(pc);
                e_next = pc + 32'd4;
                case (pc)
                    32'h000: e_next = 32'h100;
                    32'h110: begin
                        loops = loops + 1;
                        if (loops < 10) e_next = 32'h108;
                    end
                    32'h120: e_next = 32'h13C;       // call func
                    32'h140: e_next = 32'h124;       // return from func
                    32'h128, 32'h12C, 32'h130: e_next = 32'h080;   // trap
                    32'h09C: e_next = e_ret;         // mret
                    32'h138: e_next = 32'h138;       // end
                    default: ;
                endcase

                err0 = errors;
                cmp("instruction", `CORE.imem_rdata_i, e_word);
                if (errors != err0)
                    $display("     Is sw/imem.hex the new version? Check IMEM_INIT_FILE.");
                cmp("next PC",        `CORE.imem_addr_o, e_next);
                cmp("core trap_req",  `CORE.trap_req_o,
                    (pc == 32'h128 || pc == 32'h12C || pc == 32'h130));
                cmp("trap_req_o pin", trap_req,   (traps != 0));
                cmp("trap_cause_o",   trap_cause, e_cause);

                case (pc)
                    32'h118: check_store(32'h1000, 32'd55);
                    32'h124: check_store(32'h1004, 32'd56);
                    32'h088: check_store(32'h0000, e_cause);   // handler
                    default: cmp("dmem_we", `CORE.dmem_we_o, 0);
                endcase
                if (pc == 32'h11C) cmp("load data",  `CORE.dmem_rdata_i, 32'd55);
                if (pc == 32'h134) cmp("last cause", `CORE.dmem_rdata_i, 32'd2);
                if (pc == 32'h080) cmp("mepc", trap_pc, e_ret - 32'd4);

                if (e_next == 32'h080) begin
                    traps = traps + 1;
                    e_ret = pc + 32'd4;
                    case (pc)
                        32'h128: e_cause = 32'd11;    // ecall
                        32'h12C: e_cause = 32'd4;     // misaligned load
                        default: e_cause = 32'd2;     // illegal instruction
                    endcase
                end

                // Stop at the end, or at the first error, because every
                // later instruction would fail too.
                if (pc == 32'h138 || errors != err0)
                    stop = 1'b1;
                else begin
                    if (pc >= 32'h080 && (pc < 32'h0A0 || pc >= 32'h100)) count = count + 1;
                    pc = e_next;
                    settle;
                end
            end

            // ---- At the end: nothing may change any more ----
            cmp("stopped at", pc, 32'h138);
            if (pc == 32'h138) begin
                cmp("instructions", count,  67);    // including the handler
                cmp("stores",       stores, 5);
                cmp("traps",        traps,  3);
                for (n = 0; n < 5; n = n + 1) begin
                    cmp("trap_req_o pin", trap_req,          1);
                    cmp("trap_cause_o",   trap_cause,        32'd2);
                    cmp("trap_pc_o",      trap_pc,           32'h134);
                    cmp("core trap_req",  `CORE.trap_req_o,  0);
                    cmp("PC at the end",  `CORE.imem_addr_o, 32'h138);
                    settle;
                end
            end
        end
    endtask

    initial begin
        $dumpfile("tb_rv32i_top.vcd");
        $dumpvars(0, tb_rv32i_top);
        tests = 0; errors = 0; rst_n = 0;

        // Run twice: the second reset must restart the CPU and clear the trap
        for (run = 1; run <= 2; run = run + 1)
            run_program;

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
