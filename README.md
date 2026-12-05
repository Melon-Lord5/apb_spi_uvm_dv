# APB3-to-SPI Master Controller — SystemVerilog + UVM 1.2 + RAL + SVA Verification Suite

A Design Verification (DV) project verifying a synthesizable **APB3-to-SPI Master Controller (`apb_spi_master`)** with dual 16-deep TX/RX FIFOs, 10 Control & Status Registers (`RW`/`RO`/`W1C`/`WO`/Reserved), 20 bound SVA protocol assertions, 10-bug RTL mutation testing, and a complete **UVM 1.2 + RAL + Functional Coverage** environment.

---

## Verification Summary

| Flow | Tools Used | Status | Observed Scope |
| :--- | :--- | :---: | :--- |
| **RTL & SVA Static Lint** | Verilator 5.032 (`--lint-only -Wall -Werror-*`) | **VERIFIED** | 0 warnings / 0 errors on Clean RTL, SVA, and `BUG_1..BUG_10` |
| **Synthesis Elaboration** | Yosys 0.52 (`hierarchy -check -top apb_spi_master; proc`) | **VERIFIED** | 0 errors (`apb_spi_master` fully synthesizable) |
| **Self-Checking + SVA Regression** | Verilator 5.032 (`--binary --timing --assert`) | **VERIFIED** | `11/11` tests PASS, `448` scoreboard matches, `164,320` SVA evaluations, `0` errors |
| **10-Bug Mutation Regression** | Verilator 5.032 + [run_bug_regression.py](local_tb/run_bug_regression.py) | **VERIFIED** | **Clean PASS**, **10 / 10 Bugs Caught (`BUG_1..BUG_10`)** |
| **UVM 1.2 + RAL + Covergroups** | Siemens QuestaSim 2025.2 (EDA Playground) | **VERIFIED (100%)** | `apb_spi_full_reg_test` **PASSED** (`UVM_ERROR=0`, `10,445` scoreboard matches, `20/20` SVA `100.00%`, **`100.00%` functional coverage (`212/212` bins: `cg_apb_csr=100%`, `cg_spi_xfer=100%`, `cg_fifo_irq=100%`)**) |

---

## Architecture Overview

- **DUT (`rtl/`)**:
  - **APB3 Slave Interface**: 0-wait-state CSR access (`0x00`–`0x10`, `0x1C`–`0x24`), 1-wait-state data port access (`TX_DATA` `0x14`, `RX_DATA` `0x18`), `PSLVERR` on unmapped/unaligned addresses, RO writes, TX overflow, and RX underflow.
  - **SPI Master Engine**: All 4 `(CPOL, CPHA)` modes, 8/16/32-bit frames, MSB/LSB-first bit order, internal loopback, 4 active-low `cs_n` lines, `AUTO_CS` / manual CS, and programmable `CLK_DIV`.
  - **16-Deep TX/RX FIFOs & W1C Interrupts**: 6 maskable interrupt sources (`TX_EMPTY`, `RX_FULL`, `TX_OVF`, `RX_OVF`, `RX_UDF`, `XFER_DONE`) with hardware-priority simultaneous W1C clearing.
- **UVM 1.2 Environment (`uvm_tb/`)**:
  - **Active APB3 Master Agent** (`apb_agent/`) + **Reactive SPI Slave Responder Agent** (`spi_agent/`) with clocking blocks (`mst_cb`, `mon_cb`, `slv_cb`).
  - **Full UVM RAL (`apb_spi_reg_pkg.sv`)**: All 10 CSRs, `apb_reg_adapter`, explicit `uvm_reg_predictor` (`set_auto_predict(0)`), built-in `uvm_reg_hw_reset_seq` + `uvm_reg_bit_bash_seq` + custom W1C/RO checks.
  - **Scoreboard & Coverage (`env/`)**: Dual-`uvm_tlm_analysis_fifo` Golden Reference Scoreboard + 3 covergroups (`cg_apb_csr`, `cg_spi_xfer`, `cg_fifo_irq`) with explicit, illegal, ignore, transition, and 128-bin cross coverage.
  - **7 Virtual Sequences & 9 Tests**: Smoke, RAL, Constrained-Random, FIFO Stress, Error Injection, Reset-on-the-Fly (`CMD.SOFT_RST` + async `presetn`), Coverage Closure, and Full Regression.
