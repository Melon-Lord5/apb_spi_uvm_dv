# Verification Plan: APB3-to-SPI Master Controller (`apb_spi_master`)

## 1. IP Selection & Verification Rationale

**Selected Target IP**: **APB3-to-SPI Master Controller with Dual 16-Deep TX/RX FIFOs (`apb_spi_master`)**

Key verification objectives covered by this IP:
1. **Two Distinct Bus Protocols**: Exercises an **APB3 Slave** control/CSR interface (with `PREADY` wait-state insertion and `PSLVERR` error signaling) alongside a **Serial Peripheral Interface (SPI) Master** physical datapath (4 `CPOL`/`CPHA` modes, configurable baud divider, 8/16/32-bit frames, MSB/LSB-first ordering, 4 active-low `cs_n` lines, and internal loopback).
2. **Dual UVM Agent Architecture**: Requires an **Active APB3 Master Agent** and a **Reactive SPI Slave Responder Agent** coordinated by a **Virtual Sequencer** and **Virtual Sequences**.
3. **Complete UVM RAL Coverage**: 10 CSRs spanning `RW`, `RO`, `W1C`, `WO`, `WO` self-clearing (`CMD`), and reserved zero-read fields—enabling built-in `uvm_reg_hw_reset_seq`, `uvm_reg_bit_bash_seq` (with `NO_REG_BIT_BASH_TEST` attributes on volatile/side-effect registers), explicit `uvm_reg_predictor`, and custom W1C/RO verification.
4. **Rich SVA & Bug-Injection Potential**: 20 concurrent SVA protocol/FIFO/IRQ assertions bound via SystemVerilog `bind` + 10 realistic silicon bugs (`BUG_1..BUG_10`) spanning off-by-one FIFO boundaries, APB3 protocol violations, W1C bugs, SPI sampling edge/timing bugs, reset mismatches, and interrupt masking bypasses.

---

## 2. Target DUT Hardware Specification

### 2.1 Parameters & Interfaces
- **Parameters**: `FIFO_DEPTH = 16`, `NUM_CS = 4`, `ADDR_WIDTH = 8`
- **APB3 Slave Port**: `pclk`, `presetn` (active-low async), `psel`, `penable`, `pwrite`, `paddr[7:0]`, `pwdata[31:0]`, `prdata[31:0]`, `pready`, `pslverr`
- **SPI Master Port**: `sclk`, `mosi`, `miso`, `cs_n[3:0]`
- **Interrupt**: `irq` (`|(int_stat & int_en)`)

### 2.2 APB3 Wait-State & `PSLVERR` Rules
- **Wait States**:
  - `paddr == 8'h14` (`TX_DATA`) or `paddr == 8'h18` (`RX_DATA`): **1 wait state** (`pready = 0` on 1st `ACCESS` cycle, `pready = 1` on 2nd `ACCESS` cycle).
  - All other mapped CSRs (and unmapped/error accesses): **0 wait states** (`pready = 1` on 1st `ACCESS` cycle).
  - Outside `ACCESS` (`!(psel && penable)`): `pready = 1'b0` and `pslverr = 1'b0`.
- **`PSLVERR` Conditions** (asserted only during `psel && penable && pready`):
  1. Unmapped or unaligned address (`paddr > 8'h24 || paddr[1:0] != 2'b00`).
  2. Write (`pwrite == 1`) to Read-Only CSR (`STATUS` `0x08`, `RX_DATA` `0x18`, `IP_ID` `0x1C`).
  3. Write to `TX_DATA` (`0x14`) when TX FIFO is full (sets `INT_STAT[2]` `TX_OVF_IS`, drops write data).
  4. Read from `RX_DATA` (`0x18`) when RX FIFO is empty (sets `INT_STAT[4]` `RX_UDF_IS`, returns `32'h0`).

### 2.3 Control & Status Register (CSR) Map

