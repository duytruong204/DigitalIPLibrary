`timescale 1ns/1ps
// Self-checking testbench for rv32i_trap, stage 2 (Verilog-2001)
// Simulation only: do not add this file to the Quartus project.
module tb_rv32i_trap;

    localparam [31:0] VECTOR = 32'h00000240;   // not the default, to test the parameter
    localparam [11:0] MSTATUS  = 12'h300, MISA   = 12'h301, MIE    = 12'h304,
                      MTVEC    = 12'h305, MSCRATCH = 12'h340, MEPC = 12'h341,
                      MCAUSE   = 12'h342, MTVAL  = 12'h343, MHARTID = 12'hF14;
    localparam [1:0]  NONE = 2'd0, WRITE = 2'd1, SET = 2'd2, CLEAR = 2'd3;

    reg         clk, rst_n, trap_req, mret, csr_imm;
    reg  [31:0] trap_cause, trap_pc, rs1_data;
    reg  [11:0] csr_addr;
    reg  [1:0]  csr_op;
    reg  [4:0]  zimm;
    wire        trap_take, trapped;
    wire [31:0] trap_vector, mepc, mcause, csr_rdata;

    integer tests, errors, seed, i;
    reg [31:0] e_mtvec, e_mscratch, e_mepc, e_mcause, src, old, nxt, r;
    reg        e_mie, e_mpie, e_trapped;

    rv32i_trap #(.TRAP_VECTOR(VECTOR)) u_dut (
        .clk_i         (clk),
        .rst_n_i       (rst_n),
        .trap_req_i    (trap_req),
        .trap_cause_i  (trap_cause),
        .trap_pc_i     (trap_pc),
        .trap_take_o   (trap_take),
        .trap_vector_o (trap_vector),
        .mret_i        (mret),
        .mepc_o        (mepc),
        .mcause_o      (mcause),
        .csr_addr_i    (csr_addr),
        .csr_op_i      (csr_op),
        .csr_imm_i     (csr_imm),
        .rs1_data_i    (rs1_data),
        .zimm_i        (zimm),
        .csr_rdata_o   (csr_rdata),
        .trapped_o     (trapped)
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
                $display("FAIL t=%0t %0s expected=%h actual=%h | rst_n=%b req=%b mret=%b csr=%h op=%0d imm=%b rs1=%h zimm=%0d",
                         $time, sig, expected, actual, rst_n, trap_req, mret,
                         csr_addr, csr_op, csr_imm, rs1_data, zimm);
            end
        end
    endtask

    // Expected value read from a CSR
    function [31:0] csr_value;
        input [11:0] a;
        begin
            case (a)
                MSTATUS:  csr_value = 32'h00001800 | (e_mpie ? 32'h80 : 32'h0)
                                                   | (e_mie  ? 32'h08 : 32'h0);
                MISA:     csr_value = 32'h40000100;
                MTVEC:    csr_value = e_mtvec;
                MSCRATCH: csr_value = e_mscratch;
                MEPC:     csr_value = e_mepc;
                MCAUSE:   csr_value = e_mcause;
                default:  csr_value = 32'd0;
            endcase
        end
    endfunction

    task saved;
        begin
            cmp("trap_vector", trap_vector, e_mtvec);
            cmp("mepc",        mepc,        e_mepc);
            cmp("mcause",      mcause,      e_mcause);
            cmp("trapped",     trapped,     e_trapped);
        end
    endtask

    task reset_model;
        begin
            e_mie = 1'b0; e_mpie = 1'b0; e_trapped = 1'b0;
            e_mtvec = VECTOR; e_mscratch = 32'd0;
            e_mepc = 32'd0; e_mcause = 32'd0;
        end
    endtask

    // Finish one clock cycle. The inputs are already set.
    // Priority: reset, trap, MRET, CSR write.
    task cycle;
        begin
            #1;
            old = csr_value(csr_addr);
            cmp("trap_take", trap_take, rst_n && trap_req);
            cmp("csr_rdata", csr_rdata, old);          // rd gets the old value
            saved;                                     // no change before the edge
            src = csr_imm ? {27'd0, zimm} : rs1_data;
            case (csr_op)
                WRITE:   nxt = src;
                SET:     nxt = old | src;
                CLEAR:   nxt = old & ~src;
                default: nxt = old;
            endcase
            @(posedge clk);
            #1;
            if (!rst_n)
                reset_model;
            else if (trap_req) begin
                e_mepc = trap_pc; e_mcause = trap_cause; e_trapped = 1'b1;
                e_mpie = e_mie;   e_mie = 1'b0;
            end else if (mret) begin
                e_mie = e_mpie;   e_mpie = 1'b1;
            end else if (csr_op != NONE) begin
                case (csr_addr)
                    MSTATUS:  begin e_mie = nxt[3]; e_mpie = nxt[7]; end
                    MTVEC:    e_mtvec    = nxt & 32'hFFFFFFFC;
                    MSCRATCH: e_mscratch = nxt;
                    MEPC:     e_mepc     = nxt & 32'hFFFFFFFC;
                    MCAUSE:   e_mcause   = nxt;
                    default:  ;
                endcase
            end
            saved;
            cmp("csr after edge", csr_rdata, csr_value(csr_addr));
        end
    endtask

    task idle;
        begin
            @(negedge clk);
            rst_n = 1'b1; trap_req = 1'b0; mret = 1'b0; csr_op = NONE;
        end
    endtask

    // CSR instruction using rs1
    task csr;
        input [1:0]  op;
        input [11:0] a;
        input [31:0] v;
        begin
            idle;
            csr_op = op; csr_addr = a; csr_imm = 1'b0;
            rs1_data = v; zimm = ~v[4:0];
            cycle;
        end
    endtask

    // CSR instruction using the 5-bit immediate
    task csri;
        input [1:0]  op;
        input [11:0] a;
        input [4:0]  v;
        begin
            idle;
            csr_op = op; csr_addr = a; csr_imm = 1'b1;
            zimm = v; rs1_data = 32'hFFFFFFFF;
            cycle;
        end
    endtask

    // Read a CSR and compare with a fixed value
    task expect_csr;
        input [11:0] a;
        input [31:0] v;
        begin
            idle;
            csr_addr = a;
            #1;
            cmp("csr fixed value", csr_rdata, v);
        end
    endtask

    task trap;
        input [31:0] cause;
        input [31:0] p;
        begin
            idle;
            trap_req = 1'b1; trap_cause = cause; trap_pc = p;
            cycle;
        end
    endtask

    task do_mret;
        begin
            idle;
            mret = 1'b1;
            cycle;
        end
    endtask

    initial begin
        $dumpfile("tb_rv32i_trap.vcd");
        $dumpvars(0, tb_rv32i_trap);
        tests = 0; errors = 0; seed = 1;
        rst_n = 0; trap_req = 1; trap_cause = 32'd2; trap_pc = 32'h40;
        mret = 0; csr_addr = MSTATUS; csr_op = NONE; csr_imm = 0;
        rs1_data = 0; zimm = 0;
        @(posedge clk);
        #1;
        reset_model;
        cmp("trap_take in reset", trap_take, 0);
        saved;

        // ---- Reset values ----
        expect_csr(MSTATUS,  32'h00001800);
        expect_csr(MISA,     32'h40000100);
        expect_csr(MTVEC,    VECTOR);
        expect_csr(MSCRATCH, 32'h00000000);
        expect_csr(MEPC,     32'h00000000);
        expect_csr(MCAUSE,   32'h00000000);
        expect_csr(MIE,      32'h00000000);
        expect_csr(MTVAL,    32'h00000000);
        expect_csr(MHARTID,  32'h00000000);

        // ---- Write, set and clear ----
        csr(WRITE, MSCRATCH, 32'h12345678);  expect_csr(MSCRATCH, 32'h12345678);
        csr(SET,   MSCRATCH, 32'h0000000F);  expect_csr(MSCRATCH, 32'h1234567F);
        csr(CLEAR, MSCRATCH, 32'h12000070);  expect_csr(MSCRATCH, 32'h0034560F);
        csri(WRITE, MSCRATCH, 5'h1A);        expect_csr(MSCRATCH, 32'h0000001A);
        csri(SET,   MSCRATCH, 5'h05);        expect_csr(MSCRATCH, 32'h0000001F);
        csri(CLEAR, MSCRATCH, 5'h11);        expect_csr(MSCRATCH, 32'h0000000E);

        // ---- Bits that must stay fixed ----
        csr(WRITE, MEPC,    32'hFFFFFFFF);   expect_csr(MEPC,    32'hFFFFFFFC);
        csr(WRITE, MTVEC,   32'h00000403);   expect_csr(MTVEC,   32'h00000400);
        csr(WRITE, MSTATUS, 32'hFFFFFFFF);   expect_csr(MSTATUS, 32'h00001888);
        csr(WRITE, MSTATUS, 32'h00000000);   expect_csr(MSTATUS, 32'h00001800);
        csr(WRITE, MISA,    32'hFFFFFFFF);   expect_csr(MISA,    32'h40000100);
        csr(WRITE, MIE,     32'hFFFFFFFF);   expect_csr(MIE,     32'h00000000);

        // ---- Trap, then return ----
        csri(SET, MSTATUS, 5'h08);           expect_csr(MSTATUS, 32'h00001808);
        trap(32'd11, 32'h00000128);          expect_csr(MSTATUS, 32'h00001880);
        expect_csr(MEPC,   32'h00000128);
        expect_csr(MCAUSE, 32'd11);
        csr(WRITE, MEPC, 32'h0000012C);      // handler skips the ecall
        do_mret;                             expect_csr(MSTATUS, 32'h00001888);
        expect_csr(MEPC,   32'h0000012C);

        // ---- Every cause ----
        trap(32'd0, 32'h00000100);  trap(32'd2, 32'h00000104);
        trap(32'd3, 32'h00000108);  trap(32'd4, 32'h0000010C);
        trap(32'd5, 32'h00000110);  trap(32'd6, 32'h00000114);
        trap(32'd7, 32'hFFFFFFFC);

        // ---- Reset clears everything ----
        csr(WRITE, MSCRATCH, 32'hFFFFFFFF);
        idle;
        rst_n = 1'b0;
        cycle;
        expect_csr(MSCRATCH, 32'h00000000);
        expect_csr(MTVEC,    VECTOR);

        // ---- Random, including several requests at once ----
        for (i = 0; i < 1000; i = i + 1) begin
            @(negedge clk);
            r = $random(seed);
            rst_n    = (r[5:0] != 6'd0);
            trap_req = (r[8:6] == 3'd0);
            mret     = (r[11:9] == 3'd0);
            csr_op   = r[13:12];
            csr_imm  = r[14];
            zimm     = r[19:15];
            case (r[23:20])
                4'd0, 4'd1, 4'd2:  csr_addr = MSTATUS;
                4'd3, 4'd4:        csr_addr = MTVEC;
                4'd5, 4'd6, 4'd7:  csr_addr = MSCRATCH;
                4'd8, 4'd9, 4'd10: csr_addr = MEPC;
                4'd11, 4'd12:      csr_addr = MCAUSE;
                4'd13:             csr_addr = MISA;
                4'd14:             csr_addr = MTVAL;
                default:           csr_addr = MHARTID;
            endcase
            rs1_data   = $random(seed);
            trap_cause = {28'd0, r[27:24]};
            r          = $random(seed);
            trap_pc    = {r[31:2], 2'b00};
            cycle;
        end

        $display("%0d tests, %0d errors", tests, errors);
        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
