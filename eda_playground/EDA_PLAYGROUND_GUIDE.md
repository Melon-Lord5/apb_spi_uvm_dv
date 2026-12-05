# EDA Playground & Commercial Simulator Guide (UVM 1.2 + RAL + SVA)

> **Simulator Note**: Open-source Verilator 5.032 (used for local RTL linting and self-checking regression) does not support full UVM 1.2 class randomization, RAL, or covergroups. This guide provides instructions to run the complete UVM 1.2 + RAL + SVA suite on **EDA Playground** or commercial **Questa / VCS / Xcelium / Riviera-PRO**.

---

## 1. Quick Setup on EDA Playground (<https://edaplayground.com>)

1. **Testbench + Design**: Select **SystemVerilog / UVM**.
2. **UVM / OVM**: Select **UVM 1.2**.
3. **Tools & Simulators**: Choose any of:
   - **Siemens Questa** (recommended for clean RAL + covergroup reporting)
   - **Synopsys VCS**
   - **Cadence Xcelium**
   - **Aldec Riviera-PRO**
4. **Files to Upload / Include**:
   - Upload/attach the files listed in [uvm_files.f](uvm_files.f) preserving folder paths (or place all `+incdir+` directories flat and adjust `uvm_files.f`).
   - Note: `rtl/apb_spi_defs.svh` must remain in the `+incdir+rtl` search path, and `sva/apb_spi_bind.sv` must remain in the `+incdir+sva` search path because `tb_uvm_top.sv` pulls it in via `` `include "apb_spi_bind.sv" ``.

---

## 2. Simulator Compile & Run Options

### A. Siemens QuestaSim (`run_questa.do`)
- **Compile Options**:
  ```text
  +acc -sv +cover=bcfst +incdir+rtl +incdir+sva +incdir+uvm_tb +incdir+uvm_tb/apb_agent +incdir+uvm_tb/spi_agent +incdir+uvm_tb/ral +incdir+uvm_tb/env +incdir+uvm_tb/seq +incdir+uvm_tb/tests
  ```
- **Run Options**:
  ```text
  -voptargs="+acc" -coverage +UVM_TESTNAME=apb_spi_full_reg_test +UVM_VERBOSITY=UVM_MEDIUM
  ```
- **Coverage Extraction (DO file / TCL)**:
  ```tcl
  coverage save -onexit cov.ucdb
  run -all
  coverage report -detail -cvg -assert -codeAll
  ```

### B. Synopsys VCS (`run_vcs.sh`)
- **Compile Options**:
  ```text
  -sverilog -ntb_opts uvm-1.2 -timescale=1ns/1ps -cm line+cond+fsm+tgl+branch+assert +incdir+rtl +incdir+sva +incdir+uvm_tb +incdir+uvm_tb/apb_agent +incdir+uvm_tb/spi_agent +incdir+uvm_tb/ral +incdir+uvm_tb/env +incdir+uvm_tb/seq +incdir+uvm_tb/tests
  ```
- **Run Options**:
  ```text
  +UVM_TESTNAME=apb_spi_full_reg_test +UVM_VERBOSITY=UVM_MEDIUM -cm line+cond+fsm+tgl+branch+assert
  ```
- **Coverage Report**: `urg -dir simv.vdb -report urgReport`

### C. Cadence Xcelium
- **Compile + Run Command**:
  ```bash
  xrun -64bit -sv -uvm -uvmhome CDNS-1.2 -timescale 1ns/1ps \
       -coverage all -covoverwrite \
       -f eda_playground/uvm_files.f \
       -top tb_uvm_top \
       +UVM_TESTNAME=apb_spi_full_reg_test +UVM_VERBOSITY=UVM_MEDIUM
  ```

### D. Aldec Riviera-PRO
- **Run Options**:
  ```text
  +access+r +UVM_TESTNAME=apb_spi_full_reg_test +UVM_VERBOSITY=UVM_MEDIUM
  ```

---

## 3. Available `+UVM_TESTNAME` Regression List

| Test Name | Purpose |
| :--- | :--- |
| `apb_spi_smoke_test` | Quick 8-transfer sanity test (APB + SPI + RAL + SVA) |
| `apb_spi_ral_test` | Built-in `uvm_reg_hw_reset_seq`, `uvm_reg_bit_bash_seq`, RO reject & W1C check |
| `apb_spi_rand_test` | 80 constrained-random SPI transfers across all modes, widths, dividers, CS |
| `apb_spi_fifo_stress_test` | 16-deep TX/RX FIFO full, empty, TX overflow, RX overflow, RX underflow |
| `apb_spi_err_test` | Unmapped/unaligned APB addresses & RO write `PSLVERR` checks |
| `apb_spi_reset_otf_test` | Mid-frame `CMD.SOFT_RST` and hardware `presetn` reset-on-the-fly recovery |
| `apb_spi_cov_closure_test` | Directed 128-bin cross-coverage sweep + mode transitions + all error/FIFO bins |
| `apb_spi_full_reg_test` | **Full Regression**: `apb_spi_cov_closure_vseq` + 80 random transfers |

---

## 4. Testing Bug Injection in UVM (Optional)
Add `-DBUG_1` through `-DBUG_10` to the simulator compile flags to verify that the UVM scoreboard, RAL checks, and bound SVA assertions catch each injected silicon bug in UVM mode as well.
