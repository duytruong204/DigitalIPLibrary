---
glean_provenance: {"generation_id":"dc507ee62fd843339bfd414d1dbcd9e5.1","generated_at":"2027-01-02T12:29:57Z","model":"Glean Assistant 578.121"}
---
# RV32I Single-Cycle CPU: RTL Specification

Reference specification for the implemented Verilog-2001 single-cycle RV32I processor core with machine-mode trap handling, CSR support, and SoC IO peripherals.

## At a Glance

| Property | Specification |
| --- | --- |
| ISA | RV32I base integer (40) + Zicsr (6) + `MRET` (1) = 47 instructions |
| Excluded extensions | M, C, A, F/D, interrupts |
| Privilege mode | Machine mode (M-mode) only |
| Execution model | Single-issue, single-cycle, in-order |
| HDL | Verilog-2001 |
| Reset | `rst_n_i`, synchronous, active-low; loads `RESET_PC` parameter |
| Memories | External single-port BRAM (`cmn_bram_sp`), 1-edge read latency |
| Clocking | Instruction BRAM, PC, regfile, CSRs on `posedge clk`; data BRAM and IO on `negedge clk` |
| Top-level wrappers | `rv32i_core` (CPU core), `rv32i_top` (trap test top), `soc_top` (FPGA SoC top) |

## 1. Scope and Design Contract

This design executes the full 32-bit RV32I base integer instruction set alongside six Zicsr instructions and `MRET` for synchronous trap handling. Arithmetic, logical, load/store, branch, jump, upper-immediate, and `FENCE` instructions execute directly in the datapath. `ECALL`, `EBREAK`, illegal instructions, and alignment/access faults raise a synchronous trap handled by `rv32i_trap`.

### Architectural Rules

* One instruction is fetched, decoded, executed, and retired per clock cycle.
* 32 integer registers (`x0` to `x31`), 32 bits wide. `x0` always reads as `0` and ignores writes.
* `rst_n_i` is synchronous and active-low. Asserting `rst_n_i = 0` at a rising clock edge sets `PC` to `RESET_PC` (a 32-bit parameter, not an input port) and suppresses all register and memory writes.
* Instruction targets and data accesses must be naturally aligned. Misaligned accesses trap and leave all architectural state unchanged.
* `FENCE` is implemented as a no-op because the memory system is in-order with no cache or device reordering effects.
* Traps are synchronous only; timer, software, and external interrupts are not supported.
* All base instructions are 32 bits and use little-endian byte order at the memory interface.

### Repository Layout

```
rtl/
  common/   cmn_adder.v, cmn_bram_sp.v, cmn_mux.v
  rv32i/    rv32i_core.v, rv32i_pc_reg.v, rv32i_alu.v, ...
  gpio/     gpio_top.v
  uart/     uart_top.v, uart_tx.v, uart_rx.v
  timer/    timer_top.v
  soc/      soc_top.v, soc_bus.v
```

### Naming Conventions

| Category | Rule | Example |
| --- | --- | --- |
| Input port | Suffix `_i` | `pc_next_i` |
| Output port | Suffix `_o` | `pc_o` |
| Internal wire | No suffix | `pc_next` |
| Parameter | Upper case | `RESET_PC` |
| Core module | `<ip>_<function>`, one module per file | `rv32i_alu` in `rv32i_alu.v` |
| Shared module | `cmn_<function>` (IP-agnostic, used by 2+ IPs) | `cmn_adder` |
| Instance | Prefix `u_` | `u_pc_reg` |

Common abbreviations: `clk` (clock), `rst_n` (active-low reset), `en` (enable), `we` (write enable), `addr` (address), `rdata`/`wdata` (read/write data), `sel` (select). Port names do not carry an IP prefix; module names do to avoid namespace collisions with other IPs (`uart_`, `spi_`, etc.).

Throughout this spec, tables and prose refer to wire names (without `_i`/`_o`) unless describing a module port.

## 2. Core Architecture and Datapath

### Top-Level Datapath Diagram

![rv32i_datapath.png](rv32i_datapath.png)

Diagram legend: solid lines carry data, dashed lines carry control, dots indicate net branches (crossings without dots do not connect), purple ports are `clk_i` and `rst_n_i`, and grey blocks sit outside `rv32i_core`. All ports sharing the same name connect to the same net.

### Key Datapath Decisions

* Direct register addressing: `rs1_addr_i = instr[19:15]`, `rs2_addr_i = instr[24:20]`, and `rd_addr_i = instr[11:7]` are wired directly from `instr`. When a format reuses those bits for an immediate, unused read data is ignored and `rf_we` blocks unwanted writes.
* Dedicated branch comparator: branches need both a comparison and `PC + imm` in the same cycle. `rv32i_branch_comp` evaluates the branch condition so `rv32i_alu` stays free to compute the target address.
* Dedicated `PC + 4` adder: `JAL` and `JALR` need both the jump target and the link value `PC + 4` in the same cycle. `u_pc_plus4` (a `cmn_adder` instance inside `rv32i_next_pc`) computes `PC + 4`. Clearing bit 0 of the ALU target satisfies `JALR` without affecting even branch or `JAL` targets.
* `PASS_B` for `LUI`: `LUI` has no `rs1` field, so `rs1_addr_i` points to an unrelated register. The ALU uses `PASS_B` (`alu_out_o = b_i`) rather than `ADD`.

### Cycle Timing (External BRAM)

Because BRAM returns read data after a clock edge rather than combinationally, instruction memory uses `clk` and data memory uses `~clk` to preserve single-cycle execution:

| Phase | Activity |
| --- | --- |
| Rising edge of `clk` | `pc` loads `pc_d` and instruction BRAM reads `pc_d`, so `instr` arrives aligned with `pc` |
| First half cycle | Decode, register read, ALU calculation, store alignment, and byte write enables settle |
| Falling edge of `clk` | Data BRAM (or IO peripheral) reads or writes on `posedge (~clk)` |
| Second half cycle | `rv32i_lsu` selects the byte/halfword lane, extends load data, and drives writeback |
| Next rising edge | `rd`, `pc`, and CSRs update |

BRAM integration rules:

* Use single-edge read latency with any extra output register disabled.
* Index word arrays with `addr_i[31:2]` (limited to BRAM depth).
* Timing tradeoff: the instruction-read-to-data-address path and the load-return path must each fit within half a clock cycle.

### Datapath Muxes

| Select signal | 0 | 1 | 2 | 3 |
| --- | --- | --- | --- | --- |
| `alu_src_a` | `rs1` | `pc` | — | — |
| `alu_src_b` | `rs2` | `imm` | — | — |
| `result_sel` | `alu_result` | `load_data` | `pc_plus4` | `csr_rdata` |
| `pc_kind` | sequential | branch | jump (`JAL`, `JALR`) | `MRET` |
| `{is_mret, tgt_sel}` (inside `rv32i_next_pc`) | `pc_plus4` | `alu_result` with bit 0 cleared | `mepc` | never selected |

`rv32i_next_pc` drives `tgt_sel = 1` for a jump or a taken branch (`pc_kind = 1` and `branch_taken = 1`), and `is_mret = 1` when `pc_kind = 3`.

### Commit Control and Next-PC Priority

| Signal | Source | Destination | Logic |
| --- | --- | --- | --- |
| `rf_we` | `rv32i_commit` | `rv32i_regfile.we_i` | `reg_write & ~trap_req & rst_n` |
| `pc_en` | `rv32i_commit` | `rv32i_pc_reg.pc_en_i` | `~trap_req \| trap_take` |
| `target_misaligned` | `rv32i_next_pc` | `rv32i_commit` | `target[1:0] != 0` |

`rv32i_trap` accepts every trap in the same cycle, so `pc_en` remains `1` in this core (it would only stall if `trap_take` were held `0`). `rv32i_pc_reg` gives `rst_n_i = 0` priority over `pc_en_i`.

Next-PC priority (highest to lowest):

1. Reset (`rst_n_i = 0`): `RESET_PC`
2. Trap (`trap_take = 1`): `trap_vector` (`mtvec`)
3. Taken branch or jump (`JAL`/`JALR`): `alu_result` with bit 0 cleared
4. `MRET`: `mepc`
5. Default: `PC + 4`

### Module Split

The core instantiates `rv32i_pc_reg`, `rv32i_control_unit`, `rv32i_imm_gen`, `rv32i_regfile`, `rv32i_alu`, `rv32i_branch_comp`, `rv32i_lsu`, `rv32i_commit`, `rv32i_next_pc`, and `rv32i_trap`, plus three `cmn_mux` instances directly in `rv32i_core` (`u_mux_a`, `u_mux_b`, `u_mux_wb`). Decode and control are purely combinational; state lives only in `rv32i_pc_reg`, `rv32i_regfile`, and the CSRs in `rv32i_trap`.

## 3. Core Boundary and Key Building Blocks

### `rv32i_core` Parameters and Ports

Parameters: `RESET_PC` (reset address of `PC`) and `TRAP_VECTOR` (reset value of `mtvec`).

