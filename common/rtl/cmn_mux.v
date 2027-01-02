// Purpose: Select one of N_INPUTS values based on select signal sel[SEL_WIDTH-1:0].
// Timing: Combinational logic, no clock required.

module cmn_mux #(
    parameter DATA_WIDTH = 32,
    parameter SEL_WIDTH  = 5,
    parameter N_INPUTS   = 2**SEL_WIDTH
) (
    input  wire [DATA_WIDTH*N_INPUTS-1:0] data_i,
    input  wire [SEL_WIDTH-1:0]           sel_i,
    output wire [DATA_WIDTH-1:0]          data_o
);

    // Internal 2D array to unpack the flattened input bus into N_INPUTS words
    wire [DATA_WIDTH-1:0] data_arr [0:N_INPUTS-1];

    // Slice the packed input bus into individual data words (pure wire routing)
    genvar i;
    generate
        for (i = 0; i < N_INPUTS; i = i + 1) begin : gen_slice
            assign data_arr[i] = data_i[i*DATA_WIDTH +: DATA_WIDTH];
        end
    endgenerate

    // Direct array indexing infers a clean single multi-input multiplexer
    assign data_o = data_arr[sel_i];

endmodule