`timescale 1ns/1ps
// Self-checking testbench for cmn_adder (Verilog-2001)
// Simulation only: do not add this file to the Quartus project.
module tb_cmn_adder;

    reg  [31:0] a, b;
    reg         cin;
    wire [31:0] sum;
    wire        cout;
    reg  [3:0]  a4, b4;
    reg         cin4;
    wire [3:0]  sum4;
    wire        cout4;

    integer tests, errors, seed, i;
    reg [32:0] e;
    reg [4:0]  e4;
    reg [31:0] ra, rb;

    cmn_adder #(.DATA_WIDTH(32)) u_dut (
        .a_i (a), .b_i (b), .carry_i (cin), .sum_o (sum), .carry_o (cout)
    );

    // Small copy so that every possible input can be tested
    cmn_adder #(.DATA_WIDTH(4)) u_dut4 (
        .a_i (a4), .b_i (b4), .carry_i (cin4), .sum_o (sum4), .carry_o (cout4)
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
                $display("FAIL t=%0t %0s expected=%h actual=%h | a=%h b=%h cin=%b a4=%h b4=%h cin4=%b",
                         $time, sig, expected, actual, a, b, cin, a4, b4, cin4);
            end
        end
    endtask

    task check;
        input [31:0] x;
        input [31:0] y;
        input        c;
        input [31:0] e_sum;
        input        e_cout;
        begin
            a = x; b = y; cin = c;
            #10;
            cmp("sum",  sum,  e_sum);
            cmp("cout", cout, e_cout);
        end
    endtask

    initial begin
        $dumpfile("tb_cmn_adder.vcd");
        $dumpvars(0, tb_cmn_adder);
        tests = 0; errors = 0; seed = 1;
        a = 0; b = 0; cin = 0; a4 = 0; b4 = 0; cin4 = 0;

        // ---- Fixed expected values ----
        check(32'h00000000, 32'h00000000, 1'b0, 32'h00000000, 1'b0);
        check(32'h00000000, 32'h00000000, 1'b1, 32'h00000001, 1'b0);
        check(32'h00000100, 32'h00000004, 1'b0, 32'h00000104, 1'b0); // PC + 4
        check(32'hFFFFFFFF, 32'h00000001, 1'b0, 32'h00000000, 1'b1); // full carry
        check(32'hFFFFFFFF, 32'h00000000, 1'b1, 32'h00000000, 1'b1);
        check(32'hFFFFFFFF, 32'hFFFFFFFF, 1'b1, 32'hFFFFFFFF, 1'b1);
        check(32'h7FFFFFFF, 32'h00000001, 1'b0, 32'h80000000, 1'b0);
        check(32'h80000000, 32'h80000000, 1'b0, 32'h00000000, 1'b1);
        check(32'h00000014, 32'hFFFFFFFC, 1'b1, 32'h00000011, 1'b1); // 20 - 3
        check(32'h00000003, 32'hFFFFFFEB, 1'b1, 32'hFFFFFFEF, 1'b0); // 3 - 20

        // ---- Carry from every bit position ----
        for (i = 0; i < 32; i = i + 1) begin
            ra = 32'd1 << i;
            e  = {1'b0, ra} + {1'b0, ra};
            check(ra, ra, 1'b0, e[31:0], e[32]);
        end

        // ---- WIDTH = 4: all 512 inputs ----
        for (i = 0; i < 512; i = i + 1) begin
            a4 = i[3:0]; b4 = i[7:4]; cin4 = i[8];
            e4 = {1'b0, i[3:0]} + {1'b0, i[7:4]} + {4'd0, i[8]};
            #10;
            cmp("sum4",  sum4,  e4[3:0]);
            cmp("cout4", cout4, e4[4]);
        end

        // ---- Random ----
        for (i = 0; i < 500; i = i + 1) begin
            ra = $random(seed);
            rb = $random(seed);
            e  = {1'b0, ra} + {1'b0, rb} + {32'd0, i[0]};
            check(ra, rb, i[0], e[31:0], e[32]);
        end

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