| Port | Direction | Connects to |
| --- | --- | --- |
| `clk_i`, `rst_n_i` | in | Clock and synchronous active-low reset |
| `imem_addr_o[31:0]` | out | Instruction BRAM address (`pc_d`) |
| `imem_rdata_i[31:0]` | in | Instruction BRAM read data |
| `dmem_en_o`, `dmem_we_o[3:0]` | out | Data BRAM/bus enable and byte write enables |
| `dmem_addr_o[31:0]`, `dmem_wdata_o[31:0]` | out | Word-aligned data address and replicated store data |
| `dmem_rdata_i[31:0]` | in | Data BRAM/bus read data |
| `dmem_fault_i` | in | External access fault (tied to `0` with BRAM) |
| `trap_req_o`, `trap_cause_o[31:0]`, `trap_pc_o[31:0]` | out | Testbench visibility for the current instruction |
| `trapped_o` | out | Latched trap flag (drives LED on `rv32i_top`) |
| `mcause_o[31:0]` | out | CSR `mcause` |
| `mepc_o[31:0]` | out | CSR `mepc` |

Note on `rv32i_top` pin-name mapping: `rv32i_top` preserves legacy pin names that do not match the identically named `rv32i_core` ports:

| `rv32i_top` pin | Connected `rv32i_core` port | Meaning |
| --- | --- | --- |
| `trap_req_o` (LED) | `trapped_o` | Stays `1` after first trap until reset |
| `trap_cause_o[31:0]` | `mcause_o[31:0]` | Saved `mcause` CSR |
| `trap_pc_o[31:0]` | `mepc_o[31:0]` | Saved `mepc` CSR |

The `rv32i_core` ports `trap_req_o`, `trap_cause_o`, and `trap_pc_o` are left unconnected in `rv32i_top` and used only in testbenches.

### PC Register (`rv32i_pc_reg`)

```verilog
module rv32i_pc_reg #(
    parameter RESET_PC = 32'h0000_0000
) (
    input  wire        clk_i,
    input  wire        rst_n_i,   // active-low, synchronous
    input  wire        pc_en_i,
    input  wire [31:0] pc_next_i,
    output wire [31:0] pc_d_o,    // drives imem_addr_o
    output reg  [31:0] pc_o
);
    assign pc_d_o = !rst_n_i ? RESET_PC  :
                    pc_en_i  ? pc_next_i : pc_o;

    always @(posedge clk_i)
        pc_o <= pc_d_o;
endmodule
```

Instantiation in `rv32i_core`:

```verilog
rv32i_pc_reg #(.RESET_PC(RESET_PC)) u_pc_reg (
    .clk_i     (clk_i),
    .rst_n_i   (rst_n_i),
    .pc_en_i   (pc_en),
    .pc_next_i (pc_next),
    .pc_d_o    (pc_d),
    .pc_o      (pc)
);

assign imem_addr_o = pc_d;
```

### Shared Mux (`cmn_mux`)

Verilog-2001 lacks array ports, so all mux inputs are packed into one vector with input `0` in the least significant bits.

```verilog
module cmn_mux #(
    parameter DATA_WIDTH = 32,   // bits per input
    parameter SEL_WIDTH  = 1,    // select bits: 2**SEL_WIDTH must be >= N_INPUTS
    parameter N_INPUTS   = 2     // number of inputs
) (
    input  wire [N_INPUTS*DATA_WIDTH-1:0] data_i,   // {d[N_INPUTS-1], ..., d[1], d[0]}
    input  wire [SEL_WIDTH-1:0]           sel_i,
    output reg  [DATA_WIDTH-1:0]          data_o
);
    integer i;

    always @(*) begin
        data_o = {DATA_WIDTH{1'b0}};
        for (i = 0; i < N_INPUTS; i = i + 1)
            if (sel_i == i)
                data_o = data_i[i*DATA_WIDTH +: DATA_WIDTH];
    end
endmodule
```

All five datapath mux instances:

| Mux | Parent module | `N_INPUTS` | `SEL_WIDTH` | `data_i` (MSB to LSB) | `sel_i` |
| --- | --- | --- | --- | --- | --- |
| `u_mux_a` | `rv32i_core` | 2 | 1 | `{pc, rs1}` | `alu_src_a` |
| `u_mux_b` | `rv32i_core` | 2 | 1 | `{imm, rs2}` | `alu_src_b` |
| `u_mux_wb` | `rv32i_core` | 4 | 2 | `{csr_rdata, pc_plus4, load_data, alu_result}` | `result_sel` |
| `u_mux_pc` | `rv32i_next_pc` | 4 | 2 | `{32'b0, mepc_i, jump_target, pc_plus4_o}` | `{is_mret, tgt_sel}` |
| `u_mux_tr` | `rv32i_next_pc` | 2 | 1 | `{trap_vector_i, target}` | `trap_take_i` |

Instantiations in `rv32i_core`:

```verilog
// ALU input A: 0 = rs1, 1 = pc
cmn_mux #(.DATA_WIDTH(32), .SEL_WIDTH(1), .N_INPUTS(2)) u_mux_a (
    .data_i ({pc, rs1}),
    .sel_i  (alu_src_a),
    .data_o (alu_a)
);

// ALU input B: 0 = rs2, 1 = imm
cmn_mux #(.DATA_WIDTH(32), .SEL_WIDTH(1), .N_INPUTS(2)) u_mux_b (
    .data_i ({imm, rs2}),
    .sel_i  (alu_src_b),
    .data_o (alu_b)
);

// Writeback: 0 = ALU, 1 = load data, 2 = PC + 4, 3 = CSR (old value)
cmn_mux #(.DATA_WIDTH(32), .SEL_WIDTH(2), .N_INPUTS(4)) u_mux_wb (
    .data_i ({csr_rdata, pc_plus4, load_data, alu_result}),
    .sel_i  (result_sel),
    .data_o (wb_data)
);
```

Rules when modifying muxes: list inputs in reverse order (last item in `{ }` is input `0`), match every input width exactly to `DATA_WIDTH`, and set `SEL_WIDTH` manually (`1` for 2 inputs, `2` for 3–4, `3` for 5–8). Index arithmetic uses constants only and infers no adders/multipliers.

## 4. Instruction Set Reference

### Programmer-Visible State and Fields

* `PC`: current instruction address; sequential next PC is `PC + 4`.
* `x[0:31]`: 32-bit integer registers. `x0` is hardwired to `0`; `x1` is the conventional link register, treated identically to other nonzero registers by hardware.
* Instruction fields: `opcode = instr[6:0]`, `rd = instr[11:7]`, `funct3 = instr[14:12]`, `rs1 = instr[19:15]`, `rs2 = instr[24:20]`, `funct7 = instr[31:25]`.

### Immediate Construction

All immediates except U-format are sign-extended to 32 bits. Concatenations are MSB to LSB.

| Format | Used by | Unextended bit layout |
| --- | --- | --- |
| I | Loads, `JALR`, immediate ALU ops | `instr[31:20]` (12-bit signed) |
| S | Stores | `{instr[31:25], instr[11:7]}` (12-bit signed) |
| B | Conditional branches | `{instr[31], instr[7], instr[30:25], instr[11:8], 1'b0}` (13-bit signed, even) |
| U | `LUI`, `AUIPC` | `{instr[31:12], 12'b0}` |
| J | `JAL` | `{instr[31], instr[19:12], instr[20], instr[30:21], 1'b0}` (21-bit signed, even) |

Shift-immediate instructions use `instr[24:20]` as the 5-bit shift amount (`shamt`). Required upper bits `instr[31:25]`: `0000000` for `SLLI`/`SRLI`, `0100000` for `SRAI`.

### RV32I Base Instructions (40)

Notation: `sext` = sign-extend, `zext` = zero-extend, `M[addr]` = memory, `addr = x[rs1] + sext(imm)`.

#### Loads and Stores (8)

| Instruction | Encoding | Architectural action |
| --- | --- | --- |
| `LB` | LOAD, `funct3=000` | `rd = sext(M8[addr])` |
| `LH` | LOAD, `funct3=001` | `rd = sext(M16[addr])` |
| `LW` | LOAD, `funct3=010` | `rd = M32[addr]` |
| `LBU` | LOAD, `funct3=100` | `rd = zext(M8[addr])` |
| `LHU` | LOAD, `funct3=101` | `rd = zext(M16[addr])` |
| `SB` | STORE, `funct3=000` | `M8[addr] = x[rs2][7:0]` |
| `SH` | STORE, `funct3=001` | `M16[addr] = x[rs2][15:0]` |
| `SW` | STORE, `funct3=010` | `M32[addr] = x[rs2]` |

Byte enables are derived from `addr[1:0]`, and store data is replicated across byte lanes. Natural alignment is enforced; misaligned loads trap with cause `4` and misaligned stores with cause `6`.

#### Register-Register ALU Operations (10)

All use the OP opcode and write `rd`.

