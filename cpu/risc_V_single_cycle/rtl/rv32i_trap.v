// Trap unit, stage 2: trap entry, MRET and machine-mode CSRs.
// The control unit must reject illegal CSR accesses before they get here.
module rv32i_trap #(
    parameter TRAP_VECTOR = 32'h0000_0080      // reset value of mtvec
) (
    input  wire        clk_i,
    input  wire        rst_n_i,
    // trap entry
    input  wire        trap_req_i,
    input  wire [31:0] trap_cause_i,
    input  wire [31:0] trap_pc_i,
    output wire        trap_take_o,
    output wire [31:0] trap_vector_o,
    // trap return
    input  wire        mret_i,
    output wire [31:0] mepc_o,
    output wire [31:0] mcause_o,
    // CSR instructions
    input  wire [11:0] csr_addr_i,
    input  wire [1:0]  csr_op_i,               // 0 none, 1 write, 2 set, 3 clear
    input  wire        csr_imm_i,              // 1 = use zimm_i
    input  wire [31:0] rs1_data_i,
    input  wire [4:0]  zimm_i,
    output wire [31:0] csr_rdata_o,
    output wire        trapped_o
);
    localparam [11:0] MSTATUS  = 12'h300, MISA   = 12'h301, MTVEC  = 12'h305,
                      MSCRATCH = 12'h340, MEPC   = 12'h341, MCAUSE = 12'h342;

    reg        mie, mpie, trapped;
    reg [31:0] mtvec, mscratch, mepc, mcause;
    reg [31:0] rdata, wdata;

    wire [31:0] src = csr_imm_i ? {27'b0, zimm_i} : rs1_data_i;

    assign trap_take_o   = trap_req_i & rst_n_i;
    assign trap_vector_o = mtvec;
    assign mepc_o        = mepc;
    assign mcause_o      = mcause;
    assign csr_rdata_o   = rdata;
    assign trapped_o     = trapped;

    // ---------------- Read (old value) ----------------
    always @(*) begin
        case (csr_addr_i)
            MSTATUS:  rdata = {19'b0, 2'b11, 3'b0, mpie, 3'b0, mie, 3'b0};
            MISA:     rdata = 32'h4000_0100;   // RV32I
            MTVEC:    rdata = mtvec;
            MSCRATCH: rdata = mscratch;
            MEPC:     rdata = mepc;
            MCAUSE:   rdata = mcause;
            default:  rdata = 32'b0;           // all other supported CSRs
        endcase
    end

    // ---------------- New value ----------------
    always @(*) begin
        case (csr_op_i)
            2'd1:    wdata = src;
            2'd2:    wdata = rdata | src;
            2'd3:    wdata = rdata & ~src;
            default: wdata = rdata;
        endcase
    end

    // ---------------- State: reset, trap, MRET, CSR write ----------------
    always @(posedge clk_i) begin
        if (!rst_n_i) begin
            mie      <= 1'b0;
            mpie     <= 1'b0;
            mtvec    <= TRAP_VECTOR;
            mscratch <= 32'b0;
            mepc     <= 32'b0;
            mcause   <= 32'b0;
            trapped  <= 1'b0;
        end else if (trap_take_o) begin
            mepc     <= {trap_pc_i[31:2], 2'b00};
            mcause   <= trap_cause_i;
            mpie     <= mie;
            mie      <= 1'b0;
            trapped  <= 1'b1;
        end else if (mret_i) begin
            mie      <= mpie;
            mpie     <= 1'b1;
        end else if (csr_op_i != 2'd0) begin
            case (csr_addr_i)
                MSTATUS: begin
                    mie  <= wdata[3];
                    mpie <= wdata[7];
                end
                MTVEC:    mtvec    <= {wdata[31:2], 2'b00};
                MSCRATCH: mscratch <= wdata;
                MEPC:     mepc     <= {wdata[31:2], 2'b00};
                MCAUSE:   mcause   <= wdata;
                default:  ;                    // other CSRs ignore writes
            endcase
        end
    end
endmodule