| Offset | Name | Access | Reset Value | Bitfields & Description |
| :--- | :--- | :--- | :--- | :--- |
| `0x00` | `CTRL` | `RW` | `32'h0000_0020` | `[0]` ENABLE, `[1]` CPOL, `[2]` CPHA, `[3]` LSB_FIRST, `[4]` LOOPBACK, `[5]` AUTO_CS (reset `1`), `[7:6]` CS_SEL, `[9:8]` FRAME_SIZE (`00`=8b, `01`=16b, `10`=32b, `11`->8b), `[31:10]` RSVD (`RO 0`) |
| `0x04` | `CLK_DIV` | `RW` | `32'h0000_0002` | `[15:0]` DIV (SCLK half-period in `pclk` cycles; `0` clamped internally to `1`), `[31:16]` RSVD (`RO 0`) |
| `0x08` | `STATUS` | `RO` | `32'h0000_000A` | `[0]` BUSY, `[1]` TX_EMPTY (`1`), `[2]` TX_FULL, `[3]` RX_EMPTY (`1`), `[4]` RX_FULL, `[12:8]` TX_LEVEL (5b), `[20:16]` RX_LEVEL (5b) |
| `0x0C` | `INT_EN` | `RW` | `32'h0000_0000` | `[0]` TX_EMPTY_IE, `[1]` RX_FULL_IE, `[2]` TX_OVF_IE, `[3]` RX_OVF_IE, `[4]` RX_UDF_IE, `[5]` XFER_DONE_IE |
| `0x10` | `INT_STAT` | `W1C` | `32'h0000_0000` | `[0]` TX_EMPTY_IS (sticky on TX becoming empty after pop), `[1]` RX_FULL_IS (sticky on RX becoming full), `[2]` TX_OVF_IS, `[3]` RX_OVF_IS, `[4]` RX_UDF_IS, `[5]` XFER_DONE_IS |
| `0x14` | `TX_DATA` | `WO` | `32'h0000_0000` | `[31:0]` TX FIFO write port (read returns `32'h0` without `pslverr`) |
| `0x18` | `RX_DATA` | `RO` | `32'h0000_0000` | `[31:0]` RX FIFO read/pop port |
| `0x1C` | `IP_ID` | `RO` | `32'h5350_4901` | Constant IP identifier (`"SPI\x01"`) |
| `0x20` | `FIFO_THRESH` | `RW` | `32'h0000_0404` | `[3:0]` TX_THRESH (`4`), `[11:8]` RX_THRESH (`4`) |
| `0x24` | `CMD` | `WO` | `32'h0000_0000` | Self-clearing `[0]` TX_FIFO_CLR, `[1]` RX_FIFO_CLR, `[2]` SOFT_RST |

---

## 3. UVM 1.2 + RAL + SVA Testbench Architecture

### 3.1 Mermaid Topology Diagram

```mermaid
flowchart TB
    subgraph TEST["UVM Test Layer (apb_spi_tests)"]
        VSEQ["Virtual Sequences<br/>(RAL, Rand, FIFO Stress, Err, Reset-OTF, Cov Closure)"]
    end

    subgraph ENV["apb_spi_env"]
        VSEQR["apb_spi_virtual_sequencer"]
        RAL["apb_spi_reg_block (RAL)<br/>+ apb_reg_adapter + uvm_reg_predictor"]
        SCB["apb_spi_scoreboard<br/>(2x uvm_tlm_analysis_fifo + Golden Model)"]
        COV["apb_spi_coverage<br/>(cg_apb_csr, cg_spi_xfer, cg_fifo_irq)"]

        subgraph APB_AG["apb_agent (Active Master)"]
            APB_SQR["apb_sequencer"]
            APB_DRV["apb_driver"]
            APB_MON["apb_monitor"]
        end

        subgraph SPI_AG["spi_agent (Reactive Responder)"]
            SPI_SQR["spi_sequencer"]
            SPI_DRV["spi_slave_driver"]
            SPI_MON["spi_monitor"]
        end
    end

    subgraph TOP["tb_uvm_top"]
        APB_IF["apb_if (Clocking Blocks)"]
        SPI_IF["spi_if (Clocking Blocks)"]
        DUT["DUT: apb_spi_master"]
        SVA["SVA Checker (20 Assertions)<br/>bound via SystemVerilog bind"]
    end

    VSEQ --> VSEQR
    VSEQ --> RAL
    VSEQR --> APB_SQR
    VSEQR --> SPI_SQR
    RAL -- "reg2bus / bus2reg" --> APB_SQR
    APB_SQR --> APB_DRV --> APB_IF --> DUT
    DUT --> SPI_IF --> SPI_MON
    SPI_SQR --> SPI_DRV --> SPI_IF
    APB_IF --> APB_MON
    APB_MON -- "apb_ap" --> RAL
    APB_MON -- "apb_ap" --> SCB
    APB_MON -- "apb_ap" --> COV
    SPI_MON -- "spi_ap" --> SCB
    SPI_MON -- "spi_ap" --> COV
    DUT -. "bind" .-> SVA
```