| Instruction | `funct3` | `funct7` | Action |
| --- | --- | --- | --- |
| `ADD` | `000` | `0000000` | `x[rs1] + x[rs2]` |
| `SUB` | `000` | `0100000` | `x[rs1] - x[rs2]` |
| `SLL` | `001` | `0000000` | `x[rs1] << x[rs2][4:0]` |
| `SLT` | `010` | `0000000` | signed `x[rs1] < x[rs2]` ? 1 : 0 |
| `SLTU` | `011` | `0000000` | unsigned `x[rs1] < x[rs2]` ? 1 : 0 |
| `XOR` | `100` | `0000000` | `x[rs1] ^ x[rs2]` |
| `SRL` | `101` | `0000000` | logical right shift by `x[rs2][4:0]` |
| `SRA` | `101` | `0100000` | arithmetic right shift by `x[rs2][4:0]` |
| `OR` | `110` | `0000000` | `x[rs1] \| x[rs2]` |
| `AND` | `111` | `0000000` | `x[rs1] & x[rs2]` |

#### Immediate ALU Operations (9)

All use the OP-IMM opcode and write `rd`.

| Instruction | `funct3` | Upper bits `instr[31:25]` | Action |
| --- | --- | --- | --- |
| `ADDI` | `000` | — | `x[rs1] + sext(imm)` |
| `SLTI` | `010` | — | signed `x[rs1] < sext(imm)` ? 1 : 0 |
| `SLTIU` | `011` | — | unsigned `x[rs1] < sext(imm)` ? 1 : 0 |
| `XORI` | `100` | — | `x[rs1] ^ sext(imm)` |
| `ORI` | `110` | — | `x[rs1] \| sext(imm)` |
| `ANDI` | `111` | — | `x[rs1] & sext(imm)` |
| `SLLI` | `001` | `0000000` | `x[rs1] << shamt` |
| `SRLI` | `101` | `0000000` | logical right shift by `shamt` |
| `SRAI` | `101` | `0100000` | arithmetic right shift by `shamt` |

`SLTIU` compares `x[rs1]` against the sign-extended 12-bit immediate interpreted as an unsigned 32-bit value.

#### Branches (6)

All use the BRANCH opcode. If true, `next_pc = PC + sext(B-imm)`; else `PC + 4`.

| Instruction | `funct3` | Condition |
| --- | --- | --- |
| `BEQ` | `000` | `x[rs1] == x[rs2]` |
| `BNE` | `001` | `x[rs1] != x[rs2]` |
| `BLT` | `100` | signed `x[rs1] < x[rs2]` |
| `BGE` | `101` | signed `x[rs1] >= x[rs2]` |
| `BLTU` | `110` | unsigned `x[rs1] < x[rs2]` |
| `BGEU` | `111` | unsigned `x[rs1] >= x[rs2]` |

#### Jumps and Upper-Immediate Operations (4)

| Instruction | Encoding | Action |
| --- | --- | --- |
| `JAL` | JAL opcode | `rd = PC + 4`; `next_pc = PC + sext(J-imm)` |
| `JALR` | JALR opcode, `funct3=000` | `rd = PC + 4`; `next_pc = (x[rs1] + sext(I-imm)) & 32'hffff_fffe` |
| `LUI` | LUI opcode | `rd = U-imm` |
| `AUIPC` | AUIPC opcode | `rd = PC + U-imm` |

Targets with bit 1 set (`target[1:0] != 0` after clearing bit 0 for `JALR`) trap with cause `0`.

#### Memory Ordering and Environment (3)

| Instruction | Encoding | Behavior |
| --- | --- | --- |
| `FENCE` | MISC-MEM, `funct3=000` | No-op (in-order memory system) |
| `ECALL` | SYSTEM, `funct3=000`, `imm[11:0]=0` | Synchronous trap, cause `11` (M-mode environment call) |
| `EBREAK` | SYSTEM, `funct3=000`, `imm[11:0]=1` | Synchronous trap, cause `3` (breakpoint) |

### Zicsr and Trap-Return Instructions (7)

All use the SYSTEM opcode (`1110011`). The CSR address is `instr[31:20]`, and `zimm` is `instr[19:15]` zero-extended to 32 bits.

| Instruction | `funct3` | Operation |
| --- | --- | --- |
| `CSRRW rd, csr, rs1` | `001` | `rd = csr`; `csr = rs1` |
| `CSRRS rd, csr, rs1` | `010` | `rd = csr`; `csr = csr \| rs1` |
| `CSRRC rd, csr, rs1` | `011` | `rd = csr`; `csr = csr & ~rs1` |
| `CSRRWI rd, csr, zimm` | `101` | `rd = csr`; `csr = zimm` |
| `CSRRSI rd, csr, zimm` | `110` | `rd = csr`; `csr = csr \| zimm` |
| `CSRRCI rd, csr, zimm` | `111` | `rd = csr`; `csr = csr & ~zimm` |
| `MRET` (`0x30200073`) | `000` | `pc = mepc`; restore `MIE` from `MPIE` |

CSR rules:

* `rd` always receives the previous CSR value.
* For set/clear (`CSRRS`, `CSRRC`, `CSRRSI`, `CSRRCI`), no CSR write occurs when `instr[19:15] = 0`.
* `CSRRW` and `CSRRWI` always write the CSR.
* A CSR instruction is illegal (cause `2`) if the address is unsupported or if it attempts to write a read-only CSR (`instr[31:30] = 11`). `sysop` stays `0` for all seven instructions.

### Control Signal Encodings and Matrix

| Signal | Encoding |
| --- | --- |
| `imm_sel` | `0` I, `1` S, `2` B, `3` U, `4` J |
| `load_kind` | Matches `funct3`: `0` `LB`, `1` `LH`, `2` `LW`, `4` `LBU`, `5` `LHU` |
| `store_kind` | Matches `funct3[1:0]`: `0` `SB`, `1` `SH`, `2` `SW` |
| `branch_kind` | Matches `funct3`: `0` `BEQ`, `1` `BNE`, `4` `BLT`, `5` `BGE`, `6` `BLTU`, `7` `BGEU` |
| `sysop` | `0` none, `1` `ECALL`, `2` `EBREAK` |
| `result_sel` | `0` ALU, `1` load data, `2` `PC + 4`, `3` CSR |
| `pc_kind` | `0` sequential, `1` branch, `2` jump, `3` `MRET` |
| `csr_op` | `0` none, `1` write, `2` set, `3` clear |

ALU operation encodings (`alu_op[3:0]`):

| Code | Operation | Code | Operation |
| --- | --- | --- | --- |
| `0000` | `ADD` | `0101` | `SRL` |
| `1000` | `SUB` | `1101` | `SRA` |
| `0001` | `SLL` | `0110` | `OR` |
| `0010` | `SLT` | `0111` | `AND` |
| `0011` | `SLTU` | `1111` | `PASS_B` (`alu_out_o = b_i`) |
| `0100` | `XOR` | other | unused |

For R-type ALU ops, `alu_op = {instr[30], funct3}`. For I-type ALU ops, bit 3 uses `instr[30]` only for right shifts (`funct3 = 101`); otherwise bit 3 is `0` because `instr[30]` belongs to the immediate.

Per-instruction control summary:

| Instruction class | `reg_write` | ALU inputs / op | Memory | Writeback | Next PC |
| --- | --- | --- | --- | --- | --- |
| Register ALU | 1 | `rs1`, `rs2`, decoded op | none | ALU | `PC + 4` |
| Immediate ALU | 1 | `rs1`, I-imm / shamt, decoded op | none | ALU | `PC + 4` |
| Load | 1 | `rs1`, I-imm, `ADD` | read | load data | `PC + 4` |
| Store | 0 | `rs1`, S-imm, `ADD` | write | none | `PC + 4` |
| Branch | 0 | `pc`, B-imm, `ADD` (`rv32i_branch_comp` checks `rs1`, `rs2`) | none | none | target if taken, else `PC + 4` |
| `JAL` | 1 | `pc`, J-imm, `ADD` | none | `PC + 4` | target |
| `JALR` | 1 | `rs1`, I-imm, `ADD` | none | `PC + 4` | target (bit 0 cleared) |
| `LUI` | 1 | U-imm on B, `PASS_B` | none | ALU | `PC + 4` |
| `AUIPC` | 1 | `pc`, U-imm, `ADD` | none | ALU | `PC + 4` |
| `FENCE` | 0 | none | no-op | none | `PC + 4` |
| `ECALL`/`EBREAK` | 0 | none | none | none | `trap_vector` |
| CSR (legal) | 1 | none | none | old CSR | `PC + 4` |
| CSR (illegal) | 0 | none | none | none | `trap_vector` |
| `MRET` | 0 | none | none | none | `mepc` |

## 5. Module Reference

### Core and Common Module Summary

