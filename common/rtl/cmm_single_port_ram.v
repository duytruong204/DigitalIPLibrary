// Single-port RAM based on the Quartus template.
// A read during a write returns the NEW data.
module cmm_single_port_ram #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_WIDTH = 6,
    parameter INIT_FILE  = ""   // Optional hex file, one word per line
) (
    input  wire                  clk,
    input  wire                  en,    // 1 = access, 0 = hold q
    input  wire                  we,    // 1 = write
    input  wire [ADDR_WIDTH-1:0] addr,  // Word address
    input  wire [DATA_WIDTH-1:0] data,  // Write data
    output wire [DATA_WIDTH-1:0] q      // Read data
);

    reg [DATA_WIDTH-1:0] ram [2**ADDR_WIDTH-1:0];
    reg [ADDR_WIDTH-1:0] addr_reg;

    generate
        if (INIT_FILE != "") begin : gen_init
            initial $readmemh(INIT_FILE, ram);
        end
    endgenerate

    always @(posedge clk) begin
        if (en) begin
            if (we)
                ram[addr] <= data;
            addr_reg <= addr;
        end
    end

    assign q = ram[addr_reg];

endmodule


