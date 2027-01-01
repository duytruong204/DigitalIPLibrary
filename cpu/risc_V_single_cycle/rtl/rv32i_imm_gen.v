// RV32I immediate generator. Combinational.
// Builds the 32-bit immediate from the instruction bits.
module rv32i_imm_gen (
    input  wire [31:0] instr_i,     // Current instruction
    input  wire [2:0]  imm_sel_i,   // 000 I, 001 S, 010 B, 011 U, 100 J
    output reg  [31:0] imm_o        // Sign-extended (I/S/B/J) or upper-placed (U) immediate
);

    always @(*) begin
        case (imm_sel_i)
            3'b000:  imm_o = {{20{instr_i[31]}}, instr_i[31:20]};                                  // I
            3'b001:  imm_o = {{20{instr_i[31]}}, instr_i[31:25], instr_i[11:7]};                   // S
            3'b010:  imm_o = {{19{instr_i[31]}}, instr_i[31], instr_i[7],
                              instr_i[30:25], instr_i[11:8], 1'b0};                                // B
            3'b011:  imm_o = {instr_i[31:12], 12'b0};                                              // U
            3'b100:  imm_o = {{11{instr_i[31]}}, instr_i[31], instr_i[19:12],
                              instr_i[20], instr_i[30:21], 1'b0};                                  // J
            default: imm_o = 32'b0;
        endcase
    end

endmodule
