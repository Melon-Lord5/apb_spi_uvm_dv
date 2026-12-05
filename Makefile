# =============================================================================
# Makefile: APB3-to-SPI Master Verification Project (Verilator + Yosys + Python)
# Note: Uses space-free /tmp/apb_spi_build for Verilator Mdir to avoid issues
#       with spaces in parent directory paths.
# =============================================================================

VERILATOR ?= verilator
YOSYS     ?= yosys
PYTHON    ?= python3
BUILD_DIR := /tmp/apb_spi_build

RTL_FILES := rtl/apb_spi_pkg.sv rtl/sync_fifo.sv rtl/spi_shift_engine.sv rtl/apb_spi_master.sv
YOSYS_RTL := rtl/sync_fifo.sv rtl/spi_shift_engine.sv rtl/apb_spi_master.sv
SVA_FILES := sva/apb_spi_sva.sv
TB_FILES  := local_tb/spi_slave_bfm.sv local_tb/tb_apb_spi_local.sv

VFLAGS_LINT := --lint-only -Wall -Werror-UNUSED -Werror-UNDRIVEN -Werror-LATCH -Werror-WIDTH -Werror-COMBDLY -Werror-BLKSEQ -Irtl
VFLAGS_SIM  := --binary --timing --assert --build-jobs 0 -Wall -Wno-DECLFILENAME -Wno-TIMESCALEMOD -Wno-SYNCASYNCNET -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-BLKSEQ -Irtl

.PHONY: all lint elab sim bug_regression clean

all: lint elab sim bug_regression

lint:
	$(VERILATOR) $(VFLAGS_LINT) --top-module apb_spi_master $(RTL_FILES)
	$(VERILATOR) --lint-only -Wall -Wno-DECLFILENAME -Wno-TIMESCALEMOD -Wno-UNUSEDSIGNAL --top-module apb_spi_sva $(SVA_FILES)
	@echo "[PASS] RTL and SVA lint passed."

elab:
	$(YOSYS) -q -p "read_verilog -sv -Irtl $(YOSYS_RTL); hierarchy -check -top apb_spi_master; proc"
	@echo "[PASS] Yosys elaboration check passed with 0 errors."

sim: lint
	mkdir -p $(BUILD_DIR)/clean
	$(VERILATOR) $(VFLAGS_SIM) --Mdir $(BUILD_DIR)/clean --top-module tb_apb_spi_local $(RTL_FILES) $(SVA_FILES) $(TB_FILES)
	$(BUILD_DIR)/clean/Vtb_apb_spi_local

bug_regression:
	$(PYTHON) local_tb/run_bug_regression.py

clean:
	rm -rf $(BUILD_DIR) local_tb/regression_results.log
