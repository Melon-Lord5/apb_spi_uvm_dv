# Plain-English UVM 1.2, RAL, and SVA Walkthrough

This guide explains **how every piece of our verification environment works and connects together**, anchored directly to the files in [uvm_tb/](../uvm_tb/apb_spi_tb_pkg.sv) and [sva/](../sva/apb_spi_sva.sv).

---

## 1. UVM Class Hierarchy & Package Compilation Order

SystemVerilog requires types to be compiled before they are referenced. Our UVM suite uses a strict three-package hierarchy (listed in [uvm_files.f](../eda_playground/uvm_files.f)):

1. **`apb_spi_pkg`** ([apb_spi_pkg.sv](../rtl/apb_spi_pkg.sv)): Shared register offsets (`ADDR_CTRL`, `ADDR_TX_DATA`, etc.) and reset values (`RST_CTRL`, `RST_CLK_DIV`, `RST_IP_ID`) via `apb_spi_defs.svh`.
2. **`apb_spi_agents_pkg`** ([apb_spi_agents_pkg.sv](../uvm_tb/apb_spi_agents_pkg.sv)): Compiles `apb_spi_env_cfg`, `apb_agent` (`apb_seq_item`, `apb_sequencer`, `apb_driver`, `apb_monitor`, `apb_agent`), and `spi_agent` (`spi_seq_item`, `spi_sequencer`, `spi_slave_driver`, `spi_monitor`, `spi_agent`).
3. **`apb_spi_reg_pkg`** ([apb_spi_reg_pkg.sv](../uvm_tb/ral/apb_spi_reg_pkg.sv)): Imports `apb_spi_agents_pkg::*` (so `apb_reg_adapter` can construct `apb_seq_item`) and defines all 10 `uvm_reg` classes + `apb_spi_reg_block`.
4. **`apb_spi_tb_pkg`** ([apb_spi_tb_pkg.sv](../uvm_tb/apb_spi_tb_pkg.sv)): Imports all three packages above and includes `env/`, `seq/`, and `tests/`.

---

## 2. How UVM Mechanics Work in Our Codebase

