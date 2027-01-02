`timescale 1ns/1ps
// Runs all 41 official RISC-V programs (riscv-tests, rv32ui-p-*) on rv32i_core
// in one simulation. Verilog-2001.
//
//   +TEST=<name>  run only one program, for example +TEST=add
//   +TRACE        print every instruction
//
// Start the simulation in sim/build, or change HEX_DIR below.
// Each program ends by writing to TOHOST: 1 = pass, otherwise the failing test.
module tb_riscv_all;

    parameter HEX_DIR = "D:/MyProject/DigitalIPLibrary/cpu/risc_V_single_cycle/sw/riscv_tests/";   // keep the last /

    localparam [31:0] TOHOST = 32'h8000_1000;   // address of the result word
    localparam        WORDS  = 16384;           // 64 KiB per memory
    localparam        LIMIT  = 20000;           // clocks before a timeout

    reg         clk, rst_n, done, trace, ok;
    reg [127:0] only;

    wire [31:0] imem_addr, dmem_addr, dmem_wdata;
    wire        dmem_en;
    wire [3:0]  dmem_we;
    reg  [31:0] imem_rdata, dmem_rdata;
    wire        trap_req, trapped;
    wire [31:0] trap_cause, trap_pc, mepc, mcause;

    reg  [31:0] imem [0:16383];
    reg  [31:0] dmem [0:16383];
    reg  [31:0] last_pc;
    integer     i, clocks, tests, errors;

    rv32i_core #(.RESET_PC(32'h8000_0000), .TRAP_VECTOR(32'h8000_0004)) u_dut (
        .clk_i        (clk),
        .rst_n_i      (rst_n),
        .imem_addr_o  (imem_addr),
        .imem_rdata_i (imem_rdata),
        .dmem_en_o    (dmem_en),
        .dmem_we_o    (dmem_we),
        .dmem_addr_o  (dmem_addr),
        .dmem_wdata_o (dmem_wdata),
        .dmem_rdata_i (dmem_rdata),
        .dmem_fault_i (1'b0),
        .trap_req_o   (trap_req),
        .trap_cause_o (trap_cause),
        .trap_pc_o    (trap_pc),
        .trapped_o    (trapped),
        .mepc_o       (mepc),
        .mcause_o     (mcause)
    );

    always #5 clk = ~clk;

    // Instruction memory: rising edge. Data memory: falling edge.
    always @(posedge clk) begin
        imem_rdata <= imem[imem_addr[15:2]];
        last_pc    <= imem_addr;
    end

    always @(negedge clk) begin
        if (dmem_en) begin
            dmem_rdata <= dmem[dmem_addr[15:2]];
            if (dmem_we[0]) dmem[dmem_addr[15:2]][7:0]   <= dmem_wdata[7:0];
            if (dmem_we[1]) dmem[dmem_addr[15:2]][15:8]  <= dmem_wdata[15:8];
            if (dmem_we[2]) dmem[dmem_addr[15:2]][23:16] <= dmem_wdata[23:16];
            if (dmem_we[3]) dmem[dmem_addr[15:2]][31:24] <= dmem_wdata[31:24];
        end
    end

    // Watch the core at the end of each instruction
    always @(posedge clk) begin
        if (rst_n && !done) begin
            clocks = clocks + 1;
            if (trace)
                $display("pc=%h instr=%h trap=%b", last_pc, imem_rdata, trap_req);

            if ((^imem_addr) === 1'bx) begin
                $display("  the next PC is unknown (x) at pc=%h instr=%h",
                         last_pc, imem_rdata);
                done = 1'b1;
            end else if (imem_addr[31:16] != 16'h8000) begin
                $display("  jumped outside the program to %h at pc=%h instr=%h",
                         imem_addr, last_pc, imem_rdata);
                done = 1'b1;
            end else if (dmem_en && (dmem_addr[31:16] != 16'h8000)) begin
                $display("  data address %h is outside memory at pc=%h instr=%h",
                         dmem_addr, last_pc, imem_rdata);
                done = 1'b1;
            end else if (dmem_en && (dmem_we != 4'b0000) && (dmem_addr == TOHOST)) begin
                if (dmem_wdata == 32'd1)
                    ok = 1'b1;
                else if (mcause != 32'd11)
                    $display("  unexpected trap, mcause=%0d mepc=%h",
                             mcause, mepc);
                else
                    $display("  test number %0d", dmem_wdata >> 1);
                done = 1'b1;
            end else if (clocks >= LIMIT) begin
                $display("  timeout at pc=%h instr=%h", last_pc, imem_rdata);
                done = 1'b1;
            end
        end
    end

    // Load one program, reset the core and run until the program ends
    task run_test;
        input [127:0]  name;
        input [2047:0] hexfile;
        begin
            if ((only == 128'd0) || (only == name)) begin
                rst_n = 1'b0;
                @(negedge clk);
                #1;
                for (i = 0; i < WORDS; i = i + 1) begin
                    imem[i] = 32'd0;
                    dmem[i] = 32'd0;
                end
                $readmemh(hexfile, imem);
                $readmemh(hexfile, dmem);
                done = 1'b0; ok = 1'b0; clocks = 0;
                tests = tests + 1;
                if (imem[0] === 32'd0) begin
                    $display("  could not load %0s", hexfile);
                end else begin
                    for (i = 0; i < 3; i = i + 1) @(negedge clk);
                    rst_n = 1'b1;
                    while (!done) @(negedge clk);
                    rst_n = 1'b0;
                end
                if (ok) begin
                    $display("PASS %0s (%0d clocks)", name, clocks);
                end else begin
                    errors = errors + 1;
                    $display("FAIL %0s", name);
                end
            end
        end
    endtask

    initial begin
        clk = 1'b0; rst_n = 1'b0; done = 1'b0; ok = 1'b0; trace = 1'b0;
        clocks = 0; tests = 0; errors = 0; only = 128'd0;
        if ($test$plusargs("TRACE")) trace = 1'b1;
        if (!$value$plusargs("TEST=%s", only)) only = 128'd0;

        run_test("simple", {HEX_DIR, "simple.hex"});
        run_test("add",    {HEX_DIR, "add.hex"});
        run_test("addi",   {HEX_DIR, "addi.hex"});
        run_test("and",    {HEX_DIR, "and.hex"});
        run_test("andi",   {HEX_DIR, "andi.hex"});
        run_test("auipc",  {HEX_DIR, "auipc.hex"});
        run_test("beq",    {HEX_DIR, "beq.hex"});
        run_test("bge",    {HEX_DIR, "bge.hex"});
        run_test("bgeu",   {HEX_DIR, "bgeu.hex"});
        run_test("blt",    {HEX_DIR, "blt.hex"});
        run_test("bltu",   {HEX_DIR, "bltu.hex"});
        run_test("bne",    {HEX_DIR, "bne.hex"});
        run_test("fence",  {HEX_DIR, "fence.hex"});
        run_test("jal",    {HEX_DIR, "jal.hex"});
        run_test("jalr",   {HEX_DIR, "jalr.hex"});
        run_test("lb",     {HEX_DIR, "lb.hex"});
        run_test("lbu",    {HEX_DIR, "lbu.hex"});
        run_test("ld_st",  {HEX_DIR, "ld_st.hex"});
        run_test("lh",     {HEX_DIR, "lh.hex"});
        run_test("lhu",    {HEX_DIR, "lhu.hex"});
        run_test("lui",    {HEX_DIR, "lui.hex"});
        run_test("lw",     {HEX_DIR, "lw.hex"});
        run_test("or",     {HEX_DIR, "or.hex"});
        run_test("ori",    {HEX_DIR, "ori.hex"});
        run_test("sb",     {HEX_DIR, "sb.hex"});
        run_test("sh",     {HEX_DIR, "sh.hex"});
        run_test("sll",    {HEX_DIR, "sll.hex"});
        run_test("slli",   {HEX_DIR, "slli.hex"});
        run_test("slt",    {HEX_DIR, "slt.hex"});
        run_test("slti",   {HEX_DIR, "slti.hex"});
        run_test("sltiu",  {HEX_DIR, "sltiu.hex"});
        run_test("sltu",   {HEX_DIR, "sltu.hex"});
        run_test("sra",    {HEX_DIR, "sra.hex"});
        run_test("srai",   {HEX_DIR, "srai.hex"});
        run_test("srl",    {HEX_DIR, "srl.hex"});
        run_test("srli",   {HEX_DIR, "srli.hex"});
        run_test("st_ld",  {HEX_DIR, "st_ld.hex"});
        run_test("sub",    {HEX_DIR, "sub.hex"});
        run_test("sw",     {HEX_DIR, "sw.hex"});
        run_test("xor",    {HEX_DIR, "xor.hex"});
        run_test("xori",   {HEX_DIR, "xori.hex"});

        $display("%0d tests, %0d errors", tests, errors);
        if (tests == 0)       $display("TESTS FAILED: no test has that name");
        else if (errors == 0) $display("ALL TESTS PASSED");
        else                  $display("TESTS FAILED: %0d", errors);
        $finish;
    end
endmodule
