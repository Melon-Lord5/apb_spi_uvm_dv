// =============================================================================
// Class: apb_spi_rand_test
// Description: Constrained-random stress test (80 randomized SPI transfers).
// =============================================================================
class apb_spi_rand_test extends apb_spi_base_test;
    `uvm_component_utils(apb_spi_rand_test)

    function new(string name = "apb_spi_rand_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
        apb_spi_rand_vseq vseq;
        phase.raise_objection(this);
        vseq = apb_spi_rand_vseq::type_id::create("vseq");
        if (!vseq.randomize() with { num_xfers == 80; }) begin
            `uvm_fatal("RANDFAIL", "apb_spi_rand_test randomize failed")
        end
        vseq.start(env.vsqr);
        #100ns;
        phase.drop_objection(this);
    endtask

endclass : apb_spi_rand_test