| Module | Role | Type |
| --- | --- | --- |
| `rv32i_pc_reg` | Holds current `PC`, drives `pc_d` to instruction BRAM | Sequential |
| `rv32i_control_unit` | Decodes `instr` into control signals | Combinational |
| `rv32i_imm_gen` | Constructs I/S/B/U/J 32-bit immediates | Combinational |
| `rv32i_regfile` | 32×32 register file (`x0` hardwired to `0`) | 2 comb read, 1 sync write |
| `rv32i_alu` | 11 integer, shift, compare, logic, and `PASS_B` ops | Combinational |
| `rv32i_branch_comp` | Signed/unsigned/equality comparison for branches | Combinational |
| `rv32i_next_pc` | Computes `PC + 4`, selects next PC, checks alignment | Combinational |
| `rv32i_lsu` | Store alignment, byte enables, load extension, alignment check | Combinational |
| `rv32i_commit` | State-write gating, fault detection, cause priority | Combinational |
| `rv32i_trap` | Synchronous trap entry/return and M-mode CSRs | Seq CSRs + comb read/take |
| `cmn_adder` | Parameterized adder (`DATA_WIDTH`) | Combinational |
| `cmn_mux` | Parameterized N-to-1 mux (`DATA_WIDTH`, `SEL_WIDTH`, `N_INPUTS`) | Combinational |
| `cmn_bram_sp` | Single-port BRAM with byte write enables, 1-edge latency | External memory |

Common module parameters:

* `cmn_bram_sp`: `ADDR_WIDTH` sets depth (`10` = 1024 words = 4 KiB); `BYTE_WRITE` (`0` for `u_imem`, `1` for `u_dmem`); `INIT_FILE` selects the hex image. `u_imem` runs on `clk` with `en_i = 1`, `we_i = 0`, `wdata_i = 0`; `u_dmem` runs on `~clk`.
* `cmn_adder`: `DATA_WIDTH`. Used as `u_pc_plus4` in `rv32i_next_pc` (`b_i = 4`, `carry_i = 0`), and usable in `rv32i_alu` (`~b`, `carry_i = 1` for subtraction).
* `cmn_mux`: `DATA_WIDTH`, `SEL_WIDTH`, `N_INPUTS`.

### ALU Implementation Notes

```verilog
module rv32i_alu (
    input  wire [31:0] a_i,
    input  wire [31:0] b_i,
    input  wire [3:0]  alu_op_i,
    output wire [31:0] alu_out_o
);
```

* The ALU has no flag outputs; branches use `rv32i_branch_comp` because the ALU computes the branch target simultaneously.
* `SLT` and `SLTU` keep internal `lt` (signed) and `ltu` (unsigned) wires and output `{31'b0, lt}` or `{31'b0, ltu}`.
* When sharing the adder across `ADD`/`SUB`/`SLT`/`SLTU`, configure it to subtract for `SUB`, `SLT`, and `SLTU`.
* Arithmetic stays inside dedicated adder/ALU modules rather than scattered across control logic.

### Detailed Port Tables

#### `rv32i_pc_reg`

| Port | Dir | Width | Connected to | Description |
| --- | --- | --- | --- | --- |
| `clk_i` | in | 1 | core `clk_i` | Clock; updates `PC` on rising edge |
| `rst_n_i` | in | 1 | core `rst_n_i` | Synchronous active-low reset (`0` selects `RESET_PC`) |
| `pc_en_i` | in | 1 | `rv32i_commit` | `1` loads `pc_next_i`; `0` holds `PC` |
| `pc_next_i` | in | 32 | `rv32i_next_pc` | Next instruction address |
| `pc_o` | out | 32 | `u_mux_a`, `rv32i_next_pc`, `rv32i_commit` | Current instruction address |
| `pc_d_o` | out | 32 | core `imem_addr_o` | Next `PC` value (includes reset and hold) |

#### `rv32i_control_unit`

| Port | Dir | Width | Connected to | Description |
| --- | --- | --- | --- | --- |
| `instr_i` | in | 32 | core `imem_rdata_i` | Current instruction |
| `imm_sel_o` | out | 3 | `rv32i_imm_gen` | Immediate format (I, S, B, U, J) |
| `alu_op_o` | out | 4 | `rv32i_alu` | ALU operation |
| `alu_src_a_o` | out | 1 | `u_mux_a` | `0` = `rs1`, `1` = `pc` |
| `alu_src_b_o` | out | 1 | `u_mux_b` | `0` = `rs2`, `1` = `imm` |
| `reg_write_o` | out | 1 | `rv32i_commit` | Request to write `rd` |
| `result_sel_o` | out | 2 | `u_mux_wb` | `0` = ALU, `1` = load, `2` = `PC+4`, `3` = CSR |
| `mem_read_o` | out | 1 | `rv32i_lsu` | Load instruction flag |
| `mem_write_o` | out | 1 | `rv32i_lsu`, `rv32i_commit` | Store instruction flag |
| `load_kind_o` | out | 3 | `rv32i_lsu` | Load width and sign/zero extension |
| `store_kind_o` | out | 2 | `rv32i_lsu` (zero-extended) | Store width (byte, half, word) |
| `branch_kind_o` | out | 3 | `rv32i_branch_comp` | Branch comparison type |
| `pc_kind_o` | out | 2 | `rv32i_next_pc` | `0` = seq, `1` = branch, `2` = jump, `3` = `MRET` |
| `fence_pred_o` | out | 4 | unconnected | `FENCE` predecessor field `instr[27:24]` |
| `fence_succ_o` | out | 4 | unconnected | `FENCE` successor field `instr[23:20]` |
| `sysop_o` | out | 2 | `rv32i_commit` | None, `ECALL`, or `EBREAK` |
| `csr_op_o` | out | 2 | `rv32i_trap` | `0` = none, `1` = write, `2` = set, `3` = clear |
| `csr_imm_o` | out | 1 | `rv32i_trap` | `0` = `rs1`, `1` = `instr[19:15]` (`zimm`) |
| `mret_o` | out | 1 | `rv32i_trap` | `1` for `MRET` |
| `illegal_o` | out | 1 | `rv32i_commit` | Unsupported or illegal instruction flag |

#### `rv32i_regfile`

| Port | Dir | Width | Connected to | Description |
| --- | --- | --- | --- | --- |
| `clk_i` | in | 1 | core `clk_i` | Writes on rising edge |
| `rst_n_i` | in | 1 | core `rst_n_i` | Active-low reset |
| `we_i` | in | 1 | `rv32i_commit` (`rf_we`) | Write enable (`x0` ignored) |
| `rs1_addr_i` | in | 5 | `instr[19:15]` | Read port 1 index |
| `rs2_addr_i` | in | 5 | `instr[24:20]` | Read port 2 index |
| `rd_addr_i` | in | 5 | `instr[11:7]` | Write port index |
| `rd_data_i` | in | 32 | `u_mux_wb` | Writeback data |
| `rs1_data_o` | out | 32 | `u_mux_a`, `rv32i_branch_comp`, `rv32i_trap` | `rs1` value (`0` for `x0`) |
| `rs2_data_o` | out | 32 | `u_mux_b`, `rv32i_branch_comp`, `rv32i_lsu` | `rs2` value / store data (`0` for `x0`) |

#### `rv32i_imm_gen`

| Port | Dir | Width | Connected to | Description |
| --- | --- | --- | --- | --- |
| `instr_i` | in | 32 | core `imem_rdata_i` | Current instruction |
| `imm_sel_i` | in | 3 | `rv32i_control_unit` | Immediate format |
| `imm_o` | out | 32 | `u_mux_b` | Sign-extended or U-shifted 32-bit immediate |

#### `rv32i_alu`

| Port | Dir | Width | Connected to | Description |
| --- | --- | --- | --- | --- |
| `a_i` | in | 32 | `u_mux_a` | Operand A (`rs1` or `pc`) |
| `b_i` | in | 32 | `u_mux_b` | Operand B (`rs2` or `imm`) |
| `alu_op_i` | in | 4 | `rv32i_control_unit` | Operation code |
| `alu_out_o` | out | 32 | `u_mux_wb`, `rv32i_lsu`, `rv32i_next_pc` | Result (`alu_result`) |

#### `rv32i_branch_comp`

| Port | Dir | Width | Connected to | Description |
| --- | --- | --- | --- | --- |
| `rs1_i` | in | 32 | `rv32i_regfile` | First operand |
| `rs2_i` | in | 32 | `rv32i_regfile` | Second operand |
| `branch_kind_i` | in | 3 | `rv32i_control_unit` | Comparison mode |
| `branch_taken_o` | out | 1 | `rv32i_next_pc` | `1` when branch condition holds |

#### `rv32i_next_pc`

| Port | Dir | Width | Connected to | Description |
| --- | --- | --- | --- | --- |
| `pc_i` | in | 32 | `rv32i_pc_reg` | Current PC for `PC + 4` |
| `alu_result_i` | in | 32 | `rv32i_alu` | Branch/jump target (bit 0 cleared internally) |
| `pc_kind_i` | in | 2 | `rv32i_control_unit` | `0` = seq, `1` = branch, `2` = jump, `3` = `MRET` |
| `branch_taken_i` | in | 1 | `rv32i_branch_comp` | Branch outcome |
| `mepc_i` | in | 32 | `rv32i_trap` | Return address for `MRET` |
| `trap_take_i` | in | 1 | `rv32i_trap` | `1` redirects to `trap_vector_i` |
| `trap_vector_i` | in | 32 | `rv32i_trap` | Handler address |
| `pc_plus4_o` | out | 32 | `u_mux_wb` | Link address (`PC + 4`) |
| `pc_next_o` | out | 32 | `rv32i_pc_reg` | Final next PC |
| `target_misaligned_o` | out | 1 | `rv32i_commit` | `1` if normal target is not 4-byte aligned |

