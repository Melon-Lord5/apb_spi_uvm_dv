# Bug-Injection (Mutation) Verification Report

To prove that our SVA assertions, Scoreboard golden model, and sequences actually catch real silicon defects rather than passing vacuously, **10 realistic RTL bugs** (`BUG_1` through `BUG_10`) are gated behind `` `ifdef BUG_x `` compile-time macros in [apb_spi_master.sv](../rtl/apb_spi_master.sv) and [spi_shift_engine.sv](../rtl/spi_shift_engine.sv).

All 11 builds (`CLEAN` + `BUG_1..BUG_10`) were compiled and executed locally with Verilator 5.032 via [run_bug_regression.py](../local_tb/run_bug_regression.py):
- **Clean DUT**: **PASS** (`11/11` tests, `448` scoreboard matches, `164,320` SVA evaluations, `0` errors)
- **Mutation Score**: **10 / 10 Bugs Caught (100%)**

---

## Summary Table (Directly Observed Local Verilator Results)

| Bug ID | RTL File | Fault Description | Local Catch Status | Exact Observed Failure Signature (Verilator) | UVM + SVA Catcher (EDA Playground) |
| :--- | :--- | :--- | :---: | :--- | :--- |
| `CLEAN` | — | Golden Clean RTL (no injected bugs) | **PASS** | `ALL LOCAL TESTS PASSED!` (`448` matches, `0` errors) | `apb_spi_full_reg_test` |
| `BUG_1` | `rtl/apb_spi_master.sv` | Off-by-one TX FIFO full (`tx_count >= 15`) | **CAUGHT** | `[SVA FAIL][AST_FIFO_TX_FLAGS] @15145000: TX FIFO empty/full flag mismatch with count` | `AST_FIFO_TX_FLAGS` + `apb_spi_fifo_stress_vseq` |
| `BUG_2` | `rtl/apb_spi_master.sv` | `PSLVERR` asserted prematurely during APB SETUP (`psel && !penable`) | **CAUGHT** | `[APB FAIL] @1305000: PSLVERR asserted during SETUP phase (addr=0x1c)` (and `AST_APB_PSLVERR_ONLY_ACCESS`) | `AST_APB_PSLVERR_ONLY_ACCESS` + `apb_spi_err_vseq` |
| `BUG_3` | `rtl/apb_spi_master.sv` | W1C fails to clear `INT_STAT[5]` (`XFER_DONE_IS`) | **CAUGHT** | `[SVA FAIL][AST_W1C_CLEARS] @19025000: W1C write to INT_STAT failed to clear bits` | `AST_W1C_CLEARS` + `apb_spi_ral_vseq` |
| `BUG_4` | `rtl/spi_shift_engine.sv` | Wrong SPI sampling edge in `CPHA==1` (samples leading edge) | **CAUGHT** | `[CHECK FAIL][SPI_MRX_m01_f0_l0_lb0] @2880000: got=0x0000002c exp=0x00000059` | `apb_spi_scoreboard` (`RD_RXDATA`) + `apb_spi_rand_vseq` |
| `BUG_5` | `rtl/apb_spi_master.sv` | Reset value mismatch on `CLK_DIV` (`0x0005` vs `0x0002`) | **CAUGHT** | `[CHECK FAIL][T01_CLK_DIV] @110000: got=0x00000005 exp=0x00000002` | `uvm_reg_hw_reset_seq` (`apb_spi_ral_vseq`) |
| `BUG_6` | `rtl/spi_shift_engine.sv` | Premature `cs_n` deassertion during final bit shift | **CAUGHT** | `[SVA FAIL][AST_SPI_CS_NO_GLITCH] @1805000: CS_N deasserted or glitched mid-transfer` (+ BFM bit-count fail) | `AST_SPI_CS_NO_GLITCH` + `spi_slave_driver` |
| `BUG_7` | `rtl/spi_shift_engine.sv` | LSB-first RX bit-order reversal (`LSB_FIRST=1` shifts MSB-first) | **CAUGHT** | `[CHECK FAIL][SPI_MRX_m11_f0_l1_lb0] @6080000: got=0x00000028 exp=0x00000014` | `apb_spi_scoreboard` (`RD_RXDATA`) + `apb_spi_cov_closure_vseq` |
| `BUG_8` | `rtl/apb_spi_master.sv` | RX FIFO overflow fails to set `INT_STAT[3]` (`RX_OVF_IS`) | **CAUGHT** | `[CHECK FAIL][T07_RX_OVF_IS] @22910000: got=0x00000000 exp=0x00000001` | `apb_spi_fifo_stress_vseq` (`INT_STAT[3]`) |
| `BUG_9` | `rtl/apb_spi_master.sv` | Interrupt mask bypass (`irq = \|int_stat` ignoring `INT_EN`) | **CAUGHT** | `[SVA FAIL][AST_IRQ_MASK_MATCH] @1505000: IRQ output does not match (INT_STAT & INT_EN)` | `AST_IRQ_MASK_MATCH` + `apb_spi_rand_vseq` |
| `BUG_10` | `rtl/apb_spi_master.sv` | Unmapped APB address (`> 0x24`) fails to assert `PSLVERR` | **CAUGHT** | `[CHECK FAIL][T09_UNMAP_WR_28] @24230000: got=0x00000000 exp=0x00000001` | `apb_spi_scoreboard` (`APB_ERR_*`) + `apb_spi_err_vseq` |

---

## Detailed Bug Breakdown

### `BUG_1`: Off-by-One TX FIFO Full Condition
- **Location**: `rtl/apb_spi_master.sv` (`tx_full_effective`)
- **Root Cause**: Compares `tx_count >= (FIFO_DEPTH - 1)` instead of `tx_count == FIFO_DEPTH`, falsely reporting `TX_FULL = 1` and rejecting the 16th entry with `PSLVERR`.
- **Detection**: `AST_FIFO_TX_FLAGS` immediately flags `(tx_full_eff != (tx_count == 16))` on the 15th push (`@15145000`), and `T06_fifo_boundaries` flags `T06_TX_FULL_14` and `T06_PUSH_OK_15`.

### `BUG_2`: APB3 `PSLVERR` Violation During `SETUP` Phase
- **Location**: `rtl/apb_spi_master.sv` (`pslverr` assignment)
- **Root Cause**: Asserts `pslverr` combinationally as soon as `psel && !penable` on an error address instead of gating with `psel && penable && pready`.
- **Detection**: Caught both by `apb_xfer` SETUP-phase check (`@1305000`) and SVA rule `AST_APB_PSLVERR_ONLY_ACCESS`.

### `BUG_3`: Sticky Interrupt Bit Fails to Clear on W1C
- **Location**: `rtl/apb_spi_master.sv` (`ADDR_INT_STAT` write case)
- **Root Cause**: `w1c_mask = {1'b0, pwdata[4:0]}` omits bit `[5]` (`XFER_DONE_IS`), leaving `INT_STAT[5]` stuck high after SW writes `32'h0000_0020`.
- **Detection**: `AST_W1C_CLEARS` flags `W1C write to INT_STAT failed to clear bits` (`@19025000`), and `T08_W1C_CLEARED` catches the nonzero readback.

### `BUG_4`: Wrong SPI Sampling Edge in `CPHA == 1`
- **Location**: `rtl/spi_shift_engine.sv` (`ST_CS_SETUP` / `ST_SHIFT`)
- **Root Cause**: Samples `miso_in` on the *leading* SCLK edge (`cpol -> ~cpol`) instead of the *trailing* edge (`~cpol -> cpol`) when `CPHA == 1`, capturing shifted/invalid bits.
- **Detection**: `T03_spi_modes_all4` catches `SPI_MRX_m01_f0_l0_lb0` mismatch (`got=0x2C exp=0x59`).

### `BUG_5`: CSR Hardware Reset Value Mismatch (`CLK_DIV`)
- **Location**: `rtl/apb_spi_master.sv` (`clk_div_q` reset branch)
- **Root Cause**: `clk_div_q` resets to `16'h0005` instead of documented `16'h0002`.
- **Detection**: `T01_reset_values` (`@110000: got=0x00000005 exp=0x00000002`) and UVM built-in `uvm_reg_hw_reset_seq`.

### `BUG_6`: Premature `CS_N` Deassertion Before Final SCLK Edge
- **Location**: `rtl/spi_shift_engine.sv` (`ST_SHIFT`)
- **Root Cause**: Deasserts `cs_n_q <= 4'b1111` during `half_cnt_q == last_half_q` before the final trailing edge completes.
- **Detection**: `AST_SPI_CS_NO_GLITCH` fires at `@1805000` (`CS_N deasserted or glitched mid-transfer`), and `spi_slave_bfm` catches `CS_N[0] deasserted after 7 bits (expected 8)`.

### `BUG_7`: LSB-First RX Bit-Order Reversal
- **Location**: `rtl/spi_shift_engine.sv` (`shift_rx_bit` & `rx_aligned`)
- **Root Cause**: Shifts received `miso_in` bits MSB-first (`{cur_rx[30:0], bit_in}`) even when `CTRL.LSB_FIRST == 1`, reversing the received byte/word.
- **Detection**: `T04_widths_and_bitorder` catches `SPI_MRX_m11_f0_l1_lb0` (`got=0x28 exp=0x14`, exact bit-reversal of `8'b0001_0100`).

### `BUG_8`: Missing `RX_OVF_IS` Flag on RX FIFO Overflow
- **Location**: `rtl/apb_spi_master.sv` (`hw_set_mask[IRQ_RX_OVF_BIT]`)
- **Root Cause**: Drops `rx_ovf_pulse` (`hw_set_mask[3] = 1'b0`), so software never learns an incoming SPI frame was dropped due to a full RX FIFO.
- **Detection**: `T07_rx_overflow` catches `T07_RX_OVF_IS` (`got=0 exp=1`) after pushing a 17th frame into a full 16-deep RX FIFO.

### `BUG_9`: Interrupt Mask Bypass (`INT_EN` Ignored)
- **Location**: `rtl/apb_spi_master.sv` (`irq` output assignment)
- **Root Cause**: Drives `irq = |int_stat_q` instead of `|(int_stat_q & int_en_q)`, raising spurious interrupts even when masked.
- **Detection**: `AST_IRQ_MASK_MATCH` triggers immediately (`@1505000`) as soon as any `INT_STAT` bit sets while `INT_EN == 0`, and `T08_IRQ_MASKED_0` also catches it.

### `BUG_10`: Unmapped APB Address Fails to Assert `PSLVERR`
- **Location**: `rtl/apb_spi_master.sv` (`apb_err_cond`)
- **Root Cause**: Drops `!addr_in_range` (`paddr > 8'h24`), silently returning `PSLVERR = 0` on accesses to unmapped offsets `0x28`–`0xFC`.
- **Detection**: `T09_apb_errors_and_waitstates` catches `T09_UNMAP_WR_28` & `T09_UNMAP_RD_FC` (`got=0 exp=1`), mirrored by `apb_spi_scoreboard::process_apb_item`.