- **SVA Protocol Checker (`sva/`)**: 20 concurrent assertions + 6 cover properties bound via SystemVerilog `bind` ([apb_spi_bind.sv](sva/apb_spi_bind.sv)), with a cycle-accurate Verilator mirror executing all 20 rules live locally.

---

## Directory Structure

```text
apb_spi_uvm_dv/
├── rtl/                        # Synthesizable DUT + 10 `ifdef BUG_1..BUG_10 hooks
│   ├── apb_spi_defs.svh
│   ├── apb_spi_pkg.sv
│   ├── sync_fifo.sv
│   ├── spi_shift_engine.sv
│   └── apb_spi_master.sv
├── sva/                        # 20 Concurrent SVA assertions + 6 cover properties
│   ├── apb_spi_sva.sv
│   └── apb_spi_bind.sv
├── local_tb/                   # Local Verilator runnable suite & 10-bug mutation script
│   ├── spi_slave_bfm.sv
│   ├── tb_apb_spi_local.sv
│   └── run_bug_regression.py
├── uvm_tb/                     # Complete UVM 1.2 + RAL + Functional Coverage suite
│   ├── apb_if.sv / spi_if.sv
│   ├── apb_agent/              # Active APB3 Master UVM Agent
│   ├── spi_agent/              # Reactive SPI Slave Responder UVM Agent
│   ├── ral/                    # 10-CSR UVM RAL block + apb_reg_adapter
│   ├── env/                    # Env, cfg, dual-FIFO scoreboard, coverage, virtual sequencer
│   ├── seq/                    # 7 Virtual sequences (RAL, rand, FIFO, err, reset-OTF, closure)
│   ├── tests/                  # 9 UVM tests (base, smoke, ral, rand, fifo, err, reset_otf, closure, full)
│   ├── apb_spi_agents_pkg.sv
│   ├── apb_spi_tb_pkg.sv
│   └── tb_uvm_top.sv
├── eda_playground/             # Turnkey Questa / VCS / Xcelium / Riviera-PRO package
│   ├── design.sv
│   ├── testbench.sv
│   ├── uvm_files.f
│   ├── run_questa.do
│   ├── run_vcs.sh
│   └── EDA_PLAYGROUND_GUIDE.md
├── docs/                       # Verification documentation
│   ├── VERIFICATION_PLAN.md
│   ├── UVM_AND_SVA_GUIDE.md
│   └── BUG_INJECTION_REPORT.md
└── Makefile
```

---

## Quick Start

### 1. Run Local Verification (Verilator + Yosys)
```bash
make lint             # Verilator strict lint on RTL & SVA
make elab             # Yosys synthesis elaboration check
make sim              # Clean DUT simulation (T01..T11 + 120 random xfers + 20 SVA rules)
make bug_regression   # Clean + all 10 injected bugs (BUG_1..BUG_10)
```

### 2. Run UVM 1.2 + RAL + Coverage on EDA Playground / Commercial Simulators
Follow [eda_playground/EDA_PLAYGROUND_GUIDE.md](eda_playground/EDA_PLAYGROUND_GUIDE.md) with [uvm_files.f](eda_playground/uvm_files.f) and `+UVM_TESTNAME=apb_spi_full_reg_test`.

---

## Documentation

1. [Verification Plan & Topology](docs/VERIFICATION_PLAN.md)
2. [UVM & SVA Architecture Guide](docs/UVM_AND_SVA_GUIDE.md)
3. [10-Bug Injection Report](docs/BUG_INJECTION_REPORT.md)