### 3.2 ASCII Component & TLM Connection Map

```text
+-------------------------------------------------------------------------+
|                           apb_spi_base_test                             |
|  +-------------------------------------------------------------------+  |
|  |                           apb_spi_env                             |  |
|  |                                                                   |  |
|  |  [Virtual Sequencer] <---- Virtual Sequences (RAL / Stress / OTF) |  |
|  |     |           |                                                 |  |
|  |     v           v                                                 |  |
|  |  +-----+     +-----+       +--------------+    +---------------+  |  |
|  |  | APB |     | SPI |       | RAL Block    |<-->| apb_reg_      |  |  |
|  |  | Sqr |     | Sqr |       | (10 CSRs)    |    | predictor     |  |  |
|  |  +--+--+     +--+--+       +--------------+    +-------^-------+  |  |
|  |     |           |                                      |          |  |
|  |     v           v                                      |          |  |
|  |  +-----+     +---------+    +--------------------+     |          |  |
|  |  | APB |     | SPI     |    | apb_spi_scoreboard |     |          |  |
|  |  | Drv |     | Slv Drv |    |  - apb_fifo        |     |          |  |
|  |  +--+--+     +----+----+    |  - spi_fifo        |     |          |  |
|  |     |             |         |  - golden_model    |     |          |  |
|  |     |  +-------+  |  +---+  +---^------------^---+     |          |  |
|  |     |  |APB Mon|--|--|---|------+------------|---------+          |  |
|  |     |  +---+---+  |  |SPI|------+            |                    |  |
|  |     |      |      |  |Mon|-------------------+                    |  |
|  |     |      v      |  +---+                   |                    |  |
|  |     |   +--+------+--------------------------v--+                 |  |
|  |     |   |          apb_spi_coverage             |                 |  |
|  |     |   |  cg_apb_csr | cg_spi_xfer | cg_fifo   |                 |  |
|  |     |   +---------------------------------------+                 |  |
|  +-----|-------------|-----------------------------------------------+  |
+--------|-------------|--------------------------------------------------+
         v             v
     [apb_if]      [spi_if]
         \           /
          v         v
    +---------------------+     bind     +---------------------------+
    | DUT: apb_spi_master | <==========> | apb_spi_sva (20 Asserts)  |
    +---------------------+              +---------------------------+
```

---

## 4. Verification Plan Matrix

