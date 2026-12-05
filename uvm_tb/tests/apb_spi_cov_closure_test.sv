// =============================================================================
// Class: apb_spi_cov_closure_test
// Description: Directed coverage-closure test targeting 100% functional coverage.
// =============================================================================
class apb_spi_cov_closure_test extends apb_spi_base_test;
    `uvm_component_utils(apb_spi_cov_closure_test)

    function new(string name = "apb_spi_cov_closure_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
        apb_spi_cov_closure_vseq vseq;
        phase.raise_objection(this);
        vseq = apb_spi_cov_closure_vseq::type_id::create("vseq");
        vseq.start(env.vsqr);
        #100ns;
        phase.drop_objection(this);
    endtask

endclass : apb_spi_cov_closure_test
