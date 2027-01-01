// RV32I program counter. Synchronous, active-low reset.
// pc_o   : 32 D flip-flops with synchronous reset (priority) and clock enable.
// pc_d_o : combinational copy of the flop's next value, for the instruction
//          BRAM address, so the instruction arrives together with its PC.
module rv32i_pc_reg #(
    parameter [31:0] RESET_PC = 32'h0000_0000
) (
    input  wire        clk_i,      // Clock
    input  wire        rst_n_i,    // Active-low, synchronous reset; priority over pc_en_i
    input  wire        pc_en_i,    // 1 = load pc_next_i, 0 = hold
    input  wire [31:0] pc_next_i,  // Next PC
    output wire [31:0] pc_d_o,     // Value pc_o loads at the next rising edge
    output reg  [31:0] pc_o        // Current PC
);

    // ---------------- PC flip-flops ----------------
    // Standard sync-reset + clock-enable template: maps to FF SR and CE pins
    always @(posedge clk_i) begin
        if (!rst_n_i)
            pc_o <= RESET_PC;
        else if (pc_en_i)
            pc_o <= pc_next_i;
    end

    // ---------------- Next value (combinational) ----------------
    // Same priority as the always block above: reset, enable, hold
    assign pc_d_o = !rst_n_i ? RESET_PC  :
                    pc_en_i  ? pc_next_i : pc_o;

endmodule