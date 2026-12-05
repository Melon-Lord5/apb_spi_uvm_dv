// =============================================================================
// Class: apb_spi_reset_otf_test
// Description: Tests mid-transfer SOFT_RST and hardware presetn reset-on-the-fly.
// =============================================================================
class apb_spi_reset_otf_test extends apb_spi_base_test;
    `uvm_component_utils(apb_spi_reset_otf_test)

    function new(string name = "apb_spi_reset_otf_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
        apb_spi_reset_otf_vseq vseq;
        phase.raise_objection(this);
        vseq = apb_spi_reset_otf_vseq::type_id::create("vseq");
        vseq.start(env.vsqr);
        #100ns;
        phase.drop_objection(this);
    endtask

endclass : apb_spi_reset_otf_test
