// =============================================================================
// Class: apb_spi_ral_vseq
// Description: Executes UVM RAL built-in sequences (uvm_reg_hw_reset_seq and
//              uvm_reg_bit_bash_seq) plus explicit RO/W1C verification.
// =============================================================================
class apb_spi_ral_vseq extends apb_spi_base_vseq;
    `uvm_object_utils(apb_spi_ral_vseq)

    function new(string name = "apb_spi_ral_vseq");
        super.new(name);
    endfunction

    virtual task body();
        uvm_reg_hw_reset_seq  hw_rst_seq;
        uvm_reg_bit_bash_seq  bit_bash_seq;
        uvm_status_e          st;
        uvm_reg_data_t        rdata;
        logic [31:0]          rd32;

        `uvm_info("RAL_VSEQ", "Running uvm_reg_hw_reset_seq...", UVM_LOW)
        hw_rst_seq = uvm_reg_hw_reset_seq::type_id::create("hw_rst_seq");
        hw_rst_seq.model = p_sequencer.reg_model;
        hw_rst_seq.start(null);

        `uvm_info("RAL_VSEQ", "Running uvm_reg_bit_bash_seq...", UVM_LOW)
        bit_bash_seq = uvm_reg_bit_bash_seq::type_id::create("bit_bash_seq");
        bit_bash_seq.model = p_sequencer.reg_model;
        bit_bash_seq.start(null);

        // Soft reset to clean CSR defaults after bit-bash
        ral_write(p_sequencer.reg_model.CMD, 32'h0000_0004);

        // Verify RO registers reject writes with PSLVERR (UVM_NOT_OK) and preserve data
        p_sequencer.reg_model.IP_ID.write(st, 32'hDEAD_BEEF, UVM_FRONTDOOR, .parent(this));
        if (st != UVM_NOT_OK) begin
            `uvm_error("RAL_RO", "Expected UVM_NOT_OK when writing RO IP_ID")
        end
        p_sequencer.reg_model.IP_ID.read(st, rdata, UVM_FRONTDOOR, .parent(this));
        if (rdata !== 32'h5350_4901) begin
            `uvm_error("RAL_RO", $sformatf("IP_ID corrupted: 0x%08X", rdata))
        end

        // Trigger XFER_DONE_IS & verify W1C clears bit[5] (catches BUG_3)
        run_spi_frame(1'b0, 1'b0, 1'b0, 1'b1, 2'd0, 2'b00, 16'd1, 32'h0000_00A5, 32'h0);
        ral_read(p_sequencer.reg_model.INT_STAT, rd32);
        if (!rd32[IRQ_XFER_DONE_BIT]) begin
            `uvm_error("RAL_W1C", "Expected XFER_DONE_IS to be set after SPI frame")
        end
        ral_write(p_sequencer.reg_model.INT_STAT, (32'h1 << IRQ_XFER_DONE_BIT));
        ral_read(p_sequencer.reg_model.INT_STAT, rd32);
        if (rd32[IRQ_XFER_DONE_BIT]) begin
            `uvm_error("RAL_W1C", "W1C failed to clear INT_STAT[5] (XFER_DONE_IS)")
        end
        ral_write(p_sequencer.reg_model.INT_STAT, 32'h0000_003F);
    endtask

endclass : apb_spi_ral_vseq
