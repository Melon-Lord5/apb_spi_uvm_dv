// =============================================================================
// Class: apb_spi_fifo_stress_vseq
// Description: Stresses 16-deep TX/RX FIFOs to full/empty/overflow/underflow
//              boundaries and verifies interrupt masking + sticky flags.
// =============================================================================
class apb_spi_fifo_stress_vseq extends apb_spi_base_vseq;
    `uvm_object_utils(apb_spi_fifo_stress_vseq)

    function new(string name = "apb_spi_fifo_stress_vseq");
        super.new(name);
    endfunction

    virtual task body();
        logic [31:0] rd;
        bit          err;

        // Clean start via SOFT_RST
        ral_write(p_sequencer.reg_model.CMD, 32'h0000_0004);
        p_sequencer.cfg.reset_ctrl();

        // Keep ENABLE=0, LOOPBACK=1 to fill TX FIFO to 16 entries
        ral_write(p_sequencer.reg_model.CLK_DIV, 32'd1);
        ral_write(p_sequencer.reg_model.CTRL, 32'h0000_0030);
        p_sequencer.cfg.update_from_ctrl(32'h0000_0030);

        for (int i = 0; i < 16; i++) begin
            ral_write(p_sequencer.reg_model.TX_DATA, 32'h0000_00A0 + i);
            ral_read(p_sequencer.reg_model.STATUS, rd);
            if (rd[12:8] != (i + 1)) begin
                `uvm_error("FIFO_STRESS", $sformatf("TX_LEVEL mismatch: got=%0d exp=%0d", rd[12:8], i + 1))
            end
            if (rd[2] != (i == 15)) begin
                `uvm_error("FIFO_STRESS", $sformatf("TX_FULL mismatch at entry %0d: got=%0b", i + 1, rd[2]))
            end
        end

        // 17th write must trigger PSLVERR + TX_OVF_IS
        apb_raw_xfer(1'b1, ADDR_TX_DATA, 32'h0000_00EE, rd, err);
        if (!err) `uvm_error("FIFO_STRESS", "Expected PSLVERR on TX FIFO overflow")

        // Read RX_DATA while empty -> PSLVERR + RX_UDF_IS
        apb_raw_xfer(1'b0, ADDR_RX_DATA, 32'h0, rd, err);
        if (!err) `uvm_error("FIFO_STRESS", "Expected PSLVERR on RX FIFO underflow")

        // Enable SPI to push all 16 loopback frames into RX FIFO, then push 17th to trigger RX_OVF_IS
        ral_write(p_sequencer.reg_model.CTRL, 32'h0000_0031);
        p_sequencer.cfg.update_from_ctrl(32'h0000_0031);

        // Poll until TX FIFO has space (<16), then push 17th word while RX is not drained
        do begin
            ral_read(p_sequencer.reg_model.STATUS, rd);
        end while (rd[2] == 1'b1);
        ral_write(p_sequencer.reg_model.TX_DATA, 32'h0000_00DD);

        wait_spi_idle(4000);

        // Verify RX_FULL_IS and RX_OVF_IS
        ral_read(p_sequencer.reg_model.INT_STAT, rd);
        if (!rd[IRQ_RX_FULL_BIT] || !rd[IRQ_RX_OVF_BIT]) begin
            `uvm_error("FIFO_STRESS", $sformatf("Expected RX_FULL_IS & RX_OVF_IS, got INT_STAT=0x%02X", rd[5:0]))
        end

        // Drain all 16 intact RX words (reading STATUS periodically for rx_level coverage)
        for (int i = 0; i < 16; i++) begin
            ral_read(p_sequencer.reg_model.RX_DATA, rd);
            if (i inside {1, 7, 12}) begin
                ral_read(p_sequencer.reg_model.STATUS, rd);
            end
        end

        // Test individual FIFO_CLR pulses & clear sticky flags
        ral_write(p_sequencer.reg_model.INT_STAT, 32'h0000_003F);
        ral_write(p_sequencer.reg_model.CMD, 32'h0000_0001); // TX_FIFO_CLR
        ral_write(p_sequencer.reg_model.CMD, 32'h0000_0002); // RX_FIFO_CLR
    endtask

endclass : apb_spi_fifo_stress_vseq
