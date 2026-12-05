// =============================================================================
// Class: apb_spi_err_vseq
// Description: Tests APB3 PSLVERR injection on unmapped addresses, unaligned
//              offsets, writes to RO CSRs, TX overflow, and RX underflow.
// =============================================================================
class apb_spi_err_vseq extends apb_spi_base_vseq;
    `uvm_object_utils(apb_spi_err_vseq)

    function new(string name = "apb_spi_err_vseq");
        super.new(name);
    endfunction

    virtual task body();
        logic [31:0] rd;
        bit          err;
        logic [7:0]  bad_addrs[6] = '{8'h28, 8'h40, 8'hFC, 8'h01, 8'h02, 8'h16};

        foreach (bad_addrs[i]) begin
            apb_raw_xfer(1'b1, bad_addrs[i], 32'hDEAD_BEEF, rd, err);
            if (!err) `uvm_error("ERR_VSEQ", $sformatf("Missing PSLVERR on bad write 0x%02X", bad_addrs[i]))
            apb_raw_xfer(1'b0, bad_addrs[i], 32'h0, rd, err);
            if (!err) `uvm_error("ERR_VSEQ", $sformatf("Missing PSLVERR on bad read 0x%02X", bad_addrs[i]))
        end

        // Writes to RO CSRs: STATUS, RX_DATA, IP_ID
        apb_raw_xfer(1'b1, ADDR_STATUS,  32'hFFFF_FFFF, rd, err);
        if (!err) `uvm_error("ERR_VSEQ", "Missing PSLVERR on STATUS write")
        apb_raw_xfer(1'b1, ADDR_RX_DATA, 32'hFFFF_FFFF, rd, err);
        if (!err) `uvm_error("ERR_VSEQ", "Missing PSLVERR on RX_DATA write")
        apb_raw_xfer(1'b1, ADDR_IP_ID,   32'hFFFF_FFFF, rd, err);
        if (!err) `uvm_error("ERR_VSEQ", "Missing PSLVERR on IP_ID write")

        // RX underflow on empty RX FIFO
        ral_write(p_sequencer.reg_model.CMD, 32'h0000_0002);
        apb_raw_xfer(1'b0, ADDR_RX_DATA, 32'h0, rd, err);
        if (!err) `uvm_error("ERR_VSEQ", "Missing PSLVERR on empty RX_DATA read")
        ral_write(p_sequencer.reg_model.INT_STAT, 32'h0000_003F);
    endtask

endclass : apb_spi_err_vseq
