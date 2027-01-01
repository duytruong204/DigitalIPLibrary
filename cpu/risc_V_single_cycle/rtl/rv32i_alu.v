// RV32I ALU. Combinational.
// alu_op_i = {alternate bit, funct3}; 4'b1111 = LUI (pass b_i)
module rv32i_alu (
    input  wire [31:0] a_i,         // First operand
    input  wire [31:0] b_i,         // Second operand
    input  wire [3:0]  alu_op_i,    // ALU operation code: ADD: 0000, SUB: 1000, SLL: 0001, SLT: 0010, SLTU: 0011, XOR: 0100, SRL: 0101, SRA: 1101, OR: 0110, AND: 0111, LUI: 1111
    output wire [31:0] alu_out_o    // ALU result
);

    wire alt = alu_op_i[3];

    // ---------------- Adder / subtractor ----------------
    // Subtract for SUB (alt = 1) and SLT/SLTU (funct3 = 01x).
    // Also 1 for SRA and LUI, which do not use the adder result.
    wire        do_sub = alt | (~alu_op_i[2] & alu_op_i[1]);
    wire [31:0] b_sel  = b_i ^ {32{do_sub}};
    wire [31:0] adder_out;
    wire        adder_carry;

    cmm_adder #(.DATA_WIDTH(32)) adder_inst (
        .a_i     (a_i),
        .b_i     (b_sel),
        .carry_i (do_sub),
        .sum_o   (adder_out),
        .carry_o (adder_carry)
    );

    // ---------------- Comparison ----------------
    wire less_signed   = (a_i[31] ^ b_i[31]) ? a_i[31] : adder_out[31];
    wire less_unsigned = ~adder_carry;

    // ---------------- Barrel shifter ----------------
    // Right shifter; SLL reverses the bits before and after.
    wire [4:0]  shamt = b_i[4:0];
    wire        fill  = alt & a_i[31];  // sign bit for SRA
    wire [31:0] a_rev;
    wire [31:0] sll_out;

    wire [31:0] sh_in = alu_op_i[2] ? a_i : a_rev;  // SRL/SRA : SLL
    wire [31:0] sh_1  = shamt[0] ? {fill, sh_in[31:1]}       : sh_in;
    wire [31:0] sh_2  = shamt[1] ? {{2{fill}},  sh_1[31:2]}  : sh_1;
    wire [31:0] sh_4  = shamt[2] ? {{4{fill}},  sh_2[31:4]}  : sh_2;
    wire [31:0] sh_8  = shamt[3] ? {{8{fill}},  sh_4[31:8]}  : sh_4;
    wire [31:0] sh_16 = shamt[4] ? {{16{fill}}, sh_8[31:16]} : sh_8;

    genvar i;
    generate
        for (i = 0; i < 32; i = i + 1) begin : gen_reverse  // wiring only
            assign a_rev[i]   = a_i[31-i];
            assign sll_out[i] = sh_16[31-i];
        end
    endgenerate

    // ---------------- AND / LUI ----------------
    wire [31:0] and_lui_out = alt ? b_i : (a_i & b_i);

    // ---------------- Output select ----------------
    reg [31:0] result;
    always @(*) begin
        case (alu_op_i[2:0])
            3'b000:  result = adder_out;               // ADD / SUB
            3'b001:  result = sll_out;                 // SLL
            3'b010:  result = {31'b0, less_signed};    // SLT
            3'b011:  result = {31'b0, less_unsigned};  // SLTU
            3'b100:  result = a_i ^ b_i;               // XOR
            3'b101:  result = sh_16;                   // SRL / SRA
            3'b110:  result = a_i | b_i;               // OR
            3'b111:  result = and_lui_out;             // AND / LUI
            default: result = 32'b0;
        endcase
    end

    assign alu_out_o = result;

endmodule