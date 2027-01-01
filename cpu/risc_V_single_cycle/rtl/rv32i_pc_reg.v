module rv32i_pc_reg (
    input wire          clk_i,      // Clock input
    input wire          rst_n_i,    // Active low reset input
    input wire          pc_en_i,    // PC enable input
    input wire  [31:0]  pc_next_i,  // Next PC value input
    output reg  [31:0]  pc_d_o,     // Next PC before register update
    output reg  [31:0]  pc_o        // Current PC value output
);

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            pc_o   <= 32'b0;
        end else if (pc_en_i) begin
            pc_o   <= pc_next_i;
        end
    end

    always @(*) begin
        if (!rst_n_i) begin // Reset PC to 0 on reset
            pc_d_o = 32'b0;
        end else if (pc_en_i) begin // Update PC with next value if enabled
            pc_d_o = pc_next_i;
        end else begin
            pc_d_o = pc_o; // Hold current PC value if not enabled
        end
    end

endmodule
