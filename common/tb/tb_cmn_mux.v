`timescale 1ns/1ps
// Self-checking testbench for cmn_mux (Verilog-2001)
// Simulation only: do not add this file to the Quartus project.
module tb_cmn_mux;

    reg  [31:0] d0, d1, d2, d3;
    reg  [1:0]  sel;
    wire [31:0] y2, y3, y4;
    wire [7:0]  y8;

    integer tests, errors, seed, i, s;
    reg [31:0] e;

    cmn_mux #(.DATA_WIDTH(32), .N_INPUTS(2), .SEL_WIDTH(1)) u_mux2 (
        .data_i ({d1, d0}), .sel_i (sel[0]), .data_o (y2)
    );
    cmn_mux #(.DATA_WIDTH(32), .N_INPUTS(3), .SEL_WIDTH(2)) u_mux3 (
        .data_i ({d2, d1, d0}), .sel_i (sel), .data_o (y3)
    );
    cmn_mux #(.DATA_WIDTH(32), .N_INPUTS(4), .SEL_WIDTH(2)) u_mux4 (
        .data_i ({d3, d2, d1, d0}), .sel_i (sel), .data_o (y4)
    );
    cmn_mux #(.DATA_WIDTH(8), .N_INPUTS(4), .SEL_WIDTH(2)) u_mux4x8 (
        .data_i ({d3[7:0], d2[7:0], d1[7:0], d0[7:0]}), .sel_i (sel), .data_o (y8)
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
                $display("FAIL t=%0t %0s expected=%h actual=%h | sel=%0d d3=%h d2=%h d1=%h d0=%h",
                         $time, sig, expected, actual, sel, d3, d2, d1, d0);
            end
        end
    endtask

    task check_all;
        begin
            for (s = 0; s < 4; s = s + 1) begin
                sel = s;
                #10;
                case (s)
                    0:       e = d0;
                    1:       e = d1;
                    2:       e = d2;
                    default: e = d3;
                endcase
                cmp("N=2",         y2, s[0] ? d1 : d0);
                cmp("N=3",         y3, (s == 3) ? 32'd0 : e); // sel = 3 gives 0
                cmp("N=4",         y4, e);
                cmp("N=4 WIDTH=8", y8, {24'd0, e[7:0]});
            end
        end
    endtask

    initial begin
        $dumpfile("tb_cmn_mux.vcd");
        $dumpvars(0, tb_cmn_mux);
        tests = 0; errors = 0; seed = 1;
        sel = 0;
        d0 = 32'h00000011; d1 = 32'h11111122;
        d2 = 32'h22222233; d3 = 32'h33333344;
        check_all;
        d0 = 32'hFFFFFFFF; d1 = 0; d2 = 32'hFFFFFFFF; d3 = 0;
        check_all;
        for (i = 0; i < 200; i = i + 1) begin
            d0 = $random(seed); d1 = $random(seed);
            d2 = $random(seed); d3 = $random(seed);
            check_all;
        end

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