#### `rv32i_lsu`

| Port | Dir | Width | Connected to | Description |
| --- | --- | --- | --- | --- |
| `addr_i` | in | 32 | `rv32i_alu` | Byte address |
| `store_data_i` | in | 32 | `rv32i_regfile` (`rs2`) | Unaligned store data |
| `mem_read_i` | in | 1 | `rv32i_control_unit` | Load flag |
| `mem_write_i` | in | 1 | `rv32i_control_unit` | Store flag |
| `load_kind_i` | in | 3 | `rv32i_control_unit` | Load width and extension |
| `store_kind_i` | in | 3 | `rv32i_control_unit` | Core connects `{1'b0, store_kind}` |
| `dmem_rdata_i` | in | 32 | core `dmem_rdata_i` | Aligned 32-bit word from data memory |
| `lsu_en_o` | out | 1 | `rv32i_commit` | `1` for aligned load/store |
| `lsu_we_o` | out | 4 | `rv32i_commit` | Byte write enables (bit 0 = bits `[7:0]`); `0` for loads or misaligned stores |
| `dmem_addr_o` | out | 32 | core `dmem_addr_o` | Word-aligned address (`[1:0] = 2'b00`) |
| `dmem_wdata_o` | out | 32 | core `dmem_wdata_o` | Replicated store data across lanes |
| `load_data_o` | out | 32 | `u_mux_wb` | Selected and sign/zero-extended load data |
| `misaligned_o` | out | 1 | `rv32i_commit` | `1` when load/store address violates natural alignment |

#### `rv32i_commit`

| Port | Dir | Width | Connected to | Description |
| --- | --- | --- | --- | --- |
| `rst_n_i` | in | 1 | core `rst_n_i` | `0` suppresses all writes |
| `pc_i` | in | 32 | `rv32i_pc_reg` | Current PC (forwarded as `trap_pc_o`) |
| `reg_write_i` | in | 1 | `rv32i_control_unit` | Register write request |
| `illegal_i` | in | 1 | `rv32i_control_unit` | Illegal instruction flag |
| `sysop_i` | in | 2 | `rv32i_control_unit` | None, `ECALL`, or `EBREAK` |
| `target_misaligned_i` | in | 1 | `rv32i_next_pc` | Misaligned next PC |
| `misaligned_i` | in | 1 | `rv32i_lsu` | Misaligned data access |
| `lsu_en_i` | in | 1 | `rv32i_lsu` | Memory access request |
| `lsu_we_i` | in | 4 | `rv32i_lsu` | Byte write request |
| `mem_write_i` | in | 1 | `rv32i_control_unit` | Distinguishes store vs load fault cause |
| `dmem_fault_i` | in | 1 | core `dmem_fault_i` | External memory fault (`0` with BRAM) |
| `trap_take_i` | in | 1 | `rv32i_trap` | Trap accepted flag |
| `pc_en_o` | out | 1 | `rv32i_pc_reg` | `1` lets PC advance; `0` stalls if trap waits |
| `rf_we_o` | out | 1 | `rv32i_regfile` | Qualified register write enable |
| `dmem_en_o` | out | 1 | core `dmem_en_o` | Qualified data memory enable |
| `dmem_we_o` | out | 4 | core `dmem_we_o` | Qualified byte write enables |
| `trap_req_o` | out | 1 | `rv32i_trap`, core `trap_req_o` | Fault / `ECALL` / `EBREAK` indicator |
| `trap_cause_o` | out | 32 | `rv32i_trap`, core `trap_cause_o` | Highest-priority trap cause |
| `trap_pc_o` | out | 32 | `rv32i_trap`, core `trap_pc_o` | Address of trapping instruction |

#### `rv32i_trap`

| Port | Dir | Width | Connected to | Description |
| --- | --- | --- | --- | --- |
| `clk_i` | in | 1 | core `clk_i` | CSRs update on rising edge |
| `rst_n_i` | in | 1 | core `rst_n_i` | Synchronous reset; also gates `trap_take_o` |
| `trap_req_i` | in | 1 | `rv32i_commit` | Trap request |
| `trap_cause_i` | in | 32 | `rv32i_commit` | Trap cause code |
| `trap_pc_i` | in | 32 | `rv32i_commit` | Trapping instruction PC |
| `mret_i` | in | 1 | `rv32i_control_unit` | `1` restores `MIE` from `MPIE` |
| `csr_addr_i` | in | 12 | `instr[31:20]` | CSR address |
| `csr_op_i` | in | 2 | `rv32i_control_unit` | `0` = none, `1` = write, `2` = set, `3` = clear |
| `csr_imm_i` | in | 1 | `rv32i_control_unit` | `0` = `rs1_data_i`, `1` = `zimm_i` |
| `rs1_data_i` | in | 32 | `rv32i_regfile` | Register source value |
| `zimm_i` | in | 5 | `instr[19:15]` | Zero-extended immediate source |
| `trap_take_o` | out | 1 | `rv32i_next_pc`, `rv32i_commit` | Combinational trap accept |
| `trap_vector_o` | out | 32 | `rv32i_next_pc` | `mtvec` value |
| `mepc_o` | out | 32 | `rv32i_next_pc`, core `mepc_o` | `mepc` CSR |
| `mcause_o` | out | 32 | core `mcause_o` | `mcause` CSR |
| `csr_rdata_o` | out | 32 | `u_mux_wb` input `3` | Old CSR value |
| `trapped_o` | out | 1 | core `trapped_o` | `1` after first trap until reset |

#### `cmn_adder`, `cmn_mux`, and `cmn_bram_sp`

| Module | Port | Dir | Width | Connected to / Meaning |
| --- | --- | --- | --- | --- |
| `cmn_adder` | `a_i`, `b_i` | in | `DATA_WIDTH` | Addends (`pc_i`, `4` in `u_pc_plus4`) |
| `cmn_adder` | `carry_i` | in | 1 | Carry in (`0` in `u_pc_plus4`; `1` with `~b` to subtract) |
| `cmn_adder` | `sum_o` | out | `DATA_WIDTH` | Sum (`pc_plus4` in `u_pc_plus4`) |
| `cmn_adder` | `carry_o` | out | 1 | Carry out (unconnected in `u_pc_plus4`) |
| `cmn_mux` | `data_i` | in | `N_INPUTS*DATA_WIDTH` | Packed inputs (input `0` in LSBs) |
| `cmn_mux` | `sel_i` | in | `SEL_WIDTH` | Select index |
| `cmn_mux` | `data_o` | out | `DATA_WIDTH` | Selected input (`0` if `sel_i >= N_INPUTS`) |
| `cmn_bram_sp` | `clk_i` | in | 1 | `clk` (`u_imem`), `~clk` (`u_dmem`) |
| `cmn_bram_sp` | `en_i` | in | 1 | `1` (`u_imem`), `dmem_en_o` (`u_dmem`) |
| `cmn_bram_sp` | `we_i` | in | 4 | `0` (`u_imem`), `dmem_we_o` (`u_dmem`) |
| `cmn_bram_sp` | `addr_i` | in | 32 | Byte address; word index is `addr_i[31:2]` |
| `cmn_bram_sp` | `wdata_i` | in | 32 | `0` (`u_imem`), `dmem_wdata_o` (`u_dmem`) |
| `cmn_bram_sp` | `rdata_o` | out | 32 | Word read, valid after rising edge of `clk_i` |

## 6. Trap Handler Unit and CSRs

A trap prevents the current instruction from modifying any register or memory, saves `mepc` and `mcause`, and redirects `PC` to `mtvec` in the same cycle.

| Phase | Activity |
| --- | --- |
| Same cycle | `rv32i_commit` raises `trap_req = 1`, clears `rf_we`, and blocks data memory writes |
| Same cycle | `rv32i_trap` asserts `trap_take = 1`; `rv32i_next_pc` selects `trap_vector` |
| Next rising edge | `PC` loads `trap_vector`; `mepc`, `mcause`, `mpie`, `mie`, and `trapped` update |
| Next cycle | First handler instruction executes |

`target_misaligned` is evaluated on the normal target before the trap mux, so there is no combinational loop between `trap_take` and `trap_req`. Because `trap_req` pulses for only one cycle, `trapped_o` provides a latched indicator suitable for an LED.

### Design Decisions

| Topic | Implementation |
| --- | --- |
| Privilege mode | Machine mode only |
| Trap types | Synchronous only (no interrupts) |
| Handler addressing | Direct mode (single address), default `mtvec = 0x80` |
| `mepc` | Address of the trapping instruction (not `PC + 4`) |
| Nested traps | Not supported in hardware; a trap inside the handler overwrites `mepc` and `mcause` |
| Side effects | Trapped instruction writes nothing |