### 2.1 Factory Registration (`uvm_component_utils` & `uvm_object_utils`)
- **Components** (persistent structural blocks built during `build_phase`, like `apb_driver`, `apb_spi_scoreboard`, `apb_spi_env`) register with `` `uvm_component_utils(ClassName) `` and take `(string name, uvm_component parent)` in `new()`.
- **Objects / Transactions / Sequences / Registers** (transient data items created via `::type_id::create("name")`) register with `` `uvm_object_utils `` (or `` `uvm_object_utils_begin..end `` for automated `print`/`copy`/`compare`) and take only `(string name)` in `new()`.
- Because every class uses `type_id::create(...)` instead of `new()`, a test can override `apb_driver` with an error-injecting subclass in `build_phase` without modifying `apb_env` or `apb_agent`.

### 2.2 `uvm_config_db` Wiring & Interfaces
- In [tb_uvm_top.sv](../uvm_tb/tb_uvm_top.sv), virtual interface modports are published at `t = 0` before `run_test()`:
  - `"apb_mst_vif"` -> `uvm_test_top.env.apb_ag.drv` (`virtual apb_if.mst_mp`)
  - `"apb_mon_vif"` -> `uvm_test_top.env.apb_ag.mon` (`virtual apb_if.mon_mp`)
  - `"spi_slv_vif"` -> `uvm_test_top.env.spi_ag.drv` (`virtual spi_if.slv_mp`)
  - `"spi_mon_vif"` -> `uvm_test_top.env.spi_ag.mon` (`virtual spi_if.mon_mp`)
  - `"reset_vif"` -> `"*"` (`virtual reset_if`)
- In [apb_spi_base_test.sv](../uvm_tb/tests/apb_spi_base_test.sv), `cfg` (`apb_spi_env_cfg`) is placed into `uvm_config_db` with `"*"` scope so `env`, `spi_monitor`, `scoreboard`, and `coverage` all share the exact same configuration handle.

### 2.3 Clocking Blocks & Zero-Race Signal Driving
- [apb_if.sv](../uvm_tb/apb_if.sv) defines `mst_cb` (`default input #1step output #1ns`) and `mon_cb` (`default input #1step`).
- `apb_driver` drives `vif.mst_cb.psel <= ...` non-blockingly so signals transition 1 ns *after* `posedge pclk` (eliminating delta-cycle races with DUT `always_ff @(posedge pclk)`), while `apb_monitor` samples `#1step` *before* `posedge pclk` (capturing the pre-clock stable bus values).
- [apb_driver.sv](../uvm_tb/apb_agent/apb_driver.sv) wraps `drive_apb_xfer()` in `fork ... join_any` watching `@(negedge vif.presetn)` so a mid-transfer reset-on-the-fly (`apb_spi_reset_otf_vseq`) aborts cleanly instead of hanging forever on `pready`.

### 2.4 Dual-Agent Coordination via Virtual Sequencer
- [apb_spi_virtual_sequencer.sv](../uvm_tb/env/apb_spi_virtual_sequencer.sv) holds handles to `apb_sqr`, `spi_sqr`, `reg_model`, `cfg`, `scb`, and `cov`.
- Virtual sequences inherit from [apb_spi_base_vseq.sv](../uvm_tb/seq/apb_spi_base_vseq.sv), which uses `` `uvm_declare_p_sequencer(apb_spi_virtual_sequencer) ``.
- Inside `run_spi_frame()`, a `fork / join` launches the APB `TX_DATA` push on `p_sequencer.apb_sqr` simultaneously with the reactive SPI slave response (`spi_seq_item`) on `p_sequencer.spi_sqr` (when `loopback == 0`).

### 2.5 UVM RAL Frontdoor, Adapter & Explicit Predictor Flow
How `reg_model.CTRL.write(status, val)` executes in [apb_spi_env.sv](../uvm_tb/env/apb_spi_env.sv):
1. **Sequence -> RAL**: `ral_write()` calls `CTRL.write(st, val, UVM_FRONTDOOR)`.
2. **RAL -> Adapter**: `apb_reg_adapter::reg2bus()` converts the abstract `uvm_reg_bus_op` (`UVM_WRITE`, `addr=0x00`, `data=val`) into an `apb_seq_item`.
3. **Sequencer -> Driver**: `apb_map` pushes that `apb_seq_item` onto `apb_ag.sqr`, which `apb_driver` drives onto `apb_if`.
4. **Explicit Prediction (`set_auto_predict(0)`)**: Rather than trusting what the sequence *tried* to write, `apb_ag.apb_ap` feeds the **actually observed** bus transaction from `apb_monitor` into `reg_predictor.bus_in`. `uvm_reg_predictor` calls `apb_reg_adapter::bus2reg()` and updates the RAL mirror **only** after the bus transfer completes on the pins!
5. **Why `NO_REG_BIT_BASH_TEST` is set on `STATUS`, `TX_DATA`, `RX_DATA`, `IP_ID`, `CMD`**:
   - Writing to `RO` registers (`STATUS`, `RX_DATA`, `IP_ID`) causes the DUT to assert `PSLVERR`, which `bus2reg()` translates to `rw.status = UVM_NOT_OK`. The built-in `uvm_reg_bit_bash_seq` treats any `UVM_NOT_OK` write response as a failure, and `CMD.SOFT_RST` resets all other CSRs mid-bash. Tagging them skips automated bit-bash while `apb_spi_ral_vseq` and `apb_spi_err_vseq` explicitly test their `PSLVERR` and self-clearing behaviors.

### 2.6 TLM Analysis FIFOs & Scoreboard Architecture
- [apb_spi_scoreboard.sv](../uvm_tb/env/apb_spi_scoreboard.sv) uses two `uvm_tlm_analysis_fifo`s (`apb_fifo` and `spi_fifo`) instead of bare `write()` callbacks so `run_phase` can consume APB and SPI transactions asynchronously in decoupled `fork` threads.
- Whenever `apb_fifo` sees a valid `TX_DATA` write, it pushes the word into `tx_model_q`. Whenever `spi_fifo` sees a completed SPI frame, it pops `tx_model_q`, verifies `MOSI` bit-for-bit, and pushes the expected RX word (from `MOSI` if loopback, else `MISO`) into `rx_model_q` (up to depth 16). When `apb_fifo` sees an `RX_DATA` read, it pops `rx_model_q` and compares against `tr.rdata`.
- **W1C Simultaneous HW-Set Priority**: In [apb_spi_master.sv](../rtl/apb_spi_master.sv), `int_stat_q <= (int_stat_q & ~w1c_mask) | hw_set_mask` ensures that if software writes `1` to clear an interrupt on the exact same clock cycle hardware asserts a new event on that bit, the new interrupt is never silently dropped.

---

## 3. Why Each of the 20 SVA Assertions Exists (`sva/apb_spi_sva.sv`)

All 20 assertions are bound non-invasively to `apb_spi_master` via `bind` in [apb_spi_bind.sv](../sva/apb_spi_bind.sv) (and mirrored cycle-for-cycle in the Verilator branch so every rule executes locally):

| # | Assertion Name | Category | Protocol/Design Rule Verified |
| :---: | :--- | :--- | :--- |
| 1 | `AST_APB_PENABLE_VALID` | APB3 | `PENABLE` can never be high unless `PSEL` is high |
| 2 | `AST_APB_SETUP_TO_ACCESS` | APB3 | `SETUP` (`PSEL && !PENABLE`) must enter `ACCESS` next cycle with stable `PWRITE/PADDR/PWDATA` |
| 3 | `AST_APB_STABLE_WAIT` | APB3 | During wait states (`PSEL && PENABLE && !PREADY`), controls & `PWDATA` must remain stable |
| 4 | `AST_APB_PREADY_LOW_IDLE` | APB3 | `PREADY` must stay `0` outside `ACCESS` phase |
| 5 | `AST_APB_PSLVERR_ONLY_ACCESS` | APB3 | `PSLVERR` may only assert when `PSEL && PENABLE && PREADY` (catches `BUG_2`) |
| 6 | `AST_APB_DATA_WAIT_STATE` | APB3 | `TX_DATA` (`0x14`) & `RX_DATA` (`0x18`) must insert exactly 1 wait state |
| 7 | `AST_APB_CSR_ZERO_WS` | APB3 | All other CSRs must complete with 0 wait states (`PREADY=1` on 1st `ACCESS` cycle) |
| 8 | `AST_SPI_CS_ONEHOT` | SPI | Whenever any `cs_n` line is active, `$onehot(~cs_n)` guarantees at most 1 slave selected |
| 9 | `AST_SPI_CS_DEASSERT_IDLE` | SPI | When SPI engine is idle and `AUTO_CS=1`, `cs_n` must be `4'b1111` |
| 10 | `AST_SPI_CS_NO_GLITCH` | SPI | While `spi_busy` across consecutive cycles, `cs_n` stays low and `$stable(cs_n)` (catches `BUG_6`) |
| 11 | `AST_SPI_SCLK_IDLE` | SPI | While idle, `sclk` must match `CTRL.CPOL` |
| 12 | `AST_SPI_CPHA0_MOSI_STABLE` | SPI | When `CPHA=0`, `MOSI` must be `$stable` across the leading SCLK edge (`cpol -> ~cpol`) |
| 13 | `AST_SPI_CPHA1_MOSI_STABLE` | SPI | When `CPHA=1`, `MOSI` must be `$stable` across the trailing SCLK edge (`~cpol -> cpol`) |
| 14 | `AST_FIFO_TX_BOUNDS` | FIFO | `tx_count <= 16` invariant |
| 15 | `AST_FIFO_RX_BOUNDS` | FIFO | `rx_count <= 16` invariant |
| 16 | `AST_FIFO_TX_FLAGS` | FIFO | `tx_empty == (tx_count==0)` and `tx_full_eff == (tx_count==16)` (catches `BUG_1`) |
| 17 | `AST_FIFO_RX_FLAGS` | FIFO | `rx_empty == (rx_count==0)` and `rx_full == (rx_count==16)` |
| 18 | `AST_IRQ_MASK_MATCH` | IRQ | `irq == |(int_stat & int_en)` (catches `BUG_9`) |
| 19 | `AST_CMD_SELF_CLEAR` | CSR | `CMD` pulses (`tx_clr`, `rx_clr`, `soft_rst`) must self-clear after 1 clock cycle |
| 20 | `AST_W1C_CLEARS` | CSR | Writing `1` to `INT_STAT` clears those bits next cycle unless hardware sets them simultaneously (catches `BUG_3`) |
