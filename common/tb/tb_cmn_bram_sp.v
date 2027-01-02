`timescale 1ns/1ps
// Self-checking testbench for cmn_bram_sp (Verilog-2001)
// Simulation only: do not add this file to the Quartus project.
module tb_cmn_bram_sp;

    localparam DEPTH = 64;        // 32-bit words

    reg         clk, en;
    reg  [3:0]  we;
    reg  [31:0] addr, wdata;
    wire [31:0] rdata;

    integer tests, errors, seed, i;
    reg [31:0] model [0:DEPTH-1]; // expected memory contents
    reg [31:0] old, r;

    cmn_bram_sp #(.DEPTH(DEPTH)) u_dut (
        .clk_i   (clk),
        .en_i    (en),
        .we_i    (we),
        .addr_i  (addr),
        .wdata_i (wdata),
        .rdata_o (rdata)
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
                $display("FAIL t=%0t %0s expected=%h actual=%h | en=%b we=%b addr=%h wdata=%h",
                         $time, sig, expected, actual, en, we, addr, wdata);
            end
        end
    endtask

    // One access. Inputs change on the falling edge.
    task access;
        input        e;
        input [3:0]  w;
        input [31:0] a;
        input [31:0] d;
        begin
            @(negedge clk);
            en = e; we = w; addr = a; wdata = d;
            @(posedge clk);
            #1;
            if (e) begin
                if (w[0]) model[a[31:2]][7:0]   = d[7:0];
                if (w[1]) model[a[31:2]][15:8]  = d[15:8];
                if (w[2]) model[a[31:2]][23:16] = d[23:16];
                if (w[3]) model[a[31:2]][31:24] = d[31:24];
            end
        end
    endtask

    // Data must be ready after exactly one rising edge
    task read;
        input [31:0] a;
        begin
            access(1'b1, 4'b0000, a, 32'hFFFFFFFF);
            cmp("rdata", rdata, model[a[31:2]]);
        end
    endtask

    initial begin
        $dumpfile("tb_cmn_bram_sp.vcd");
        $dumpvars(0, tb_cmn_bram_sp);
        tests = 0; errors = 0; seed = 1;
        en = 0; we = 0; addr = 0; wdata = 0;

        // ---- Write every word, then read every word ----
        for (i = 0; i < DEPTH; i = i + 1)
            access(1'b1, 4'b1111, i * 4, 32'h5A000000 | (i * 32'h00010101));
        for (i = 0; i < DEPTH; i = i + 1)
            read(i * 4);

        // ---- All 16 byte-enable patterns, fixed and then checked by word ----
        for (i = 0; i < 16; i = i + 1) begin
            access(1'b1, 4'b1111, i * 4, 32'h11223344);
            access(1'b1, i,       i * 4, 32'hAABBCCDD);
            read(i * 4);
        end
        read(32'd20);                      // we = 0101
        cmp("byte write 0101", rdata, 32'h11BB33DD);

        // ---- addr_i[1:0] is ignored ----
        for (i = 0; i < 4; i = i + 1)
            read(32'd40 | i);

        // ---- Output changes only on the clock edge ----
        read(32'd0);
        old = rdata;
        @(negedge clk);
        en = 1'b1; we = 4'b0000; addr = 32'd100;
        #2;
        cmp("rdata before edge", rdata, old);
        @(posedge clk);
        #1;
        cmp("rdata after edge", rdata, model[25]);

        // ---- en_i = 0 blocks writes ----
        access(1'b0, 4'b1111, 32'd100, 32'hDEADBEEF);
        read(32'd100);

        // ---- Random accesses ----
        for (i = 0; i < 500; i = i + 1) begin
            r = $random(seed);
            access(r[0], r[4:1], {24'd0, r[12:5]}, $random(seed));
            r = $random(seed);
            read({24'd0, r[7:0]});
        end
        for (i = 0; i < DEPTH; i = i + 1)
            read(i * 4);

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