| Feature ID | Requirement | Stimulus / Sequence | Checker / SVA | Covergroup Bin | Priority | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `FEAT_RST_01` | Power-on & async reset values of all 10 CSRs + SPI idle outputs (`cs_n=4'hF`, `sclk=0`) | Local `T01_reset_values` / UVM `uvm_reg_hw_reset_seq` | Direct CSR readback + `AST_RST_OUTPUTS` | `cg_apb_csr.cp_addr` (all CSRs) | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_RAL_01` | RW, RO, WO, Reserved bit-level access behavior across all CSRs | Local `T02_csr_bit_bash` / UVM `uvm_reg_bit_bash_seq` | RAL mirror compare + explicit RO/RSVD check | `cg_apb_csr.cp_dir` x `cp_addr` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_APB_01` | APB3 SETUP->ACCESS stability & `PENABLE` requires `PSEL` | All APB sequences (`apb_driver`) | `AST_APB_PENABLE_VALID`, `AST_APB_SETUP_TO_ACCESS`, `AST_APB_STABLE_WAIT` | `cg_apb_csr.cp_wait_states` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_APB_02` | `TX_DATA`/`RX_DATA` 1-cycle wait state (`pready=0` then `1`); 0-ws for other CSRs | Local `T09_apb_errors` / UVM `apb_spi_err_vseq` | `AST_APB_PREADY_LOW_IDLE`, `AST_APB_DATA_WAIT_STATE`, `AST_APB_CSR_ZERO_WS` | `cg_apb_csr.cp_wait_states` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_APB_03` | `PSLVERR` asserted on unmapped addr, RO write, TX ovf, RX udf (only in ACCESS+PREADY) | Local `T09` / UVM `apb_spi_err_vseq` | `AST_APB_PSLVERR_ONLY_ACCESS` + scoreboard `pslverr` check | `cg_apb_csr.cp_pslverr` x `cp_addr` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_SPI_01` | All 4 SPI modes (`CPOL/CPHA` = `00, 01, 10, 11`) full-duplex TX/RX | Local `T03_spi_modes` / UVM `apb_spi_rand_vseq` | Scoreboard MOSI/MISO golden compare + `AST_SPI_SCLK_IDLE`, `AST_SPI_CPHA0_MOSI_STABLE`, `AST_SPI_CPHA1_MOSI_STABLE` | `cg_spi_xfer.cp_mode` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_SPI_02` | Frame widths `8-bit`, `16-bit`, `32-bit` (and `2'b11` fallback to 8-bit) | Local `T04_widths_bitorder` / UVM `apb_spi_rand_vseq` | Scoreboard width-masked compare + `spi_monitor` bit count | `cg_spi_xfer.cp_frame_size` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_SPI_03` | MSB-first (`LSB_FIRST=0`) and LSB-first (`LSB_FIRST=1`) bit ordering | Local `T04_widths_bitorder` / UVM `apb_spi_cov_closure_vseq` | Scoreboard bit-order compare | `cg_spi_xfer.cp_lsb_first` x `cp_mode` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_SPI_04` | Multi-slave selection (`cs_n[0..3]` one-hot active-low) & `AUTO_CS` hold/release | Local `T05_loopback_cs` / UVM `apb_spi_cov_closure_vseq` | `AST_SPI_CS_ONEHOT`, `AST_SPI_CS_DEASSERT_IDLE`, `AST_SPI_CS_NO_GLITCH` | `cg_spi_xfer.cp_cs_sel` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_SPI_05` | Internal Loopback (`CTRL.LOOPBACK=1`) TX==RX self-loop | Local `T05_loopback_cs` / UVM `apb_spi_rand_vseq` | Scoreboard loopback compare (`rx == tx & mask`) | `cg_spi_xfer.cp_loopback` | P1 | Verified (Local + QuestaSim UVM) |
| `FEAT_SPI_06` | Clock divider scaling (`DIV=0` clamped to `1`, `DIV=1, 2, 4, 8+`) | Local `T11_random_stress` / UVM `apb_spi_rand_vseq` | `spi_monitor` SCLK half-period check | `cg_spi_xfer.cp_clk_div` | P1 | Verified (Local + QuestaSim UVM) |
| `FEAT_FIFO_01` | TX/RX FIFO capacity (16-deep), `EMPTY`/`FULL` flags, `TX_LEVEL`/`RX_LEVEL` accuracy | Local `T06_fifo_boundaries` / UVM `apb_spi_fifo_stress_vseq` | `AST_FIFO_TX_BOUNDS`, `AST_FIFO_RX_BOUNDS`, `AST_FIFO_TX_FLAGS`, `AST_FIFO_RX_FLAGS` | `cg_fifo_irq.cp_tx_level`, `cp_rx_level` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_FIFO_02` | TX overflow drops write + sets `TX_OVF_IS` + `PSLVERR`; RX underflow sets `RX_UDF_IS` + `PSLVERR` | Local `T06_fifo_boundaries` / UVM `apb_spi_err_vseq` | Scoreboard error & `INT_STAT` check | `cg_fifo_irq.cp_ovf_udf` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_FIFO_03` | RX overflow preserves existing 16 FIFO entries + sets sticky `RX_OVF_IS` | Local `T07_rx_overflow` / UVM `apb_spi_fifo_stress_vseq` | Scoreboard checks 16 intact entries + `INT_STAT[3]==1` | `cg_fifo_irq.cp_rx_ovf` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_IRQ_01` | Sticky `INT_STAT` bits (`[5:0]`), W1C clear semantics, simultaneous HW set priority | Local `T08_irq_w1c` / UVM `apb_spi_ral_vseq` | `AST_W1C_CLEARS` + scoreboard IRQ check | `cg_fifo_irq.cp_irq_bits` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_IRQ_02` | `irq == \|(int_stat & int_en)` masking across all 6 interrupt sources | Local `T08_irq_w1c` / UVM `apb_spi_rand_vseq` | `AST_IRQ_MASK_MATCH` | `cg_fifo_irq.cp_irq_en_cross` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_CMD_01` | `CMD.TX_FIFO_CLR`, `CMD.RX_FIFO_CLR`, `CMD.SOFT_RST` self-clearing behavior | Local `T10_reset_and_clear` / UVM `apb_spi_reset_otf_vseq` | `AST_CMD_SELF_CLEAR` + CSR/FIFO reset verify | `cg_apb_csr.cp_cmd_ops` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_RST_02` | Reset-on-the-fly (`presetn=0` mid-SPI-transfer) + clean post-reset recovery | Local `T10_reset_and_clear` / UVM `apb_spi_reset_otf_vseq` | `AST_RST_OUTPUTS` + post-reset golden transfer | `cg_fifo_irq.cp_reset_otf` | P0 | Verified (Local + QuestaSim UVM) |
| `FEAT_CROSS_01` | Cross coverage: `SPI Mode x Frame Size x Bit Order x CS_SEL` & `Op x Addr x Wait x Err` | UVM `apb_spi_rand_vseq` + `apb_spi_cov_closure_vseq` | QuestaSim `apb_spi_full_reg_test` (`128/128` `cx_spi_cfg` + `26/26` `cx_addr_dir_err`) | `cx_spi_cfg`, `cx_addr_dir_err` | P1 | Verified (QuestaSim `100.00%` — `212/212` bins) |
| `FEAT_MUT_01` | 10-Bug Mutation Regression (`BUG_1..BUG_10`) | `local_tb/run_bug_regression.py` | Clean=PASS, 10/10 Bugs=CAUGHT | Regression Score | P0 | Verified (10/10 Caught) |

---

## 5. Catalog Summary of 10 Injected Silicon Bugs (`ifdef BUG_1 .. BUG_10`)

| Bug ID | File | Fault Description | Expected Catching Mechanism |
| :--- | :--- | :--- | :--- |
| `BUG_1` | `rtl/apb_spi_master.sv` | Off-by-one TX FIFO full (`tx_count >= FIFO_DEPTH - 1`) | `T06` / `apb_spi_fifo_stress_vseq` + `AST_FIFO_TX_FLAGS` |
| `BUG_2` | `rtl/apb_spi_master.sv` | APB3 `pslverr` asserted during SETUP (`psel && !penable`) | `T09` / `apb_spi_err_vseq` + `AST_APB_PSLVERR_ONLY_ACCESS` |
| `BUG_3` | `rtl/apb_spi_master.sv` | W1C fails to clear `INT_STAT[5]` (`XFER_DONE_IS`) | `T08` / `apb_spi_ral_vseq` + `AST_W1C_CLEARS` |
| `BUG_4` | `rtl/spi_shift_engine.sv` | Wrong SPI sampling edge in `CPHA==1` (samples leading edge) | `T03` / `apb_spi_rand_vseq` + Scoreboard RX mismatch |
| `BUG_5` | `rtl/apb_spi_master.sv` | Reset value mismatch on `CLK_DIV` (`16'h0005` instead of `16'h0002`) | `T01` / `uvm_reg_hw_reset_seq` |
| `BUG_6` | `rtl/spi_shift_engine.sv` | Premature `cs_n` deassertion during final bit shift | `T03` / `spi_slave_bfm` + `AST_SPI_CS_DEASSERT_IDLE` |
| `BUG_7` | `rtl/spi_shift_engine.sv` | LSB-first RX bit-order reversal (`LSB_FIRST=1` shifts RX MSB-first) | `T04` / `apb_spi_cov_closure_vseq` + Scoreboard RX mismatch |
| `BUG_8` | `rtl/apb_spi_master.sv` | RX FIFO overflow fails to set `INT_STAT[3]` (`RX_OVF_IS`) | `T07` / `apb_spi_fifo_stress_vseq` + Scoreboard IRQ check |
| `BUG_9` | `rtl/apb_spi_master.sv` | Interrupt mask bypass (`irq = |int_stat` ignoring `int_en`) | `T08` / `apb_spi_rand_vseq` + `AST_IRQ_MASK_MATCH` |
| `BUG_10` | `rtl/apb_spi_master.sv` | Unmapped APB address (`> 0x24`) fails to assert `pslverr` | `T09` / `apb_spi_err_vseq` + Scoreboard APB `pslverr` check |
