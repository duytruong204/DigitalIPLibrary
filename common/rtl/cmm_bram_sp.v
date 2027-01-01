// 32-bit single-port block RAM.
// BYTE_WRITE = 1: four 8-bit RAMs with byte enables (data memory)
// BYTE_WRITE = 0: one 32-bit read-only RAM with INIT_FILE (instruction memory)
module cmm_bram_sp #(
    parameter ADDR_WIDTH = 10,  // Word address bits: 10 = 1024 words = 4 KiB
    parameter BYTE_WRITE = 1,
    parameter INIT_FILE  = "D:/MyProject/DigitalIPLibrary/cpu/risc_V_single_cycle/rtl/imem.hex"   // Used only when BYTE_WRITE = 0
) (
    input  wire        clk_i,    // Memory clock
    input  wire        en_i,     // 1 = access, 0 = hold rdata_o
    input  wire [3:0]  we_i,     // Byte write enables, bit n = byte lane n
    input  wire [31:0] addr_i,   // Byte address, bits [1:0] ignored
    input  wire [31:0] wdata_i,  // Write data
    output wire [31:0] rdata_o   // Read data, valid after the clock edge
);

    wire [ADDR_WIDTH-1:0] word_addr = addr_i[ADDR_WIDTH+1:2];

    genvar i;
    generate
        if (BYTE_WRITE) begin : gen_data
            for (i = 0; i < 4; i = i + 1) begin : gen_lane
                cmm_single_port_ram #(
                    .DATA_WIDTH (8),
                    .ADDR_WIDTH (ADDR_WIDTH)
                ) u_ram (
                    .clk  (clk_i),
                    .en   (en_i),
                    .we   (we_i[i]),
                    .addr (word_addr),
                    .data (wdata_i[i*8 +: 8]),
                    .q    (rdata_o[i*8 +: 8])
                );
            end
        end else begin : gen_instr
            cmm_single_port_rom #(
                .DATA_WIDTH (32),
                .ADDR_WIDTH (ADDR_WIDTH),
                .INIT_FILE  (INIT_FILE)
            ) u_ram (
                .clk  (clk_i),
                .addr (word_addr),
                .q    (rdata_o)
            );
        end
    endgenerate

endmodule