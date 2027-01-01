// Immediate Generator for RISC-V 32-bit Instructions
// This module extracts the immediate value from a given instruction based on the specified immediate type.
module rv32i_imm_gen (
    input  wire [31:0] instr_i,     // Instruction input
    input  wire [2:0]  imm_sel_i,   // Immediate selection input
    output reg  [31:0] imm_o        // Immediate output
);

    always @(*) begin
        case (imm_sel_i)
            3'b000: imm_o = {{20{instr_i[31]}}, instr_i[31:20]}; // I-type
            3'b001: imm_o = {{20{instr_i[31]}}, instr_i[31:25], instr_i[11:7]}; // S-type
            3'b010: imm_o = {{20{instr_i[31]}}, instr_i[31:12]}; // U-type
            3'b011: imm_o = {{12{instr_i[31]}}, instr_i[19:12], instr_i[20], instr_i[30:21], 1'b0}; // J-type
            3'b100: imm_o = {{20{instr_i[31]}}, instr_i[31:25], instr_i[11:7]}; // B-type
            default: imm_o = 32'b0; // Default case
        endcase
    end
    
endmodule