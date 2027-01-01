
// A adder module that computes the sum of two operands with carry input and output.
// The adder is parameterized by DATA_WIDTH, allowing for flexible operand sizes.
module cmm_adder #(
    parameter DATA_WIDTH = 32
)(
    input  wire [DATA_WIDTH-1:0]    a_i,        // First operand
    input  wire [DATA_WIDTH-1:0]    b_i,        // Second operand
    input  wire                     carry_i,    // Carry input
    output wire [DATA_WIDTH-1:0]    sum_o,      // Sum output
    output wire                     carry_o     // Carry output
);


    wire [DATA_WIDTH:0] g = a_i ^ b_i; // Generate signals (XOR for sum without carry)
    wire [DATA_WIDTH:0] p = a_i & b_i; // Propagate signals (AND for carry generation)
    wire [DATA_WIDTH:0] c;             // Carry signals

    assign c[0] = carry_i; // Initial carry input

    genvar i;

    generate
        for (i = 0; i < DATA_WIDTH; i = i + 1) begin : gen_carry
            assign c[i+1] = p[i] | (g[i] & c[i]); // Carry-out logic
        end
    endgenerate

    assign sum_o = g[DATA_WIDTH-1:0] ^ c[DATA_WIDTH-1:0]; // Final sum calculation
    assign carry_o = c[DATA_WIDTH]; // Final carry output

endmodule