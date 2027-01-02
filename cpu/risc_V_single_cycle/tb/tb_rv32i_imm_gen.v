`timescale 1ns/1ps
// Self-checking testbench for rv32i_imm_gen (Verilog-2001)
// Simulation only: do not add this file to the Quartus project.
module tb_rv32i_imm_gen;

    // imm_sel values from the spec. Change them here if yours differ.
    localparam [2:0] IMM_I = 3'd0, IMM_S = 3'd1, IMM_B = 3'd2,
                     IMM_U = 3'd3, IMM_J = 3'd4;

    reg  [31:0] instr;
    reg  [2:0]  imm_sel;
    wire [31:0] imm;

    integer tests, errors, i, k, seed;
    reg [31:0] rv, ro;

    rv32i_imm_gen u_dut (
        .instr_i   (instr),
        .imm_sel_i (imm_sel),
        .imm_o     (imm)
    );

    // Apply one instruction and compare. !== also catches X and Z.
    task check;
        input [2:0]  sel;
        input [31:0] word;
        input [31:0] expected;
        begin
            imm_sel = sel;
            instr   = word;
            #10;
            tests = tests + 1;
            if (imm !== expected) begin
                errors = errors + 1;
                $display("FAIL imm_sel=%0d instr=%h expected=%h actual=%h diff=%h",
                         sel, word, expected, imm, expected ^ imm);
            end
        end
    endtask

    // Make v a legal immediate for the format
    function [31:0] fit;
        input [2:0]  sel;
        input [31:0] v;
        begin
            case (sel)
                IMM_I:   fit = {{20{v[11]}}, v[11:0]};
                IMM_S:   fit = {{20{v[11]}}, v[11:0]};
                IMM_B:   fit = {{19{v[12]}}, v[12:1], 1'b0};
                IMM_U:   fit = {v[31:12], 12'd0};
                default: fit = {{11{v[20]}}, v[20:1], 1'b0};
            endcase
        end
    endfunction

    // Encode immediate v. Bits outside the immediate field come from r.
    function [31:0] encode;
        input [2:0]  sel;
        input [31:0] v;
        input [31:0] r;
        begin
            case (sel)
                IMM_I:   encode = {v[11:0], r[19:0]};
                IMM_S:   encode = {v[11:5], r[24:12], v[4:0], r[6:0]};
                IMM_B:   encode = {v[12], v[10:5], r[24:12], v[4:1], v[11], r[6:0]};
                IMM_U:   encode = {v[31:12], r[11:0]};
                default: encode = {v[20], v[10:1], v[11], v[19:12], r[11:0]};
            endcase
        end
    endfunction

    initial begin
        $dumpfile("tb_rv32i_imm_gen.vcd");
        $dumpvars(0, tb_rv32i_imm_gen);
        tests = 0; errors = 0; seed = 1;
        instr = 32'd0; imm_sel = IMM_I;

        // ---- Directed tests: real instructions, fixed expected values ----
        check(IMM_I, 32'hFFC28213, 32'hFFFFFFFC); // addi x4, x5, -4
        check(IMM_I, 32'h00F2F213, 32'h0000000F); // andi x4, x5, 15
        check(IMM_I, 32'h4033D213, 32'h00000403); // srai x4, x7, 3
        check(IMM_I, 32'h00442203, 32'h00000004); // lw   x4, 4(x8)
        check(IMM_I, 32'h005500E7, 32'h00000005); // jalr x1, 5(x10)
        check(IMM_I, 32'h7FF00013, 32'h000007FF); // largest:  2047
        check(IMM_I, 32'h80000013, 32'hFFFFF800); // smallest: -2048

        check(IMM_S, 32'h009404A3, 32'h00000009); // sb x9, 9(x8)
        check(IMM_S, 32'h00942423, 32'h00000008); // sw x9, 8(x8)
        check(IMM_S, 32'hFE942E23, 32'hFFFFFFFC); // sw x9, -4(x8)
        check(IMM_S, 32'h7E942FA3, 32'h000007FF); // largest:  2047
        check(IMM_S, 32'h80942023, 32'hFFFFF800); // smallest: -2048

        check(IMM_B, 32'h00628863, 32'h00000010); // beq x5, x6, 16
        check(IMM_B, 32'hFE629CE3, 32'hFFFFFFF8); // bne x5, x6, -8
        check(IMM_B, 32'h7E000FE3, 32'h00000FFE); // largest:  4094
        check(IMM_B, 32'h80000063, 32'hFFFFF000); // smallest: -4096

        check(IMM_U, 32'h12345237, 32'h12345000); // lui   x4, 0x12345
        check(IMM_U, 32'h00001217, 32'h00001000); // auipc x4, 0x1
        check(IMM_U, 32'hFFFFF237, 32'hFFFFF000); // lui   x4, 0xFFFFF

        check(IMM_J, 32'h020000EF, 32'h00000020); // jal x1, 32
        check(IMM_J, 32'hFF9FF0EF, 32'hFFFFFFF8); // jal x1, -8
        check(IMM_J, 32'h7FFFF0EF, 32'h000FFFFE); // largest:  1048574
        check(IMM_J, 32'h800000EF, 32'hFFF00000); // smallest: -1048576

        for (k = 0; k < 5; k = k + 1) begin
            // ---- One immediate bit at a time, other bits all 0 then all 1 ----
            for (i = 0; i < 32; i = i + 1) begin
                rv = fit(k[2:0], 32'd1 << i);
                check(k[2:0], encode(k[2:0], rv, 32'h00000000), rv);
                check(k[2:0], encode(k[2:0], rv, 32'hFFFFFFFF), rv);
            end
            // ---- Random immediates with random other bits ----
            for (i = 0; i < 200; i = i + 1) begin
                rv = $random(seed);
                ro = $random(seed);
                rv = fit(k[2:0], rv);
                check(k[2:0], encode(k[2:0], rv, ro), rv);
            end
        end

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
