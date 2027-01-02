`timescale 1ns/1ps
// Self-checking testbench for rv32i_alu (Verilog-2001)
module tb_rv32i_alu;

    // alu_op values from the spec. Change them here if yours differ.
    localparam [3:0] ALU_ADD    = 4'b0000,
                     ALU_SUB    = 4'b1000,
                     ALU_SLL    = 4'b0001,
                     ALU_SLT    = 4'b0010,
                     ALU_SLTU   = 4'b0011,
                     ALU_XOR    = 4'b0100,
                     ALU_SRL    = 4'b0101,
                     ALU_SRA    = 4'b1101,
                     ALU_OR     = 4'b0110,
                     ALU_AND    = 4'b0111,
                     ALU_PASS_B = 4'b1111;

    reg  [31:0] a, b;
    reg  [3:0]  alu_op;
    wire [31:0] alu_out;

    integer tests, errors, i, k, seed;
    reg [31:0] ra, rb;

    rv32i_alu u_dut (
        .a_i       (a),
        .b_i       (b),
        .alu_op_i  (alu_op),
        .alu_out_o (alu_out)
    );

    // Apply one input set and compare. !== also catches X and Z.
    task check;
        input [3:0]  op;
        input [31:0] in_a;
        input [31:0] in_b;
        input [31:0] expected;
        begin
            alu_op = op;
            a      = in_a;
            b      = in_b;
            #10;
            tests = tests + 1;
            if (alu_out !== expected) begin
                errors = errors + 1;
                $display("FAIL op=%b a=%h b=%h expected=%h actual=%h",
                         op, in_a, in_b, expected, alu_out);
            end
        end
    endtask

    // Reference model, used only for the random tests
    function [31:0] model;
        input [3:0]  op;
        input [31:0] x;
        input [31:0] y;
        reg signed [31:0] sx;
        reg signed [31:0] sy;
        begin
            sx = x;
            sy = y;
            model = 32'd0;                      // unused alu_op values
            case (op)
                ALU_ADD:    model = x + y;
                ALU_SUB:    model = x - y;
                ALU_SLL:    model = x << y[4:0];
                ALU_SLT:    if (sx < sy) model = 32'd1;
                ALU_SLTU:   if (x < y)   model = 32'd1;
                ALU_XOR:    model = x ^ y;
                ALU_SRL:    model = x >> y[4:0];
                ALU_SRA:    begin sx = sx >>> y[4:0]; model = sx; end
                ALU_OR:     model = x | y;
                ALU_AND:    model = x & y;
                ALU_PASS_B: model = y;
                default:    model = 32'd0;
            endcase
        end
    endfunction

    initial begin
        $dumpfile("tb_rv32i_alu.vcd");
        $dumpvars(0, tb_rv32i_alu);
        tests = 0; errors = 0; seed = 32'd1;
        a = 32'd0; b = 32'd0; alu_op = ALU_ADD;

        // ---- Directed tests: fixed expected values ----
        check(ALU_ADD,    32'h00000014, 32'h00000003, 32'h00000017);
        check(ALU_ADD,    32'hFFFFFFFF, 32'h00000001, 32'h00000000); // wraps
        check(ALU_ADD,    32'h7FFFFFFF, 32'h00000001, 32'h80000000);
        check(ALU_ADD,    32'h00000100, 32'hFFFFFFF8, 32'h000000F8); // pc - 8

        check(ALU_SUB,    32'h00000014, 32'h00000003, 32'h00000011);
        check(ALU_SUB,    32'h00000000, 32'h00000001, 32'hFFFFFFFF);
        check(ALU_SUB,    32'h80000000, 32'h00000001, 32'h7FFFFFFF);
        check(ALU_SUB,    32'h12345678, 32'h12345678, 32'h00000000);

        check(ALU_SLL,    32'h00000014, 32'h00000003, 32'h000000A0);
        check(ALU_SLL,    32'h80000001, 32'h00000000, 32'h80000001); // by 0
        check(ALU_SLL,    32'h00000001, 32'h0000001F, 32'h80000000); // by 31
        check(ALU_SLL,    32'h00000001, 32'h00000020, 32'h00000001); // uses b[4:0]

        check(ALU_SLT,    32'hFFFFFFF8, 32'h00000014, 32'h00000001); // -8 < 20
        check(ALU_SLT,    32'h00000014, 32'hFFFFFFF8, 32'h00000000);
        check(ALU_SLT,    32'h80000000, 32'h7FFFFFFF, 32'h00000001); // overflow case
        check(ALU_SLT,    32'h7FFFFFFF, 32'h80000000, 32'h00000000);
        check(ALU_SLT,    32'h00000005, 32'h00000005, 32'h00000000);

        check(ALU_SLTU,   32'hFFFFFFF8, 32'h00000014, 32'h00000000);
        check(ALU_SLTU,   32'h00000014, 32'hFFFFFFF8, 32'h00000001);
        check(ALU_SLTU,   32'h80000000, 32'h7FFFFFFF, 32'h00000000);
        check(ALU_SLTU,   32'h00000000, 32'h00000001, 32'h00000001);
        check(ALU_SLTU,   32'h00000005, 32'h00000005, 32'h00000000);

        check(ALU_XOR,    32'h00000014, 32'h00000003, 32'h00000017);
        check(ALU_XOR,    32'hAAAAAAAA, 32'hFFFFFFFF, 32'h55555555);

        check(ALU_SRL,    32'hFFFFFFF8, 32'h00000003, 32'h1FFFFFFF);
        check(ALU_SRL,    32'h80000000, 32'h00000000, 32'h80000000);
        check(ALU_SRL,    32'h80000000, 32'h0000001F, 32'h00000001);

        check(ALU_SRA,    32'hFFFFFFF8, 32'h00000003, 32'hFFFFFFFF);
        check(ALU_SRA,    32'h80000000, 32'h00000000, 32'h80000000);
        check(ALU_SRA,    32'h80000000, 32'h0000001F, 32'hFFFFFFFF);
        check(ALU_SRA,    32'h7FFFFFFF, 32'h0000001F, 32'h00000000);
        check(ALU_SRA,    32'hFFFFFFF8, 32'h00000403, 32'hFFFFFFFF); // SRAI imm

        check(ALU_OR,     32'h00000014, 32'h00000003, 32'h00000017);
        check(ALU_OR,     32'hAAAAAAAA, 32'h55555555, 32'hFFFFFFFF);

        check(ALU_AND,    32'h00000014, 32'h00000003, 32'h00000000);
        check(ALU_AND,    32'hFF00FF00, 32'h0FF00FF0, 32'h0F000F00);

        check(ALU_PASS_B, 32'hDEADBEEF, 32'h12345000, 32'h12345000); // LUI
        check(ALU_PASS_B, 32'hFFFFFFFF, 32'h00000000, 32'h00000000);

        // ---- Every shift amount ----
        for (i = 0; i < 32; i = i + 1) begin
            check(ALU_SLL, 32'h80000001, i, model(ALU_SLL, 32'h80000001, i));
            check(ALU_SRL, 32'h80000001, i, model(ALU_SRL, 32'h80000001, i));
            check(ALU_SRA, 32'h80000001, i, model(ALU_SRA, 32'h80000001, i));
        end

        // ---- Random: 200 input pairs for the 11 real alu_op values ----
        for (i = 0; i < 200; i = i + 1) begin
            ra = $random(seed);
            rb = $random(seed);
            for (k = 0; k < 16; k = k + 1)
                if (k <= 8 || k == 13 || k == 15)   // skip unused codes
                    check(k[3:0], ra, rb, model(k[3:0], ra, rb));
        end

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
