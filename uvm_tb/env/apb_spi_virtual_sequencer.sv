// =============================================================================
// Class: apb_spi_virtual_sequencer
// Description: Coordinates APB3 Master Sequencer, SPI Slave Sequencer,
//              RAL Block, Scoreboard, and Coverage handles for virtual sequences.
// =============================================================================
class apb_spi_virtual_sequencer extends uvm_sequencer;
    `uvm_component_utils(apb_spi_virtual_sequencer)

    apb_sequencer      apb_sqr;
    spi_sequencer      spi_sqr;
    apb_spi_reg_block  reg_model;
    apb_spi_env_cfg    cfg;
    apb_spi_scoreboard scb;
    apb_spi_coverage   cov;

    function new(string name = "apb_spi_virtual_sequencer", uvm_component parent = null);
        super.new(name, parent);
    endfunction

endclass : apb_spi_virtual_sequencer