### Trap Causes and Priority

When multiple conditions occur simultaneously, `rv32i_commit` selects the first matching cause in this order: `2`, `0`, `11`, `3`, `4`/`6`, `5`/`7`. Illegal instruction comes first because its decoded control signals are invalid.

| Cause | Meaning | Detected by |
| --- | --- | --- |
| `2` | Illegal instruction | `illegal` |
| `0` | Instruction address misaligned | `target_misaligned` |
| `11` | `ECALL` from machine mode | `sysop = ECALL` |
| `3` | Breakpoint | `sysop = EBREAK` |
| `4` | Load address misaligned | `misaligned`, `mem_write = 0` |
| `6` | Store address misaligned | `misaligned`, `mem_write = 1` |
| `5` | Load access fault | `dmem_fault`, `mem_write = 0` |
| `7` | Store access fault | `dmem_fault`, `mem_write = 1` |

### Supported CSRs

Any CSR address not listed below raises an illegal instruction trap (cause `2`).

| Address | Name | Reset value | Behavior |
| --- | --- | --- | --- |
| `0x300` | `mstatus` | `0x00001800` | `MIE` = bit 3, `MPIE` = bit 7, `MPP` (bits `12:11`) fixed to `11`; other bits `0` |
| `0x305` | `mtvec` | `TRAP_VECTOR` | Trap handler address; bits `1:0` always `0` |
| `0x340` | `mscratch` | `0` | General scratch register for trap handler |
| `0x341` | `mepc` | `0` | Saved trap PC; bits `1:0` always `0` |
| `0x342` | `mcause` | `0` | Saved cause number |
| `0x301` | `misa` | `0x40000100` | RV32I; ignores writes |
| `0x304`, `0x344` | `mie`, `mip` | `0` | Read `0`, ignore writes (no interrupts) |
| `0x343` | `mtval` | `0` | Read `0`, ignore writes |
| `0x310` | `mstatush` | `0` | Read `0`, ignore writes |
| `0xF11`–`0xF15` | `mvendorid`, `marchid`, `mimpid`, `mhartid`, `mconfigptr` | `0` | Read-only; writes trap as illegal |

### `rv32i_trap` Implementation

`rv32i_control_unit` validates CSR addresses and read-only writes, so `rv32i_trap` focuses purely on CSR storage and trap state updates.

```verilog
module rv32i_trap #(
    parameter TRAP_VECTOR = 32'h0000_0080      // reset value of mtvec
) (
    input  wire        clk_i,
    input  wire        rst_n_i,
    // trap entry
    input  wire        trap_req_i,
    input  wire [31:0] trap_cause_i,
    input  wire [31:0] trap_pc_i,
    output wire        trap_take_o,
    output wire [31:0] trap_vector_o,
    // trap return
    input  wire        mret_i,
    output wire [31:0] mepc_o,
    output wire [31:0] mcause_o,
    // CSR instructions
    input  wire [11:0] csr_addr_i,
    input  wire [1:0]  csr_op_i,               // 0 none, 1 write, 2 set, 3 clear
    input  wire        csr_imm_i,              // 1 = use zimm_i
    input  wire [31:0] rs1_data_i,
    input  wire [4:0]  zimm_i,
    output wire [31:0] csr_rdata_o,
    output wire        trapped_o
);
    localparam [11:0] MSTATUS  = 12'h300, MISA   = 12'h301, MTVEC  = 12'h305,
                      MSCRATCH = 12'h340, MEPC   = 12'h341, MCAUSE = 12'h342;

    reg        mie, mpie, trapped;
    reg [31:0] mtvec, mscratch, mepc, mcause;
    reg [31:0] rdata, wdata;

    wire [31:0] src = csr_imm_i ? {27'b0, zimm_i} : rs1_data_i;

    assign trap_take_o   = trap_req_i & rst_n_i;
    assign trap_vector_o = mtvec;
    assign mepc_o        = mepc;
    assign mcause_o      = mcause;
    assign csr_rdata_o   = rdata;
    assign trapped_o     = trapped;

    // Read (old value)
    always @(*) begin
        case (csr_addr_i)
            MSTATUS:  rdata = {19'b0, 2'b11, 3'b0, mpie, 3'b0, mie, 3'b0};
            MISA:     rdata = 32'h4000_0100;   // RV32I
            MTVEC:    rdata = mtvec;
            MSCRATCH: rdata = mscratch;
            MEPC:     rdata = mepc;
            MCAUSE:   rdata = mcause;
            default:  rdata = 32'b0;           // all other supported CSRs
        endcase
    end

    // New value
    always @(*) begin
        case (csr_op_i)
            2'd1:    wdata = src;
            2'd2:    wdata = rdata | src;
            2'd3:    wdata = rdata & ~src;
            default: wdata = rdata;
        endcase
    end

    // State: reset, trap, MRET, CSR write
    always @(posedge clk_i) begin
        if (!rst_n_i) begin
            mie      <= 1'b0;
            mpie     <= 1'b0;
            mtvec    <= TRAP_VECTOR;
            mscratch <= 32'b0;
            mepc     <= 32'b0;
            mcause   <= 32'b0;
            trapped  <= 1'b0;
        end else if (trap_take_o) begin
            mepc     <= {trap_pc_i[31:2], 2'b00};
            mcause   <= trap_cause_i;
            mpie     <= mie;
            mie      <= 1'b0;
            trapped  <= 1'b1;
        end else if (mret_i) begin
            mie      <= mpie;
            mpie     <= 1'b1;
        end else if (csr_op_i != 2'd0) begin
            case (csr_addr_i)
                MSTATUS: begin
                    mie  <= wdata[3];
                    mpie <= wdata[7];
                end
                MTVEC:    mtvec    <= {wdata[31:2], 2'b00};
                MSCRATCH: mscratch <= wdata;
                MEPC:     mepc     <= {wdata[31:2], 2'b00};
                MCAUSE:   mcause   <= wdata;
                default:  ;                    // other CSRs ignore writes
            endcase
        end
    end
endmodule
```

## 7. SoC and IO Peripherals

`soc_top` is the top-level FPGA wrapper containing `rv32i_core`, instruction and data BRAM, `soc_bus`, GPIO, UART, and timer. `rv32i_core` itself is unchanged; `soc_bus` decodes data memory addresses and routes loads/stores to peripherals. `rv32i_top` remains separate for the trap test program.

### Memory Map

Instruction memory is separate and not mapped onto `soc_bus`.

| Address range | Block | Module |
| --- | --- | --- |
| `0x0000_0000`–`0x0FFF_FFFF` | Data memory (4 KiB, aliased/repeated) | `cmn_bram_sp` |
| `0x1000_0000`–`0x1000_0FFF` | GPIO | `gpio_top` |
| `0x1000_1000`–`0x1000_1FFF` | UART | `uart_top` |
| `0x1000_2000`–`0x1000_2FFF` | Timer | `timer_top` |
| Other | Unmapped (reads `0`, writes ignored) | none |

### Register Map

Use `LW` and `SW` for all IO register accesses. Registers repeat within each 4 KiB window; access only the canonical addresses below.

| Address | Register | Access | Description |
| --- | --- | --- | --- |
| `0x1000_0000` | GPIO `OUT` | R/W | Output pins (reset `0`); bits `7:0` drive LEDs |
| `0x1000_0004` | GPIO `IN` | R | Synchronized input pins (2-clock latency); bits `7:0` are switches |
| `0x1000_1000` | UART `DATA` | W | Transmits bits `7:0` (ignored while `tx_ready = 0`) |
| `0x1000_1000` | UART `DATA` | R | Received byte; clears `rx_valid` and `overrun` |
| `0x1000_1004` | UART `STATUS` | R | Bit `0` `tx_ready`, bit `1` `rx_valid`, bit `2` `overrun` |
| `0x1000_2000` | Timer `COUNT` | R/W | Increments every CPU clock and wraps; write with `SW` only |

If a new UART byte arrives before the previous byte is read, `overrun` asserts and the new byte is dropped.

### Bus Timing

* Peripherals share the data BRAM timing contract: clocked on `~clk`, one access per falling edge, read data valid in the second half of the cycle (single-cycle IO access).
* Each block holds its read data until its next access; `soc_bus` remembers the selected slave.
* `dmem_en` stays `0` on trapped instructions so a faulting load cannot pop a byte from UART.
* `dmem_fault_i` stays tied to `0`; unmapped-address access faults are not generated.

### IO Module Summary

