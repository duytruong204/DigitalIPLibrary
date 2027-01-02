`timescale 1ns/1ps
// Self-checking testbench for rv32i_pc_reg (Verilog-2001)
// Simulation only: do not add this file to the Quartus project.
module tb_rv32i_pc_reg;

    localparam [31:0] RESET_PC = 32'h00000100;

    reg         clk, rst_n, pc_en;
    reg  [31:0] pc_next;
    wire [31:0] pc, pc_d;

    integer tests, errors, seed, i;
    reg [31:0] e_pc, e_d, r;

    rv32i_pc_reg #(.RESET_PC(RESET_PC)) u_dut (
        .clk_i     (clk),
        .rst_n_i   (rst_n),
        .pc_en_i   (pc_en),
        .pc_next_i (pc_next),
        .pc_o      (pc),
        .pc_d_o    (pc_d)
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
                $display("FAIL t=%0t %0s expected=%h actual=%h | rst_n=%b pc_en=%b pc_next=%h",
                         $time, sig, expected, actual, rst_n, pc_en, pc_next);
            end
        end
    endtask

    // One clock cycle. e_pc holds the expected current PC.
    task cycle;
        input        rn;
        input        en;
        input [31:0] nxt;
        begin
            @(negedge clk);
            rst_n = rn; pc_en = en; pc_next = nxt;
            e_d = !rn ? RESET_PC : (en ? nxt : e_pc);
            #1;
            cmp("pc_d",           pc_d, e_d);
            cmp("pc before edge", pc,   e_pc);  // reset is synchronous
            @(posedge clk);
            #1;
            e_pc = e_d;
            cmp("pc after edge",  pc,   e_pc);
        end
    endtask

    initial begin
        $dumpfile("tb_rv32i_pc_reg.vcd");
        $dumpvars(0, tb_rv32i_pc_reg);
        tests = 0; errors = 0; seed = 1;
        rst_n = 0; pc_en = 0; pc_next = 0;
        @(posedge clk);
        #1;
        e_pc = RESET_PC;
        cmp("pc after reset", pc, RESET_PC);

        cycle(1'b0, 1'b1, 32'h00000200);   // reset wins over pc_en
        cycle(1'b1, 1'b1, 32'h00000104);   // load
        cycle(1'b1, 1'b1, 32'h00000108);
        cycle(1'b1, 1'b0, 32'h00000200);   // hold
        cycle(1'b1, 1'b0, 32'h00000300);
        cycle(1'b1, 1'b1, 32'hFFFFFFFC);
        cycle(1'b0, 1'b0, 32'h00000200);   // reset while holding

        for (i = 0; i < 300; i = i + 1) begin
            r = $random(seed);
            cycle((r[2:0] != 3'd0), r[3], $random(seed));
        end

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
