// 32 x 32-bit register file: 2 async read ports, 1 sync write port
// x0 always reads as 0, async active-low reset

module rv32i_regfile (
    input wire          clk_i,      // Clock input
    input wire          rst_n_i,    // Active low reset input
    input wire          we_i,       // Write enable input
    input wire  [4:0]   rd_addr_i,  // Write address input
    input wire  [4:0]   rs1_addr_i, // Read address input 1
    input wire  [4:0]   rs2_addr_i, // Read address input 2
    input wire  [31:0]  rd_data_i,  // Write data input
    output wire [31:0]  rs1_data_o, // Read data output 1
    output wire [31:0]  rs2_data_o  // Read data output 2
);

    // Only x1..x31 need storage, x0 is always 0
    reg [31:0] registers [31:1];

    integer i;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            for (i = 1; i < 32; i = i + 1) begin
                registers[i] <= 32'b0;
            end
        end else if (we_i && (|rd_addr_i)) begin // Ignore writes to x0
            registers[rd_addr_i] <= rd_data_i;
        end
    end

    // Read data from registers, if address is 0, return 0
    assign rs1_data_o = (|rs1_addr_i) ? registers[rs1_addr_i] : 32'b0;
    assign rs2_data_o = (|rs2_addr_i) ? registers[rs2_addr_i] : 32'b0;

endmodule