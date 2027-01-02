`timescale 1ns/1ps
// Self-checking testbench for rv32i_lsu (Verilog-2001)
// Simulation only: do not add this file to the Quartus project.
module tb_rv32i_lsu;

    // Values from the spec. Change them here if yours differ.
    localparam [2:0] LB = 3'd0, LH = 3'd1, LW = 3'd2, LBU = 3'd4, LHU = 3'd5;
    localparam [2:0] SB = 3'd0, SH = 3'd1, SW = 3'd2;

    reg  [31:0] addr, store_data, rdata;
    reg         mem_read, mem_write;
    reg  [2:0]  load_kind;
    reg  [2:0]  store_kind;
    wire        lsu_en, misaligned;
    wire [3:0]  lsu_we;
    wire [31:0] dmem_addr, dmem_wdata, load_data;

    integer tests, errors, seed, i, k;
    reg [31:0] ra, rd, mask;

    rv32i_lsu u_dut (
        .addr_i       (addr),
        .store_data_i (store_data),
        .mem_read_i   (mem_read),
        .mem_write_i  (mem_write),
        .load_kind_i  (load_kind),
        .store_kind_i (store_kind),
        .dmem_rdata_i (rdata),
        .lsu_en_o     (lsu_en),
        .lsu_we_o     (lsu_we),
        .dmem_addr_o  (dmem_addr),
        .dmem_wdata_o (dmem_wdata),
        .load_data_o  (load_data),
        .misaligned_o (misaligned)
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
                $display("FAIL t=%0t %0s expected=%h actual=%h | rd=%b wr=%b load_kind=%0d store_kind=%0d addr=%h rs2=%h rdata=%h",
                         $time, sig, expected, actual,
                         mem_read, mem_write, load_kind, store_kind, addr, store_data, rdata);
            end
        end
    endtask

    // Aligned load
    task load_ok;
        input [2:0]  kind;
        input [31:0] a;
        input [31:0] word;
        input [31:0] expected;
        begin
            mem_read = 1'b1; mem_write = 1'b0;
            load_kind = kind; store_kind = $random(seed);
            addr = a; rdata = word; store_data = $random(seed);
            #10;
            cmp("lsu_en",          lsu_en,          1);
            cmp("lsu_we",          lsu_we,          0);
            cmp("misaligned",      misaligned,      0);
            cmp("dmem_addr",       dmem_addr,       {a[31:2], 2'b00});
            cmp("load_data",       load_data,       expected);
        end
    endtask

    // Aligned store. Only the byte lanes being written are compared.
    task store_ok;
        input [2:0]  kind;
        input [31:0] a;
        input [31:0] data;
        input [3:0]  we;
        input [31:0] expected;
        begin
            mem_read = 1'b0; mem_write = 1'b1;
            store_kind = kind; load_kind = $random(seed);
            addr = a; store_data = data; rdata = $random(seed);
            #10;
            mask = {{8{we[3]}}, {8{we[2]}}, {8{we[1]}}, {8{we[0]}}};
            cmp("lsu_en",          lsu_en,            1);
            cmp("lsu_we",          lsu_we,            we);
            cmp("misaligned",      misaligned,        0);
            cmp("dmem_addr",       dmem_addr,         {a[31:2], 2'b00});
            cmp("dmem_wdata",      dmem_wdata & mask, expected & mask);
        end
    endtask

    // Misaligned access: flagged, and no memory request.
    task load_bad;
        input [2:0]  kind;
        input [31:0] a;
        begin
            mem_read = 1'b1; mem_write = 1'b0;
            load_kind = kind; store_kind = SB; addr = a;
            #10;
            cmp("misaligned", misaligned, 1);
            cmp("lsu_en",     lsu_en,     0);
            cmp("lsu_we",     lsu_we,     0);
        end
    endtask

    task store_bad;
        input [2:0]  kind;
        input [31:0] a;
        begin
            mem_read = 1'b0; mem_write = 1'b1;
            store_kind = kind; load_kind = LB; addr = a;
            #10;
            cmp("misaligned", misaligned, 1);
            cmp("lsu_en",     lsu_en,     0);
            cmp("lsu_we",     lsu_we,     0);
        end
    endtask

    // Loads and stores of every size at every legal offset of one word
    task all_offsets;
        input [31:0] base;
        input [31:0] w;
        begin
            load_ok(LB,  base,     w, {{24{w[7]}},  w[7:0]});
            load_ok(LB,  base | 1, w, {{24{w[15]}}, w[15:8]});
            load_ok(LB,  base | 2, w, {{24{w[23]}}, w[23:16]});
            load_ok(LB,  base | 3, w, {{24{w[31]}}, w[31:24]});
            load_ok(LBU, base,     w, {24'd0, w[7:0]});
            load_ok(LBU, base | 1, w, {24'd0, w[15:8]});
            load_ok(LBU, base | 2, w, {24'd0, w[23:16]});
            load_ok(LBU, base | 3, w, {24'd0, w[31:24]});
            load_ok(LH,  base,     w, {{16{w[15]}}, w[15:0]});
            load_ok(LH,  base | 2, w, {{16{w[31]}}, w[31:16]});
            load_ok(LHU, base,     w, {16'd0, w[15:0]});
            load_ok(LHU, base | 2, w, {16'd0, w[31:16]});
            load_ok(LW,  base,     w, w);

            store_ok(SB, base,     w, 4'b0001, {24'd0, w[7:0]});
            store_ok(SB, base | 1, w, 4'b0010, {16'd0, w[7:0], 8'd0});
            store_ok(SB, base | 2, w, 4'b0100, {8'd0, w[7:0], 16'd0});
            store_ok(SB, base | 3, w, 4'b1000, {w[7:0], 24'd0});
            store_ok(SH, base,     w, 4'b0011, {16'd0, w[15:0]});
            store_ok(SH, base | 2, w, 4'b1100, {w[15:0], 16'd0});
            store_ok(SW, base,     w, 4'b1111, w);

            load_bad(LH,  base | 1);  load_bad(LH,  base | 3);
            load_bad(LHU, base | 1);  load_bad(LHU, base | 3);
            load_bad(LW,  base | 1);  load_bad(LW,  base | 2);
            load_bad(LW,  base | 3);
            store_bad(SH, base | 1);  store_bad(SH, base | 3);
            store_bad(SW, base | 1);  store_bad(SW, base | 2);
            store_bad(SW, base | 3);
        end
    endtask

    initial begin
        $dumpfile("tb_rv32i_lsu.vcd");
        $dumpvars(0, tb_rv32i_lsu);
        tests = 0; errors = 0; seed = 1;
        addr = 0; store_data = 0; rdata = 0; mem_read = 0; mem_write = 0;
        load_kind = 0; store_kind = 0;

        // ---- Spec examples: fixed expected values ----
        load_ok(LB,  32'h00001004, 32'h80F17FA5, 32'hFFFFFFA5);
        load_ok(LH,  32'h00001006, 32'h80F17FA5, 32'hFFFF80F1);
        load_ok(LW,  32'h00001004, 32'h80F17FA5, 32'h80F17FA5);
        load_ok(LBU, 32'h00001004, 32'h80F17FA5, 32'h000000A5);
        load_ok(LHU, 32'h00001006, 32'h80F17FA5, 32'h000080F1);
        load_ok(LH,  32'h00001004, 32'h80F17FA5, 32'h00007FA5); // positive
        store_ok(SB, 32'h00001009, 32'h11223344, 4'b0010, 32'h00004400);
        store_ok(SH, 32'h0000100A, 32'h11223344, 4'b1100, 32'h33440000);
        store_ok(SW, 32'h00001008, 32'h11223344, 4'b1111, 32'h11223344);

        // ---- Every size and offset, with fixed then random data ----
        all_offsets(32'h00001000, 32'h80F17FA5);
        all_offsets(32'h00001000, 32'h7F80017E);
        for (i = 0; i < 50; i = i + 1) begin
            ra = $random(seed);
            rd = $random(seed);
            all_offsets({ra[31:2], 2'b00}, rd);
        end

        // ---- Not a load or store: no request and no alignment fault ----
        for (i = 0; i < 4; i = i + 1)
            for (k = 0; k < 3; k = k + 1) begin
                mem_read = 1'b0; mem_write = 1'b0;
                load_kind = k; store_kind = k; addr = 32'h00001000 | i;
                #10;
                cmp("lsu_en",     lsu_en,     0);
                cmp("lsu_we",     lsu_we,     0);
                cmp("misaligned", misaligned, 0);
            end

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
