// =============================================================================
// Package: apb_spi_agents_pkg
// Description: Packages shared configuration, APB3 Master Agent, and SPI
//              Reactive Slave Agent ahead of RAL and Environment packages.
// =============================================================================
package apb_spi_agents_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import apb_spi_pkg::*;

    `include "apb_spi_env_cfg.sv"
    `include "apb_seq_item.sv"
    `include "apb_sequencer.sv"
    `include "apb_driver.sv"
    `include "apb_monitor.sv"
    `include "apb_agent.sv"
    `include "spi_seq_item.sv"
    `include "spi_sequencer.sv"
    `include "spi_slave_driver.sv"
    `include "spi_monitor.sv"
    `include "spi_agent.sv"

endpackage : apb_spi_agents_pkg
