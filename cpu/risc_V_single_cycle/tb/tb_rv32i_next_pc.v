`timescale 1ns/1ps
// Self-checking testbench for rv32i_next_pc (Verilog-2001)
// Simulation only: do not add this file to the Quartus project.
module tb_rv32i_next_pc;

    // Values from the spec
    localparam [1:0] PC_SEQ = 2'd0, PC_BR = 2'd1, PC_JMP = 2'd2, PC_MRET = 2'd3;

    reg  [31:0] pc, alu_result, trap_vector, mepc;
    reg  [1:0]  pc_kind;
    reg         branch_taken, trap_take;
    wire [31:0] pc_plus4, pc_next;
    wire        target_misaligned;

    integer tests, errors, seed, i, k;
    reg [31:0] rp, rt, rv, target;

    rv32i_next_pc u_dut (
        .pc_i                (pc),
        .alu_result_i        (alu_result),
        .pc_kind_i           (pc_kind),
        .branch_taken_i      (branch_taken),
        .mepc_i              (mepc),
        .trap_take_i         (trap_take),
        .trap_vector_i       (trap_vector),
        .pc_plus4_o          (pc_plus4),
        .pc_next_o           (pc_next),
        .target_misaligned_o (target_misaligned)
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
                $display("FAIL t=%0t %0s expected=%h actual=%h | pc=%h alu=%h pc_kind=%0d taken=%b trap_take=%b vector=%h mepc=%h",
                         $time, sig, expected, actual,
                         pc, alu_result, pc_kind, branch_taken, trap_take, trap_vector, mepc);
            end
        end
    endtask

    task check;
        input [31:0] p;
        input [31:0] alu;
        input [1:0]  kind;
        input        taken;
        input        trap;
        input [31:0] vec;
        input [31:0] e_plus4;
        input [31:0] e_next;
        input        e_mis;
        begin
            pc = p; alu_result = alu; pc_kind = kind;
            branch_taken = taken; trap_take = trap; trap_vector = vec;
            #10;
            cmp("pc_plus4",          pc_plus4,          e_plus4);
            cmp("pc_next",           pc_next,           e_next);
            cmp("target_misaligned", target_misaligned, e_mis);
        end
    endtask

    initial begin
        $dumpfile("tb_rv32i_next_pc.vcd");
        $dumpvars(0, tb_rv32i_next_pc);
        tests = 0; errors = 0; seed = 1;
        pc = 0; alu_result = 0; trap_vector = 0; mepc = 32'h0000012C;
        pc_kind = PC_SEQ; branch_taken = 0; trap_take = 0;

        // ---- Fixed expected values ----
        //    pc            alu_result    kind    taken trap  vector        pc_plus4      pc_next       misaligned
        check(32'h00000100, 32'h00000017, PC_SEQ, 1'b0, 1'b0, 32'h00000080, 32'h00000104, 32'h00000104, 1'b0);
        check(32'h00000100, 32'h00000200, PC_SEQ, 1'b1, 1'b0, 32'h00000080, 32'h00000104, 32'h00000104, 1'b0); // taken ignored
        check(32'h00000100, 32'h00000110, PC_BR,  1'b0, 1'b0, 32'h00000080, 32'h00000104, 32'h00000104, 1'b0); // not taken
        check(32'h00000100, 32'h00000110, PC_BR,  1'b1, 1'b0, 32'h00000080, 32'h00000104, 32'h00000110, 1'b0); // taken
        check(32'h00000100, 32'h000000F8, PC_BR,  1'b1, 1'b0, 32'h00000080, 32'h00000104, 32'h000000F8, 1'b0); // backward
        check(32'h00000100, 32'h00000120, PC_JMP, 1'b0, 1'b0, 32'h00000080, 32'h00000104, 32'h00000120, 1'b0); // JAL
        check(32'h00000100, 32'h00000205, PC_JMP, 1'b0, 1'b0, 32'h00000080, 32'h00000104, 32'h00000204, 1'b0); // bit 0 cleared
        check(32'h00000100, 32'h00000206, PC_JMP, 1'b0, 1'b0, 32'h00000080, 32'h00000104, 32'h00000206, 1'b1); // misaligned
        check(32'h00000100, 32'h00000112, PC_BR,  1'b1, 1'b0, 32'h00000080, 32'h00000104, 32'h00000112, 1'b1); // misaligned
        check(32'h00000100, 32'h00000112, PC_BR,  1'b0, 1'b0, 32'h00000080, 32'h00000104, 32'h00000104, 1'b0); // not taken: no fault
        check(32'h00000100, 32'h00000120, PC_JMP, 1'b0, 1'b1, 32'h00000080, 32'h00000104, 32'h00000080, 1'b0); // trap wins
        check(32'h00000100, 32'h00000206, PC_JMP, 1'b0, 1'b1, 32'h00000080, 32'h00000104, 32'h00000080, 1'b1); // flag stays on
        check(32'hFFFFFFFC, 32'h00000000, PC_SEQ, 1'b0, 1'b0, 32'h00000080, 32'h00000000, 32'h00000000, 1'b0); // wraps
        check(32'h0000FFFC, 32'h00000000, PC_SEQ, 1'b0, 1'b0, 32'h00000080, 32'h00010000, 32'h00010000, 1'b0); // long carry

        check(32'h0000009C, 32'h00000206, PC_MRET, 1'b0, 1'b0, 32'h00000080, 32'h000000A0, 32'h0000012C, 1'b0); // MRET
        check(32'h0000009C, 32'h00000206, PC_MRET, 1'b1, 1'b0, 32'h00000080, 32'h000000A0, 32'h0000012C, 1'b0); // taken ignored
        check(32'h0000009C, 32'h00000206, PC_MRET, 1'b0, 1'b1, 32'h00000080, 32'h000000A0, 32'h00000080, 1'b0); // trap wins

        // ---- Random values with every kind / taken / trap combination ----
        for (i = 0; i < 100; i = i + 1) begin
            rp = $random(seed); rp = {rp[31:2], 2'b00};
            rv = $random(seed); rv = {rv[31:2], 2'b00};
            rt = $random(seed);
            mepc = $random(seed); mepc = {mepc[31:2], 2'b00};
            for (k = 0; k < 16; k = k + 1) begin
                if (k[3:2] == PC_MRET)
                    target = mepc;
                else if (k[3:2] == PC_JMP || (k[3:2] == PC_BR && k[1]))
                    target = {rt[31:1], 1'b0};
                else
                    target = rp + 32'd4;
                check(rp, rt, k[3:2], k[1], k[0], rv, rp + 32'd4,
                      k[0] ? rv : target, target[1]);
            end
        end

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
