// =============================================================================
// Package: apb_spi_tb_pkg
// Description: Top-level UVM 1.2 Testbench Package compiling environment,
//              virtual sequences, and all UVM tests in strict dependency order.
// =============================================================================
package apb_spi_tb_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import apb_spi_pkg::*;
    import apb_spi_agents_pkg::*;
    import apb_spi_reg_pkg::*;

    `include "apb_spi_scoreboard.sv"
    `include "apb_spi_coverage.sv"
    `include "apb_spi_virtual_sequencer.sv"
    `include "apb_spi_env.sv"

    `include "apb_spi_base_vseq.sv"
    `include "apb_spi_ral_vseq.sv"
    `include "apb_spi_rand_vseq.sv"
    `include "apb_spi_fifo_stress_vseq.sv"
    `include "apb_spi_err_vseq.sv"
    `include "apb_spi_reset_otf_vseq.sv"
    `include "apb_spi_cov_closure_vseq.sv"

    `include "apb_spi_base_test.sv"
    `include "apb_spi_smoke_test.sv"
    `include "apb_spi_ral_test.sv"
    `include "apb_spi_rand_test.sv"
    `include "apb_spi_fifo_stress_test.sv"
    `include "apb_spi_err_test.sv"
    `include "apb_spi_reset_otf_test.sv"
    `include "apb_spi_cov_closure_test.sv"
    `include "apb_spi_full_reg_test.sv"

endpackage : apb_spi_tb_pkg
