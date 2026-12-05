// =============================================================================
// Class: apb_spi_full_reg_test
// Description: Full UVM regression running coverage-closure + 80 random xfers.
// =============================================================================
class apb_spi_full_reg_test extends apb_spi_base_test;
    `uvm_component_utils(apb_spi_full_reg_test)

    function new(string name = "apb_spi_full_reg_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
        apb_spi_cov_closure_vseq cov_seq;
        apb_spi_rand_vseq        rand_seq;

        phase.raise_objection(this);
        cov_seq  = apb_spi_cov_closure_vseq::type_id::create("cov_seq");
        rand_seq = apb_spi_rand_vseq::type_id::create("rand_seq");
        if (!rand_seq.randomize() with { num_xfers == 80; }) begin
            `uvm_fatal("RANDFAIL", "apb_spi_full_reg_test randomize failed")
        end

        cov_seq.start(env.vsqr);
        rand_seq.start(env.vsqr);
        #200ns;
        phase.drop_objection(this);
    endtask

endclass : apb_spi_full_reg_test