| Module | Inputs | Outputs |
| --- | --- | --- |
| `soc_bus` | `clk_i`, `rst_n_i`, `en_i`, `addr_i[31:0]`, `dmem_rdata_i[31:0]`, `gpio_rdata_i[31:0]`, `uart_rdata_i[31:0]`, `timer_rdata_i[31:0]` | `rdata_o[31:0]`, `dmem_en_o`, `gpio_en_o`, `uart_en_o`, `timer_en_o` |
| `gpio_top` | `clk_i`, `rst_n_i`, `en_i`, `we_i[3:0]`, `addr_i[31:0]`, `wdata_i[31:0]`, `gpio_i[31:0]` | `rdata_o[31:0]`, `gpio_o[31:0]` |
| `uart_top` | `clk_i`, `rst_n_i`, `en_i`, `we_i[3:0]`, `addr_i[31:0]`, `wdata_i[31:0]`, `rx_i` | `rdata_o[31:0]`, `tx_o` |
| `uart_tx` | `clk_i`, `rst_n_i`, `start_i`, `data_i[7:0]` | `ready_o`, `tx_o` |
| `uart_rx` | `clk_i`, `rst_n_i`, `rx_i` | `data_o[7:0]`, `valid_o` |
| `timer_top` | `clk_i`, `rst_n_i`, `en_i`, `we_i[3:0]`, `wdata_i[31:0]` | `rdata_o[31:0]` |
| `soc_top` | `clk_i`, `rst_n_i`, `gpio_i[7:0]`, `uart_rx_i` | `gpio_o[7:0]`, `uart_tx_o`, `trap_o` |

UART framing is 8N1 (8 data bits, no parity, 1 stop bit). `CLKS_PER_BIT = round(CPU_FREQ / BAUD)`: `87` for 10 MHz / 115200 baud (~0.2% error). Adjust `CPU_FREQ` and `BAUD` in `soc_top` to change speed.

### Example: Polling UART Transmit

```asm
        lui  x11, 0x10001       # UART base address
wait:   lw   x6, 4(x11)         # STATUS
        andi x6, x6, 1          # tx_ready
        beq  x6, x0, wait
        sw   x5, 0(x11)         # transmit x5[7:0]
```

## Appendix A: Worked Instruction Examples

Each example executes independently from the same initial state so values can be used directly as directed tests. Control signals not listed are `0` or unused.

| State item | Initial value |
| --- | --- |
| `pc` | `0x00000100` |
| `x5`, `x6` | `20` (`0x00000014`), `3` |
| `x7` | `-8` (`0xFFFFFFF8`) |
| `x8` | `0x00001000` (data base) |
| `x9` | `0x11223344` (store data) |
| `x10` | `0x00000200` (jump base) |
| Memory word at `0x00001004` | `0x80F17FA5` |

Common cycle steps: fetch `instr` at `pc = 0x100` → decode controls and read `rs1`/`rs2`/`imm` → select ALU inputs via `u_mux_a`/`u_mux_b` and compute `alu_result` → qualify writes in `rv32i_commit` → select next PC in `rv32i_next_pc` (`0x104` default).

### Register ALU (10)

Controls: `alu_src_a = 0`, `alu_src_b = 0`, `result_sel = 0`, `reg_write = 1`, `pc_kind = 0`.

| Example | Machine code | ALU A | ALU B | `alu_op` | Behavior | `x4` result |
| --- | --- | --- | --- | --- | --- | --- |
| `add x4, x5, x6` | `0x00628233` | `0x00000014` | `0x00000003` | `ADD` | `A + B` | `0x00000017` |
| `sub x4, x5, x6` | `0x40628233` | `0x00000014` | `0x00000003` | `SUB` | `A + ~B + 1` | `0x00000011` |
| `sll x4, x5, x6` | `0x00629233` | `0x00000014` | `0x00000003` | `SLL` | `A << B[4:0]` | `0x000000A0` |
| `slt x4, x7, x5` | `0x0053A233` | `0xFFFFFFF8` | `0x00000014` | `SLT` | Signed `-8 < 20` | `0x00000001` |
| `sltu x4, x7, x5` | `0x0053B233` | `0xFFFFFFF8` | `0x00000014` | `SLTU` | Unsigned `0xFFFFFFF8 < 20` | `0x00000000` |
| `xor x4, x5, x6` | `0x0062C233` | `0x00000014` | `0x00000003` | `XOR` | Bitwise XOR | `0x00000017` |
| `srl x4, x7, x6` | `0x0063D233` | `0xFFFFFFF8` | `0x00000003` | `SRL` | Logical right shift by 3 | `0x1FFFFFFF` |
| `sra x4, x7, x6` | `0x4063D233` | `0xFFFFFFF8` | `0x00000003` | `SRA` | Arithmetic right shift by 3 | `0xFFFFFFFF` |
| `or x4, x5, x6` | `0x0062E233` | `0x00000014` | `0x00000003` | `OR` | Bitwise OR | `0x00000017` |
| `and x4, x5, x6` | `0x0062F233` | `0x00000014` | `0x00000003` | `AND` | Bitwise AND | `0x00000000` |

### Immediate ALU (9)

Controls: `imm_sel = I`, `alu_src_a = 0`, `alu_src_b = 1`, `result_sel = 0`, `reg_write = 1`, `pc_kind = 0`.

| Example | Machine code | ALU A | ALU B | `alu_op` | Behavior | `x4` result |
| --- | --- | --- | --- | --- | --- | --- |
| `addi x4, x5, -4` | `0xFFC28213` | `0x00000014` | `0xFFFFFFFC` | `ADD` | Adds negative immediate | `0x00000010` |
| `slti x4, x7, 5` | `0x0053A213` | `0xFFFFFFF8` | `0x00000005` | `SLT` | Signed `-8 < 5` | `0x00000001` |
| `sltiu x4, x5, -1` | `0xFFF2B213` | `0x00000014` | `0xFFFFFFFF` | `SLTU` | Sign-extended, unsigned compare | `0x00000001` |
| `xori x4, x5, -1` | `0xFFF2C213` | `0x00000014` | `0xFFFFFFFF` | `XOR` | Bitwise invert | `0xFFFFFFEB` |
| `ori x4, x5, 3` | `0x0032E213` | `0x00000014` | `0x00000003` | `OR` | Sets low 2 bits | `0x00000017` |
| `andi x4, x5, 15` | `0x00F2F213` | `0x00000014` | `0x0000000F` | `AND` | Masks low 4 bits | `0x00000004` |
| `slli x4, x5, 3` | `0x00329213` | `0x00000014` | `0x00000003` | `SLL` | Shifts left by `B[4:0]` | `0x000000A0` |
| `srli x4, x7, 3` | `0x0033D213` | `0xFFFFFFF8` | `0x00000003` | `SRL` | Logical right shift by 3 | `0x1FFFFFFF` |
| `srai x4, x7, 3` | `0x4033D213` | `0xFFFFFFF8` | `0x00000403` | `SRA` | `instr[30]=1` selects `SRA`; shifts by `B[4:0]=3` | `0xFFFFFFFF` |

### Loads (5)

Controls: `imm_sel = I`, `alu_src_a = 0`, `alu_src_b = 1`, `alu_op = ADD`, `mem_read = 1`, `result_sel = 1`, `reg_write = 1`, `pc_kind = 0`. `dmem_en = 1`, `dmem_we = 0000`.

| Example | Machine code | Address | `addr[1:0]` | Lane extraction | `x4` result |
| --- | --- | --- | --- | --- | --- |
| `lb x4, 4(x8)` | `0x00440203` | `0x00001004` | `00` | Byte 0 (`A5`), sign-extended | `0xFFFFFFA5` |
| `lh x4, 6(x8)` | `0x00641203` | `0x00001006` | `10` | Upper half (`80F1`), sign-extended | `0xFFFF80F1` |
| `lw x4, 4(x8)` | `0x00442203` | `0x00001004` | `00` | Full word | `0x80F17FA5` |
| `lbu x4, 4(x8)` | `0x00444203` | `0x00001004` | `00` | Byte 0 (`A5`), zero-extended | `0x000000A5` |
| `lhu x4, 6(x8)` | `0x00645203` | `0x00001006` | `10` | Upper half (`80F1`), zero-extended | `0x000080F1` |

### Stores (3)

Controls: `imm_sel = S`, `alu_src_a = 0`, `alu_src_b = 1`, `alu_op = ADD`, `mem_write = 1`, `reg_write = 0`, `pc_kind = 0`. `dmem_addr` clears bits `1:0`.

| Example | Machine code | Address | `dmem_wdata` | `dmem_we` | Action |
| --- | --- | --- | --- | --- | --- |
| `sb x9, 9(x8)` | `0x009404A3` | `0x00001009` | `0x44444444` | `0010` | Writes byte 1 only |
| `sh x9, 10(x8)` | `0x00941523` | `0x0000100A` | `0x33443344` | `1100` | Writes upper half only |
| `sw x9, 8(x8)` | `0x00942423` | `0x00001008` | `0x11223344` | `1111` | Writes all 4 bytes |

### Branches (6)

Controls: `imm_sel = B`, `alu_src_a = 1`, `alu_src_b = 1`, `alu_op = ADD`, `reg_write = 0`, `pc_kind = 1`.

