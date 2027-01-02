`timescale 1ns/1ps
// Self-checking testbench for rv32i_branch_comp (Verilog-2001)
// Simulation only: do not add this file to the Quartus project.
module tb_rv32i_branch_comp;

    // Values from the spec. 2 and 3 are unused and not tested.
    localparam [2:0] BEQ = 3'd0, BNE = 3'd1, BLT = 3'd4,
                     BGE = 3'd5, BLTU = 3'd6, BGEU = 3'd7;

    reg  [31:0] rs1, rs2;
    reg  [2:0]  branch_kind;
    wire        branch_taken;

    integer tests, errors, seed, i;
    reg [31:0] ra, rb;

    rv32i_branch_comp u_dut (
        .rs1_i          (rs1),
        .rs2_i          (rs2),
        .branch_kind_i  (branch_kind),
        .branch_taken_o (branch_taken)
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
                $display("FAIL t=%0t %0s expected=%h actual=%h | branch_kind=%0d rs1=%h rs2=%h",
                         $time, sig, expected, actual, branch_kind, rs1, rs2);
            end
        end
    endtask

    // All 6 conditions for one pair, from three facts about the pair
    task pair;
        input [31:0] x;
        input [31:0] y;
        input        eq;     // x == y
        input        lt;     // x <  y, signed
        input        ltu;    // x <  y, unsigned
        begin
            rs1 = x; rs2 = y;
            branch_kind = BEQ;  #10; cmp("BEQ",  branch_taken, eq);
            branch_kind = BNE;  #10; cmp("BNE",  branch_taken, !eq);
            branch_kind = BLT;  #10; cmp("BLT",  branch_taken, lt);
            branch_kind = BGE;  #10; cmp("BGE",  branch_taken, !lt);
            branch_kind = BLTU; #10; cmp("BLTU", branch_taken, ltu);
            branch_kind = BGEU; #10; cmp("BGEU", branch_taken, !ltu);
        end
    endtask

    initial begin
        $dumpfile("tb_rv32i_branch_comp.vcd");
        $dumpvars(0, tb_rv32i_branch_comp);
        tests = 0; errors = 0; seed = 1;
        rs1 = 0; rs2 = 0; branch_kind = BEQ;

        // ---- Fixed expected values:     eq    lt    ltu ----
        pair(32'h00000014, 32'h00000003, 1'b0, 1'b0, 1'b0); // 20, 3
        pair(32'h00000003, 32'h00000014, 1'b0, 1'b1, 1'b1);
        pair(32'hFFFFFFF8, 32'h00000014, 1'b0, 1'b1, 1'b0); // -8, 20
        pair(32'h00000014, 32'hFFFFFFF8, 1'b0, 1'b0, 1'b1);
        pair(32'hFFFFFFF8, 32'hFFFFFFFF, 1'b0, 1'b1, 1'b1); // -8, -1
        pair(32'h80000000, 32'h7FFFFFFF, 1'b0, 1'b1, 1'b0); // overflow cases
        pair(32'h7FFFFFFF, 32'h80000000, 1'b0, 1'b0, 1'b1);
        pair(32'h00000000, 32'hFFFFFFFF, 1'b0, 1'b0, 1'b1);
        pair(32'h00000000, 32'h00000000, 1'b1, 1'b0, 1'b0); // equal
        pair(32'hFFFFFFFF, 32'hFFFFFFFF, 1'b1, 1'b0, 1'b0);
        pair(32'h80000000, 32'h80000000, 1'b1, 1'b0, 1'b0);

        // ---- Values that differ in one bit: every bit must be compared ----
        for (i = 0; i < 32; i = i + 1) begin
            ra = 32'd1 << i;
            pair(32'd0, ra, 1'b0, (i != 31), 1'b1);
            pair(ra, 32'd0, 1'b0, (i == 31), 1'b0);
        end

        // ---- Random ----
        for (i = 0; i < 200; i = i + 1) begin
            ra = $random(seed);
            rb = $random(seed);
            pair(ra, rb, (ra == rb), ($signed(ra) < $signed(rb)), (ra < rb));
            pair(ra, ra, 1'b1, 1'b0, 1'b0);
        end

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
