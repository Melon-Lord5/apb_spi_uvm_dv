// =============================================================================
// Class: apb_spi_fifo_stress_test
// Description: Exercises 16-deep TX/RX FIFO full/empty/overflow/underflow bounds.
// =============================================================================
class apb_spi_fifo_stress_test extends apb_spi_base_test;
    `uvm_component_utils(apb_spi_fifo_stress_test)

    function new(string name = "apb_spi_fifo_stress_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual task run_phase(uvm_phase phase);
        apb_spi_fifo_stress_vseq vseq;
        phase.raise_objection(this);
        vseq = apb_spi_fifo_stress_vseq::type_id::create("vseq");
        vseq.start(env.vsqr);
        #100ns;
        phase.drop_objection(this);
    endtask

endclass : apb_spi_fifo_stress_test
