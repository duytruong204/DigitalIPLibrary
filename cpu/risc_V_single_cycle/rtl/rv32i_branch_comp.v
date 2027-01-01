// RV32I branch comparator. Combinational.
// Compares rs1 with rs2; used only when pc_kind is branch.
module rv32i_branch_comp (
    input  wire [31:0] rs1_i,
    input  wire [31:0] rs2_i,
    input  wire [2:0]  branch_kind_i,   // BEQ 000, BNE 001, BLT 100, BGE 101, BLTU 110, BGEU 111
    output reg         branch_taken_o   // 1 = branch condition is true
);

    // rs1 - rs2 = rs1 + ~rs2 + 1
    wire [31:0] diff;
    wire        carry;   // 1 = no borrow, rs1 >= rs2 unsigned

    cmm_adder #(.DATA_WIDTH(32)) u_sub (
        .a_i     (rs1_i),
        .b_i     (~rs2_i),
        .carry_i (1'b1),
        .sum_o   (diff),
        .carry_o (carry)
    );

    wire equal         = ~(|diff);
    wire less_signed   = (rs1_i[31] ^ rs2_i[31]) ? rs1_i[31] : diff[31];
    wire less_unsigned = ~carry;

    always @(*) begin
        case (branch_kind_i)
            3'b000:  branch_taken_o =  equal;          // BEQ
            3'b001:  branch_taken_o = ~equal;          // BNE
            3'b100:  branch_taken_o =  less_signed;    // BLT
            3'b101:  branch_taken_o = ~less_signed;    // BGE
            3'b110:  branch_taken_o =  less_unsigned;  // BLTU
            3'b111:  branch_taken_o = ~less_unsigned;  // BGEU
            default: branch_taken_o = 1'b0;
        endcase
    end

endmodule
