// =============================================================================
// Class: apb_spi_base_vseq
// Description: Base Virtual Sequence providing RAL helpers, raw APB helpers,
//              and coordinated APB+SPI full-duplex frame execution.
// =============================================================================
class apb_spi_base_vseq extends uvm_sequence;
    `uvm_object_utils(apb_spi_base_vseq)
    `uvm_declare_p_sequencer(apb_spi_virtual_sequencer)

    function new(string name = "apb_spi_base_vseq");
        super.new(name);
    endfunction

    virtual task ral_write(uvm_reg rg, logic [31:0] val);
        uvm_status_e st;
        rg.write(st, val, UVM_FRONTDOOR, .parent(this));
        if (st != UVM_IS_OK) begin
            `uvm_error("RAL_WR", $sformatf("RAL write failed on %s", rg.get_name()))
        end
    endtask

    virtual task ral_read(uvm_reg rg, output logic [31:0] val);
        uvm_status_e st;
        uvm_reg_data_t rval;
        rg.read(st, rval, UVM_FRONTDOOR, .parent(this));
        val = rval[31:0];
        if (st != UVM_IS_OK) begin
            `uvm_error("RAL_RD", $sformatf("RAL read failed on %s", rg.get_name()))
        end
    endtask

    virtual task apb_raw_xfer(
        input  bit          wr,
        input  logic [7:0]  addr,
        input  logic [31:0] wdata,
        output logic [31:0] rdata,
        output bit          err
    );
        apb_seq_item tr = apb_seq_item::type_id::create("tr");
        start_item(tr, -1, p_sequencer.apb_sqr);
        tr.c_valid_addr.constraint_mode(0);
        tr.write = wr;
        tr.addr  = addr;
        tr.wdata = wdata;
        finish_item(tr);
        rdata = tr.rdata;
        err   = tr.pslverr;
    endtask

    virtual task wait_spi_idle(int unsigned max_polls = 2000);
        logic [31:0] st;
        for (int unsigned i = 0; i < max_polls; i++) begin
            ral_read(p_sequencer.reg_model.STATUS, st);
            if ((st[0] == 1'b0) && (st[1] == 1'b1)) return;
        end
        `uvm_error("SPI_TIMEOUT", "SPI controller stayed busy past max_polls")
    endtask

    virtual task run_spi_frame(
        input bit          cpol_v,
        input bit          cpha_v,
        input bit          lsb_v,
        input bit          lb_v,
        input logic [1:0]  cs_v,
        input logic [1:0]  fsize_v,
        input logic [15:0] div_v,
        input logic [31:0] tx_word,
        input logic [31:0] slv_miso_word
    );
        logic [31:0] ctrl_val;
        logic [31:0] rx_unused;

        ctrl_val = {22'h0, fsize_v, cs_v, 1'b1 /*AUTO_CS*/, lb_v, lsb_v, cpha_v, cpol_v, 1'b1 /*ENABLE*/};

        // Keep env_cfg synchronized for spi_monitor
        p_sequencer.cfg.cur_clk_div = div_v;
        p_sequencer.cfg.update_from_ctrl(ctrl_val);

        ral_write(p_sequencer.reg_model.CLK_DIV, {16'h0, div_v});
        ral_write(p_sequencer.reg_model.CTRL, ctrl_val);

        fork
            begin : apb_push
                ral_write(p_sequencer.reg_model.TX_DATA, tx_word);
            end
            begin : spi_rsp
                if (!lb_v) begin
                    spi_seq_item str = spi_seq_item::type_id::create("str");
                    start_item(str, -1, p_sequencer.spi_sqr);
                    str.cpol       = cpol_v;
                    str.cpha       = cpha_v;
                    str.lsb_first  = lsb_v;
                    str.frame_size = fsize_v;
                    str.cs_sel     = cs_v;
                    str.miso_data  = slv_miso_word;
                    finish_item(str);
                end
            end
        join

        wait_spi_idle(3000);
        ral_read(p_sequencer.reg_model.RX_DATA, rx_unused);
    endtask

endclass : apb_spi_base_vseq
