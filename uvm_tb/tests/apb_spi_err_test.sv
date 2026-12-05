// =============================================================================
// Class: apb_spi_err_test
// Description: Verifies APB3 PSLVERR injection across invalid addresses & RO writes.
// =============================================================================
class apb_spi_err_test extends apb_spi_base_test;
    `uvm_component_utils(apb_spi_err_test)

    function new(string name = "apb_spi_err_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
        apb_spi_err_vseq vseq;
        phase.raise_objection(this);
        vseq = apb_spi_err_vseq::type_id::create("vseq");
        vseq.start(env.vsqr);
        #100ns;
        phase.drop_objection(this);
    endtask

endclass : apb_spi_err_test
