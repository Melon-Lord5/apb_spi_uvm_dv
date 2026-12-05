// =============================================================================
// Class: apb_spi_ral_test
// Description: Runs UVM RAL built-in hw_reset + bit_bash + W1C/RO checks.
// =============================================================================
class apb_spi_ral_test extends apb_spi_base_test;
    `uvm_component_utils(apb_spi_ral_test)

    function new(string name = "apb_spi_ral_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
        apb_spi_ral_vseq vseq;
        phase.raise_objection(this);
        vseq = apb_spi_ral_vseq::type_id::create("vseq");
        vseq.start(env.vsqr);
        #100ns;
        phase.drop_objection(this);
    endtask

endclass : apb_spi_ral_test
