#!/usr/bin/env bash
# =============================================================================
# Synopsys VCS UVM 1.2 + Functional/Code/Assertion Coverage Run Script
# =============================================================================
set -euo pipefail

TEST_NAME="${1:-apb_spi_full_reg_test}"

vcs -full64 -sverilog -ntb_opts uvm-1.2 -timescale=1ns/1ps \
    -cm line+cond+fsm+tgl+branch+assert \
    -debug_access+all \
    -f eda_playground/uvm_files.f \
    -top tb_uvm_top \
    -o simv

./simv +UVM_TESTNAME="${TEST_NAME}" +UVM_VERBOSITY=UVM_MEDIUM \
    -cm line+cond+fsm+tgl+branch+assert \
    -l "sim_${TEST_NAME}.log"

urg -dir simv.vdb -report urgReport
echo "Coverage report generated in urgReport/dashboard.html"
