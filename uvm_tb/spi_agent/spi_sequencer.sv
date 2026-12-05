// =============================================================================
// Class: spi_sequencer
// Description: UVM Sequencer for reactive SPI Slave Responder items.
// =============================================================================
class spi_sequencer extends uvm_sequencer #(spi_seq_item);
    `uvm_component_utils(spi_sequencer)

    function new(string name = "spi_sequencer", uvm_component parent = null);
        super.new(name, parent);
    endfunction

endclass : spi_sequencer
