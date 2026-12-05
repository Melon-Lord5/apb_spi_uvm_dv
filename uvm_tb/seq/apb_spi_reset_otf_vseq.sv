// =============================================================================
// Class: apb_spi_reset_otf_vseq
// Description: Verifies mid-transfer CMD.SOFT_RST and hardware presetn
//              reset-on-the-fly recovery followed by clean golden transfers.
// =============================================================================
class apb_spi_reset_otf_vseq extends apb_spi_base_vseq;
    `uvm_object_utils(apb_spi_reset_otf_vseq)

    virtual reset_if rst_vif;

    function new(string name = "apb_spi_reset_otf_vseq");
        super.new(name);
    endfunction

    virtual task body();
        logic [31:0] rd;

        if (!uvm_config_db#(virtual reset_if)::get(null, "", "reset_vif", rst_vif)) begin
            `uvm_fatal("NORSTVIF", "apb_spi_reset_otf_vseq could not get reset_vif")
        end

        // 1. Mid-transfer SOFT_RST
        ral_write(p_sequencer.reg_model.CLK_DIV, 32'd4);
        ral_write(p_sequencer.reg_model.CTRL, 32'h0000_0231); // 32b loopback enable
        p_sequencer.cfg.cur_clk_div = 16'd4;
        p_sequencer.cfg.update_from_ctrl(32'h0000_0231);
        ral_write(p_sequencer.reg_model.TX_DATA, 32'hDEAD_BEEF);
        #200ns;
        p_sequencer.cfg.soft_rst_active = 1'b1;
        ral_write(p_sequencer.reg_model.CMD, 32'h0000_0004); // SOFT_RST mid-frame
        #20ns;
        p_sequencer.cfg.soft_rst_active = 1'b0;
        p_sequencer.reg_model.reset();
        ral_read(p_sequencer.reg_model.CLK_DIV, rd);
        if (rd !== RST_CLK_DIV) begin
            `uvm_error("RST_OTF", $sformatf("Post-SOFT_RST CLK_DIV mismatch: 0x%08X", rd))
        end

        // 2. Mid-transfer hardware presetn reset-on-the-fly
        ral_write(p_sequencer.reg_model.CLK_DIV, 32'd4);
        ral_write(p_sequencer.reg_model.CTRL, 32'h0000_0231);
        p_sequencer.cfg.cur_clk_div = 16'd4;
        p_sequencer.cfg.update_from_ctrl(32'h0000_0231);
        ral_write(p_sequencer.reg_model.TX_DATA, 32'hCAFE_1234);
        #250ns;

        rst_vif.pulse_reset(6);
        p_sequencer.reg_model.reset();
        if (p_sequencer.scb != null) p_sequencer.scb.reset_golden_model();
        if (p_sequencer.cov != null) p_sequencer.cov.sample_reset_otf();

        // 3. Clean post-reset transfer to confirm full recovery
        run_spi_frame(1'b0, 1'b0, 1'b0, 1'b0, 2'd0, 2'b01, 16'd1, 32'h0000_4321, 32'h0000_8765);
    endtask

endclass : apb_spi_reset_otf_vseq
