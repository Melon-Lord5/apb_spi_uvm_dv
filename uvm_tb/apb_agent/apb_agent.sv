// =============================================================================
// Class: apb_agent
// Description: UVM Agent wrapping apb_monitor, apb_sequencer, and apb_driver.
// =============================================================================
class apb_agent extends uvm_agent;
    `uvm_component_utils(apb_agent)

    apb_sequencer sqr;
    apb_driver    drv;
    apb_monitor   mon;

    uvm_analysis_port #(apb_seq_item) apb_ap;

    function new(string name = "apb_agent", uvm_component parent = null);
        super.new(name, parent);
        apb_ap = new("apb_ap", this);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        mon = apb_monitor::type_id::create("mon", this);
        if (get_is_active() == UVM_ACTIVE) begin
            sqr = apb_sequencer::type_id::create("sqr", this);
            drv = apb_driver::type_id::create("drv", this);
        end
    endfunction

    virtual function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        mon.apb_ap.connect(apb_ap);
        if (get_is_active() == UVM_ACTIVE) begin
            drv.seq_item_port.connect(sqr.seq_item_export);
        end
    endfunction

endclass : apb_agent
