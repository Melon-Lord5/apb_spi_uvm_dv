// =============================================================================
// Class: apb_spi_smoke_test
// Description: Sanity smoke test verifying basic loopback + external SPI frames.
// =============================================================================
class apb_spi_smoke_test extends apb_spi_base_test;
    `uvm_component_utils(apb_spi_smoke_test)

    function new(string name = "apb_spi_smoke_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
        apb_spi_rand_vseq rseq;
        phase.raise_objection(this);
        rseq = apb_spi_rand_vseq::type_id::create("rseq");
        if (!rseq.randomize() with { num_xfers == 8; }) begin
            `uvm_fatal("RANDFAIL", "Smoke randomize failed")
        end
        rseq.start(env.vsqr);
        #100ns;
        phase.drop_objection(this);
    endtask

endclass : apb_spi_smoke_test
