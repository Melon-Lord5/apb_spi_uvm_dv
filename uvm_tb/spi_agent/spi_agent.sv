// =============================================================================
// Class: spi_agent
// Description: UVM Agent wrapping spi_monitor, spi_sequencer, and spi_slave_driver.
// =============================================================================
class spi_agent extends uvm_agent;
    `uvm_component_utils(spi_agent)

    spi_sequencer    sqr;
    spi_slave_driver drv;
    spi_monitor      mon;

    uvm_analysis_port #(spi_seq_item) spi_ap;

    function new(string name = "spi_agent", uvm_component parent = null);
        super.new(name, parent);
        spi_ap = new("spi_ap", this);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        mon = spi_monitor::type_id::create("mon", this);
        if (get_is_active() == UVM_ACTIVE) begin
            sqr = spi_sequencer::type_id::create("sqr", this);
            drv = spi_slave_driver::type_id::create("drv", this);
        end
    endfunction

    virtual function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        mon.spi_ap.connect(spi_ap);
        if (get_is_active() == UVM_ACTIVE) begin
            drv.seq_item_port.connect(sqr.seq_item_export);
        end
    endfunction

endclass : spi_agent
