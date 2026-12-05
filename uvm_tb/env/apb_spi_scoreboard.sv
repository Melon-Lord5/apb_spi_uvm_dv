// =============================================================================
// Class: apb_spi_scoreboard
// Description: Dual-FIFO UVM Scoreboard + Golden Reference Model verifying
//              APB3 wait-states/PSLVERR, CSR shadows, TX/RX FIFO state,
//              full-duplex SPI MOSI/MISO frames, and interrupt/W1C behavior.
// =============================================================================
class apb_spi_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(apb_spi_scoreboard)

    uvm_analysis_export #(apb_seq_item) apb_export;
    uvm_analysis_export #(spi_seq_item) spi_export;

    uvm_tlm_analysis_fifo #(apb_seq_item) apb_fifo;
    uvm_tlm_analysis_fifo #(spi_seq_item) spi_fifo;

    apb_spi_env_cfg cfg;

    // Golden shadow CSRs & FIFO queues
    logic [31:0] shadow_ctrl;
    logic [31:0] shadow_clk_div;
    logic [31:0] shadow_int_en;
    logic [31:0] shadow_thresh;
    logic [31:0] tx_model_q[$];
    logic [31:0] rx_model_q[$];
    // Note: Volatile STATUS / INT_STAT / IRQ invariants are checked cycle-accurately
    // by bound SVA (AST_W1C_CLEARS, AST_IRQ_MASK_MATCH) and sequence readbacks to
    // avoid transaction-level cycle-boundary races on async hardware events.

    int unsigned match_cnt    = 0;
    int unsigned mismatch_cnt = 0;

    function new(string name = "apb_spi_scoreboard", uvm_component parent = null);
        super.new(name, parent);
        apb_export = new("apb_export", this);
        spi_export = new("spi_export", this);
        apb_fifo   = new("apb_fifo",   this);
        spi_fifo   = new("spi_fifo",   this);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(apb_spi_env_cfg)::get(this, "", "env_cfg", cfg)) begin
            `uvm_fatal("NOCFG", "apb_spi_scoreboard could not find env_cfg in uvm_config_db")
        end
        reset_golden_model();
    endfunction

    virtual function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        apb_export.connect(apb_fifo.analysis_export);
        spi_export.connect(spi_fifo.analysis_export);
    endfunction

    virtual function void reset_golden_model();
        shadow_ctrl        = RST_CTRL;
        shadow_clk_div     = RST_CLK_DIV;
        shadow_int_en      = RST_INT_EN;
        shadow_thresh      = RST_FIFO_THRESH;
        tx_model_q.delete();
        rx_model_q.delete();
        if (cfg != null) cfg.reset_ctrl();
    endfunction

    function automatic void check_val(string tag, logic [31:0] act, logic [31:0] exp);
        if (act !== exp) begin
            mismatch_cnt++;
            `uvm_error("SCB_MISMATCH", $sformatf("[%s] actual=0x%08X expected=0x%08X", tag, act, exp))
        end else begin
            match_cnt++;
        end
    endfunction

    virtual task run_phase(uvm_phase phase);
        fork
            begin
                forever begin
                    apb_seq_item apb_tr;
                    apb_fifo.get(apb_tr);
                    process_apb_item(apb_tr);
                end
            end
            begin
                forever begin
                    spi_seq_item spi_tr;
                    spi_fifo.get(spi_tr);
                    process_spi_item(spi_tr);
                end
            end
        join
    endtask

    virtual task process_apb_item(apb_seq_item tr);
        bit          addr_ok;
        bit          ro_wr;
        bit          tx_ovf;
        bit          rx_udf;
        bit          exp_err;
        int unsigned exp_ws;

        int unsigned max_tx_pending;

        addr_ok        = (tr.addr <= ADDR_MAX_VALID) && (tr.addr[1:0] == 2'b00);
        ro_wr          = tr.write && (tr.addr inside {ADDR_STATUS, ADDR_RX_DATA, ADDR_IP_ID});
        max_tx_pending = shadow_ctrl[0] ? (DEF_FIFO_DEPTH + 1) : DEF_FIFO_DEPTH;
        tx_ovf         = tr.write && (tr.addr == ADDR_TX_DATA) && (tx_model_q.size() >= max_tx_pending);
        rx_udf  = !tr.write && (tr.addr == ADDR_RX_DATA) && (rx_model_q.size() == 0);
        exp_err = !addr_ok || ro_wr || tx_ovf || rx_udf;
        exp_ws  = (tr.addr inside {ADDR_TX_DATA, ADDR_RX_DATA}) ? 1 : 0;

        check_val($sformatf("APB_WS_%s_0x%02X", tr.write ? "WR" : "RD", tr.addr),
                  tr.wait_cycles, exp_ws);
        check_val($sformatf("APB_ERR_%s_0x%02X", tr.write ? "WR" : "RD", tr.addr),
                  {31'h0, tr.pslverr}, {31'h0, exp_err});

        if (tr.pslverr) begin
            return;
        end

        if (tr.write) begin
            case (tr.addr)
                ADDR_CTRL: begin
                    shadow_ctrl = {22'h0, tr.wdata[9:0]};
                    cfg.update_from_ctrl(shadow_ctrl);
                end
                ADDR_CLK_DIV: begin
                    shadow_clk_div  = {16'h0, tr.wdata[15:0]};
                    cfg.cur_clk_div = tr.wdata[15:0];
                end
                ADDR_INT_EN: begin
                    shadow_int_en = {26'h0, tr.wdata[5:0]};
                end
                ADDR_TX_DATA: begin
                    tx_model_q.push_back(tr.wdata);
                end
                ADDR_FIFO_THRESH: begin
                    shadow_thresh = {20'h0, tr.wdata[11:8], 4'h0, tr.wdata[3:0]};
                end
                ADDR_CMD: begin
                    if (tr.wdata[0]) tx_model_q.delete();
                    if (tr.wdata[1]) rx_model_q.delete();
                    if (tr.wdata[2]) reset_golden_model();
                end
                default: ;
            endcase
        end else begin
            case (tr.addr)
                ADDR_CTRL:        check_val("RD_CTRL",   tr.rdata, shadow_ctrl);
                ADDR_CLK_DIV:     check_val("RD_CLKDIV", tr.rdata, shadow_clk_div);
                ADDR_INT_EN:      check_val("RD_INTEN",  tr.rdata, shadow_int_en);
                ADDR_FIFO_THRESH: check_val("RD_THRESH", tr.rdata, shadow_thresh);
                ADDR_IP_ID:       check_val("RD_IPID",   tr.rdata, RST_IP_ID);
                ADDR_TX_DATA:     check_val("RD_TXDATA", tr.rdata, 32'h0);
                ADDR_CMD:         check_val("RD_CMD",    tr.rdata, 32'h0);
                ADDR_RX_DATA: begin
                    // Allow spi_fifo delta sync if frame just completed on same edge
                    if (rx_model_q.size() == 0) #1ns;
                    if (rx_model_q.size() == 0) begin
                        mismatch_cnt++;
                        `uvm_error("SCB_MISMATCH", "[RD_RXDATA] Golden RX queue empty on non-error read")
                    end else begin
                        logic [31:0] exp_rx = rx_model_q.pop_front();
                        check_val("RD_RXDATA", tr.rdata, exp_rx);
                    end
                end
                default: ;
            endcase
        end
    endtask

    virtual task process_spi_item(spi_seq_item tr);
        logic [31:0] mask = tr.get_frame_mask();
        logic [31:0] exp_tx;
        logic [31:0] exp_rx;

        if (tr.premature_cs_deassert) begin
            mismatch_cnt++;
            `uvm_error("SCB_SPI_CS", $sformatf("Premature CS_N deassertion: %s", tr.convert2string()))
        end else begin
            match_cnt++;
        end

        if (tx_model_q.size() == 0) begin
            mismatch_cnt++;
            `uvm_error("SCB_SPI_UNEXP", $sformatf("Unexpected SPI frame observed: %s", tr.convert2string()))
            return;
        end

        exp_tx = tx_model_q.pop_front() & mask;
        check_val("SPI_MOSI", tr.mosi_data & mask, exp_tx);

        exp_rx = (tr.loopback ? tr.mosi_data : tr.rx_miso_data) & mask;
        if (rx_model_q.size() < DEF_FIFO_DEPTH) begin
            rx_model_q.push_back(exp_rx);
        end
    endtask

    virtual function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (mismatch_cnt != 0) begin
            `uvm_error("SCB_FAIL", $sformatf("Scoreboard finished with %0d mismatches!", mismatch_cnt))
        end
    endfunction

    virtual function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("SCB_REPORT",
                  $sformatf("Scoreboard Summary: matches=%0d, mismatches=%0d, pending_tx=%0d, pending_rx=%0d",
                            match_cnt, mismatch_cnt, tx_model_q.size(), rx_model_q.size()),
                  UVM_LOW)
    endfunction

endclass : apb_spi_scoreboard
