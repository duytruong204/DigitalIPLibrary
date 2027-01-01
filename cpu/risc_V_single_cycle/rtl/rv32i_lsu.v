// RV32I load/store unit. Combinational, little-endian.
// Misaligned accesses are flagged and never reach memory.
module rv32i_lsu (
    input  wire [31:0] addr_i,        // Byte address from the ALU
    input  wire [31:0] store_data_i,  // rs2 data
    input  wire        mem_read_i,
    input  wire        mem_write_i,
    input  wire [2:0]  load_kind_i,   // LB 000, LH 001, LW 010, LBU 100, LHU 101
    input  wire [2:0]  store_kind_i,  // SB 000, SH 001, SW 010
    input  wire [31:0] dmem_rdata_i,  // Full word from memory
    output wire        lsu_en_o,      // Memory access enable
    output wire [3:0]  lsu_we_o,      // Byte write enables
    output wire [31:0] dmem_addr_o,   // Word-aligned address
    output wire [31:0] dmem_wdata_o,
    output wire [31:0] load_data_o,
    output wire        misaligned_o
);

    // ---------------- Access check ----------------
    // kind[1:0] is the size: 00 byte, 01 half, 10 word
    wire       access = mem_read_i | mem_write_i;
    wire [1:0] size   = mem_write_i ? store_kind_i[1:0] : load_kind_i[1:0];

    assign misaligned_o = access & ((size[0] & addr_i[0]) |
                                    (size[1] & (|addr_i[1:0])));
    assign lsu_en_o     = access & ~misaligned_o;
    assign dmem_addr_o  = {addr_i[31:2], 2'b00};

    // ---------------- Store align ----------------
    // Copy the data to every lane; the byte enables pick the lanes written
    reg [31:0] wdata;
    reg [3:0]  byte_en;

    always @(*) begin
        wdata   = store_data_i;
        byte_en = 4'b0000;  // invalid kind: write nothing
        case (store_kind_i)
            3'b000: begin  // SB
                wdata = {4{store_data_i[7:0]}};
                case (addr_i[1:0])
                    2'b00:   byte_en = 4'b0001;
                    2'b01:   byte_en = 4'b0010;
                    2'b10:   byte_en = 4'b0100;
                    default: byte_en = 4'b1000;
                endcase
            end
            3'b001: begin  // SH
                wdata   = {2{store_data_i[15:0]}};
                byte_en = addr_i[1] ? 4'b1100 : 4'b0011;
            end
            3'b010:  byte_en = 4'b1111;  // SW
            default: byte_en = 4'b0000;
        endcase
    end

    assign dmem_wdata_o = wdata;
    assign lsu_we_o     = byte_en & {4{mem_write_i & ~misaligned_o}};

    // ---------------- Lane select + sign/zero extend ----------------
    wire [15:0] half_sel = addr_i[1] ? dmem_rdata_i[31:16] : dmem_rdata_i[15:0];
    wire [7:0]  byte_sel = addr_i[0] ? half_sel[15:8]      : half_sel[7:0];

    reg [31:0] load_data;

    always @(*) begin
        case (load_kind_i)
            3'b000:  load_data = {{24{byte_sel[7]}},  byte_sel};  // LB
            3'b001:  load_data = {{16{half_sel[15]}}, half_sel};  // LH
            3'b010:  load_data = dmem_rdata_i;                    // LW
            3'b100:  load_data = {24'b0, byte_sel};               // LBU
            3'b101:  load_data = {16'b0, half_sel};               // LHU
            default: load_data = 32'b0;
        endcase
    end

    assign load_data_o = load_data;

endmodule