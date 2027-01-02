`timescale 1ns/1ps
// Self-checking testbench for rv32i_regfile (Verilog-2001)
// Simulation only: do not add this file to the Quartus project.
module tb_rv32i_regfile;

    reg         clk, rst_n, we;
    reg  [4:0]  rs1_addr, rs2_addr, rd_addr;
    reg  [31:0] rd_data;
    wire [31:0] rs1_data, rs2_data;

    integer tests, errors, seed, i;
    reg [31:0] model [0:31];      // expected register values

    rv32i_regfile u_dut (
        .clk_i      (clk),
        .rst_n_i    (rst_n),
        .we_i       (we),
        .rs1_addr_i (rs1_addr),
        .rs2_addr_i (rs2_addr),
        .rd_addr_i  (rd_addr),
        .rd_data_i  (rd_data),
        .rs1_data_o (rs1_data),
        .rs2_data_o (rs2_data)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Compare one signal. !== also catches X and Z.
    task cmp;
        input [159:0] sig;
        input [31:0]  actual;
        input [31:0]  expected;
        begin
            tests = tests + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL t=%0t %0s expected=%h actual=%h | rs1_addr=%0d rs2_addr=%0d we=%b rd_addr=%0d rd_data=%h",
                         $time, sig, expected, actual,
                         rs1_addr, rs2_addr, we, rd_addr, rd_data);
            end
        end
    endtask

    // One clock cycle. Inputs change on the falling edge.
    task cycle;
        input        w;
        input [4:0]  a;
        input [31:0] d;
        begin
            @(negedge clk);
            we = w; rd_addr = a; rd_data = d;
            @(posedge clk);
            #1;
            if (w && a != 5'd0) model[a] = d;
        end
    endtask

    // Read two registers. No clock edge is needed.
    task read2;
        input [4:0] a1;
        input [4:0] a2;
        begin
            rs1_addr = a1; rs2_addr = a2;
            #1;
            cmp("rs1_data", rs1_data, model[a1]);
            cmp("rs2_data", rs2_data, model[a2]);
        end
    endtask

    task read_all;
        integer j;
        begin
            for (j = 0; j < 32; j = j + 1) begin
                @(negedge clk);
                we = 1'b0;
                read2(j, 31 - j);
            end
        end
    endtask

    initial begin
        $dumpfile("tb_rv32i_regfile.vcd");
        $dumpvars(0, tb_rv32i_regfile);
        tests = 0; errors = 0; seed = 1;
        rst_n = 0; we = 0; rs1_addr = 0; rs2_addr = 0; rd_addr = 0; rd_data = 0;
        for (i = 0; i < 32; i = i + 1) model[i] = 32'd0;

        // ---- Two clocks in reset, then release on a falling edge ----
        @(posedge clk);
        @(posedge clk);
        @(negedge clk);
        rst_n = 1;

        // ---- x0 reads 0 before any write ----
        #1;
        read2(5'd0, 5'd0);

        // ---- Write every register with a different value, then read all ----
        for (i = 0; i < 32; i = i + 1)
            cycle(1'b1, i, 32'hA5000000 | (i * 32'h00010101));
        read_all;

        // ---- x0 ignores writes ----
        cycle(1'b1, 5'd0, 32'hFFFFFFFF);
        read2(5'd0, 5'd0);

        // ---- we_i = 0 writes nothing ----
        for (i = 0; i < 32; i = i + 1)
            cycle(1'b0, i, 32'hDEADBEEF);
        read_all;

        // ---- Old value before the clock edge, new value after it ----
        @(negedge clk);
        we = 1'b1; rd_addr = 5'd7; rd_data = 32'h12345678;
        read2(5'd7, 5'd7);
        @(posedge clk);
        #1;
        model[7] = 32'h12345678;
        read2(5'd7, 5'd7);

        // ---- Random writes and reads ----
        for (i = 0; i < 500; i = i + 1) begin
            cycle($random(seed), $random(seed), $random(seed));
            read2($random(seed), $random(seed));
            read2(rd_addr, 5'd0);
        end
        read_all;

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