| Example | Machine code | Comparison | `branch_taken` | ALU target | Next PC |
| --- | --- | --- | --- | --- | --- |
| `beq x5, x6, 16` | `0x00628863` | `20 == 3` | 0 | `0x00000110` | `0x00000104` |
| `bne x5, x6, -8` | `0xFE629CE3` | `20 != 3` | 1 | `0x000000F8` | `0x000000F8` |
| `blt x7, x5, 16` | `0x0053C863` | signed `-8 < 20` | 1 | `0x00000110` | `0x00000110` |
| `bge x7, x5, 16` | `0x0053D863` | signed `-8 >= 20` | 0 | `0x00000110` | `0x00000104` |
| `bltu x7, x5, 16` | `0x0053E863` | unsigned `0xFFFFFFF8 < 20` | 0 | `0x00000110` | `0x00000104` |
| `bgeu x7, x5, 16` | `0x0053F863` | unsigned `0xFFFFFFF8 >= 20` | 1 | `0x00000110` | `0x00000110` |

### Jumps (2)

Controls: `alu_src_b = 1`, `alu_op = ADD`, `result_sel = 2`, `reg_write = 1`, `pc_kind = 2`. `JAL` uses `imm_sel = J`, `alu_src_a = 1`; `JALR` uses `imm_sel = I`, `alu_src_a = 0`.

| Example | Machine code | ALU A | ALU B | ALU result | Next PC | Written to `x1` |
| --- | --- | --- | --- | --- | --- | --- |
| `jal x1, 32` | `0x020000EF` | `0x00000100` | `0x00000020` | `0x00000120` | `0x00000120` | `0x00000104` |
| `jalr x1, 5(x10)` | `0x005500E7` | `0x00000200` | `0x00000005` | `0x00000205` | `0x00000204` | `0x00000104` |

### Upper Immediate (2)

Controls: `imm_sel = U`, `alu_src_b = 1`, `result_sel = 0`, `reg_write = 1`, `pc_kind = 0`. `LUI` uses `alu_op = PASS_B`; `AUIPC` uses `alu_op = ADD`, `alu_src_a = 1`.

| Example | Machine code | ALU A | ALU B | `alu_op` | `x4` result |
| --- | --- | --- | --- | --- | --- |
| `lui x4, 0x12345` | `0x12345237` | ignored | `0x12345000` | `PASS_B` | `0x12345000` |
| `auipc x4, 0x1` | `0x00001217` | `0x00000100` | `0x00001000` | `ADD` | `0x00001100` |

### Fence and System (3)

| Example | Machine code | Behavior | Next PC |
| --- | --- | --- | --- |
| `fence rw, rw` | `0x0330000F` | Decoded as no-op; no writes enabled | `0x00000104` |
| `ecall` | `0x00000073` | `sysop = ECALL`; `trap_req = 1`, `trap_pc = 0x100`, cause `11` | `trap_vector` |
| `ebreak` | `0x00100073` | `sysop = EBREAK`; `trap_req = 1`, `trap_pc = 0x100`, cause `3` | `trap_vector` |

## Appendix B: Example Programs and Verification

### Trap Test Program (`sw/imem.hex`)

With `RESET_PC = 0`, execution jumps over the trap handler at `0x080`. Unlisted addresses hold NOP (`0x00000013`).

| Address | Machine code | Instruction | Purpose |
| --- | --- | --- | --- |
| `0x000` | `1000006F` | `jal x0, 0x100` | Jump to main |
| `0x080` | `340F9073` | `csrrw x0, mscratch, x31` | Save `x31` |
| `0x084` | `34202FF3` | `csrrs x31, mcause, x0` | Read cause |
| `0x088` | `01F02023` | `sw x31, 0(x0)` | Store cause at address `0` |
| `0x08C` | `34102FF3` | `csrrs x31, mepc, x0` | Read trapped PC |
| `0x090` | `004F8F93` | `addi x31, x31, 4` | Skip trapping instruction |
| `0x094` | `341F9073` | `csrrw x0, mepc, x31` | Write updated `mepc` |
| `0x098` | `34002FF3` | `csrrs x31, mscratch, x0` | Restore `x31` |
| `0x09C` | `30200073` | `mret` | Return from trap |
| `0x100` | `00000093` | `addi x1, x0, 0` | `sum = 0` |
| `0x104` | `00A00113` | `addi x2, x0, 10` | `counter = 10` |
| `0x108` | `002080B3` | `loop: add x1, x1, x2` | Accumulate |
| `0x10C` | `FFF10113` | `addi x2, x2, -1` | Decrement |
| `0x110` | `FE011CE3` | `bne x2, x0, loop` | Repeat until `0` |
| `0x114` | `000011B7` | `lui x3, 0x1` | Data address `0x1000` |
| `0x118` | `0011A023` | `sw x1, 0(x3)` | Store sum |
| `0x11C` | `0001A203` | `lw x4, 0(x3)` | Reload sum |
| `0x120` | `01C002EF` | `jal x5, func` | Call `func` |
| `0x124` | `0061A223` | `sw x6, 4(x3)` | Store `sum + 1` |
| `0x128` | `00000073` | `ecall` | Trap (cause `11`) |
| `0x12C` | `00202383` | `lw x7, 2(x0)` | Trap (cause `4`) |
| `0x130` | `00000000` | `(illegal word)` | Trap (cause `2`) |
| `0x134` | `00002383` | `lw x7, 0(x0)` | Read last cause |
| `0x138` | `0000006F` | `end: jal x0, 0` | Halt loop |
| `0x13C` | `00120313` | `func: addi x6, x4, 1` | Return `sum + 1` |
| `0x140` | `00028067` | `jalr x0, 0(x5)` | Return |

Expected final state (data memory is 4 KiB, so `0x1000` aliases to `0x0000` and the trap handler overwrites the saved sum with the last cause):

| Item | Expected |
| --- | --- |
| Trap sequence | Cause `11` at `0x128`, cause `4` at `0x12C`, cause `2` at `0x130` |
| `x1`, `x2`, `x4`, `x6` | `55`, `0`, `55`, `56` |
| `x3`, `x5`, `x7` | `0x1000`, `0x124`, `2` |
| Word at data address `0` | `2` |
| Final `mepc`, `mcause` | `0x134`, `2` |
| Final `PC` | Holds at `0x138` |

Handler conventions: save/restore any modified register (`mscratch` holds the first), advance `mepc` by `4` to skip synchronous faulting instructions, and ensure the opening handler instructions cannot trap.

### SoC Demo Program (`sw/soc_demo.hex`)

Prints `RV32I` over UART and echoes received bytes. LEDs `6:0` mirror switches, LED `7` blinks, and a trap turns on all LEDs and halts.

### Testbench Coverage

Run unit tests with `sim\run_unit_tests.bat`, then verify timing closure in Quartus.

| Testbench | Scope |
| --- | --- |
| `tb_rv32i_trap` | Reset with `trap_req_i = 1`, trap/MRET `MIE`/`MPIE` flow, all CSR ops on writable CSRs |
| `tb_rv32i_control_unit` | Set/clear with `instr[19:15] = 0` (`csr_op_o = 0`, legal on RO CSRs); illegal/RO-write trapping |
| `tb_rv32i_next_pc` | `pc_kind = 3` (`MRET`) with and without simultaneous trap (trap vector wins) |
| `tb_rv32i_core` | Traps, CSR instructions, returns; confirms trapped instructions modify no state |
| `tb_rv32i_top` | Executes `sw/imem.hex` end to end |
| `tb_gpio_top` | Byte writes, readback, input synchronizer, reset |
| `tb_timer_top` | Increment, wrap, word write, ignored byte writes |
| `tb_uart_top` | TX bit framing, RX capture, overrun, framing error, noise |
| `tb_soc_bus` | Block boundary addresses, unmapped addresses, held read data |
| `tb_soc_top` | Executes `sw/soc_demo.hex` (banner, echo, LEDs, second reset) |

### Decode and Verification Checklist

* Match the 7-bit opcode first, then `funct3`, and `funct7`/upper shift bits where required.
* Reject unsupported encodings so unknown instructions never assert `reg_write` or `mem_write`.
* Explicitly deassert `reg_write` for every non-writing instruction.
* `x0` reads `0` regardless of array contents and ignores writes.
* Invalid instructions and traps never trigger data memory writes.
* Writeback mux covers ALU, load data, `PC + 4`, and CSR; `LUI` uses ALU `PASS_B`.
* Branch comparisons match signedness (`BLTU`/`BGEU` are unsigned).
* `JALR` clears bit 0 of the target and writes `PC + 4` to `rd`.
* Reset is synchronous and active-low (`always @(posedge clk_i)` without `negedge rst_n_i`), held low for at least one rising edge, with `dmem_we = 0`.
* Expose a retirement trace (`valid`, `pc`, `instr`, `rd`/`we`/`data`, memory write addr/mask/data) for waveform debug.

## References

* [RISC-V Unprivileged ISA: RV32I Base Integer Instruction Set](https://docs.riscv.org/reference/isa/unpriv/rv32.html)
* [RISC-V ISA Specifications Overview](https://docs.riscv.org/reference/isa/) (includes Privileged Architecture: M-mode CSRs, trap causes, and `MRET`)

*Co-authored with AI from Glean · gen:dc507ee62fd843339bfd414d1dbcd9e5.1 · 2027-01-02T12:29:57Z*