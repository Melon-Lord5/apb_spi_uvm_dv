// =============================================================================
// Class: apb_spi_coverage
// Description: UVM Functional Coverage Collector with explicit, illegal,
//              ignore, transition, and cross-coverage bins across APB3 CSRs,
//              SPI protocol configurations, and FIFO/Interrupt scenarios.
// =============================================================================
`uvm_analysis_imp_decl(_apb)
`uvm_analysis_imp_decl(_spi)

class apb_spi_coverage extends uvm_component;
    `uvm_component_utils(apb_spi_coverage)

    uvm_analysis_imp_apb #(apb_seq_item, apb_spi_coverage) apb_imp;
    uvm_analysis_imp_spi #(spi_seq_item, apb_spi_coverage) spi_imp;

    apb_spi_env_cfg cfg;

    // Sampled snapshot fields
    bit          s_apb_wr;
    logic [7:0]  s_apb_addr;
    logic        s_apb_err;
    int unsigned s_apb_ws;
    logic [2:0]  s_cmd_bits;

    logic [1:0]  s_spi_mode;
    logic [1:0]  s_spi_fsize;
    bit          s_spi_lsb;
    logic [1:0]  s_spi_cs;
    bit          s_spi_lb;
    logic [15:0] s_clk_div;

    logic [4:0]  s_tx_lvl;
    logic [4:0]  s_rx_lvl;
    bit          s_irq;
    bit          s_tx_ovf;
    bit          s_rx_ovf;
    bit          s_rx_udf;
    bit          s_reset_otf_hit;

    // -------------------------------------------------------------------------
    // Covergroup 1: APB3 & CSR Protocol Coverage
    // -------------------------------------------------------------------------
    covergroup cg_apb_csr;
        option.per_instance = 1;

        cp_addr: coverpoint s_apb_addr {
            bins ctrl        = {8'h00};
            bins clk_div     = {8'h04};
            bins status      = {8'h08};
            bins int_en      = {8'h0C};
            bins int_stat    = {8'h10};
            bins tx_data     = {8'h14};
            bins rx_data     = {8'h18};
            bins ip_id       = {8'h1C};
            bins fifo_thresh = {8'h20};
            bins cmd         = {8'h24};
            bins unmapped    = {[8'h28:8'hFC]} with (item[1:0] == 2'b00);
            bins unaligned   = {[8'h01:8'hFF]} with (item[1:0] != 2'b00);
        }

        cp_dir: coverpoint s_apb_wr {
            bins rd = {1'b0};
            bins wr = {1'b1};
        }

        cp_wait_states: coverpoint s_apb_ws {
            bins ws_0           = {0};
            bins ws_1           = {1};
            illegal_bins ws_gt1 = {[2:$]};
        }

        cp_pslverr: coverpoint s_apb_err {
            bins ok  = {1'b0};
            bins err = {1'b1};
        }

        cp_cmd_ops: coverpoint s_cmd_bits iff (s_apb_wr && s_apb_addr == 8'h24) {
            bins tx_clr   = {3'b001};
            bins rx_clr   = {3'b010};
            bins soft_rst = {3'b100};
        }

        cx_addr_dir_err: cross cp_addr, cp_dir, cp_pslverr {
            // Unmapped & unaligned always assert error
            ignore_bins unmapped_ok   = binsof(cp_addr.unmapped)  && binsof(cp_pslverr.ok);
            ignore_bins unaligned_ok  = binsof(cp_addr.unaligned) && binsof(cp_pslverr.ok);
            // RW/WO mapped CSRs never assert error
            ignore_bins rw_err = (binsof(cp_addr.ctrl) || binsof(cp_addr.clk_div) ||
                                  binsof(cp_addr.int_en) || binsof(cp_addr.int_stat) ||
                                  binsof(cp_addr.fifo_thresh) || binsof(cp_addr.cmd)) &&
                                 binsof(cp_pslverr.err);
            // RO registers never fail on read and always fail on write
            ignore_bins ro_rd_err = (binsof(cp_addr.status) || binsof(cp_addr.ip_id)) &&
                                    binsof(cp_dir.rd) && binsof(cp_pslverr.err);
            ignore_bins ro_wr_ok  = (binsof(cp_addr.status) || binsof(cp_addr.ip_id) ||
                                     binsof(cp_addr.rx_data)) &&
                                    binsof(cp_dir.wr) && binsof(cp_pslverr.ok);
            // TX_DATA read never errors; RX_DATA write always errors
            ignore_bins tx_rd_err = binsof(cp_addr.tx_data) && binsof(cp_dir.rd) && binsof(cp_pslverr.err);
        }
    endgroup

    // -------------------------------------------------------------------------
    // Covergroup 2: SPI Physical Transfer Coverage
    // -------------------------------------------------------------------------
    covergroup cg_spi_xfer;
        option.per_instance = 1;

        cp_mode: coverpoint s_spi_mode {
            bins mode0 = {2'b00};
            bins mode1 = {2'b01};
            bins mode2 = {2'b10};
            bins mode3 = {2'b11};
        }

        // Separate transition coverpoint so mode_seq does not inflate cx_spi_cfg
        cp_mode_trans: coverpoint s_spi_mode {
            bins mode_seq = (2'b00 => 2'b01 => 2'b10 => 2'b11);
        }

        cp_frame_size: coverpoint s_spi_fsize {
            bins bits_8        = {2'b00};
            bins bits_16       = {2'b01};
            bins bits_32       = {2'b10};
            bins bits_fallback = {2'b11};
        }

        cp_lsb_first: coverpoint s_spi_lsb {
            bins msb_first = {1'b0};
            bins lsb_first = {1'b1};
        }

        cp_cs_sel: coverpoint s_spi_cs {
            bins cs0 = {2'd0};
            bins cs1 = {2'd1};
            bins cs2 = {2'd2};
            bins cs3 = {2'd3};
        }

        cp_loopback: coverpoint s_spi_lb {
            bins external = {1'b0};
            bins loopback = {1'b1};
        }

        cp_clk_div: coverpoint s_clk_div {
            bins div_zero_clamp = {16'd0};
            bins div_fast       = {16'd1, 16'd2};
            bins div_med        = {[16'd3:16'd8]};
            bins div_slow       = {[16'd9:16'hFFFF]};
        }

        cx_spi_cfg: cross cp_mode, cp_frame_size, cp_lsb_first, cp_cs_sel;
    endgroup

    // -------------------------------------------------------------------------
    // Covergroup 3: FIFO Levels, Interrupts & Reset-on-the-Fly
    // -------------------------------------------------------------------------
    covergroup cg_fifo_irq;
        option.per_instance = 1;

        cp_tx_level: coverpoint s_tx_lvl {
            bins empty = {0};
            bins low   = {[1:4]};
            bins mid   = {[5:11]};
            bins high  = {[12:15]};
            bins full  = {16};
        }

        cp_rx_level: coverpoint s_rx_lvl {
            bins empty = {0};
            bins low   = {[1:4]};
            bins mid   = {[5:11]};
            bins high  = {[12:15]};
            bins full  = {16};
        }

        cp_irq_asserted: coverpoint s_irq {
            bins irq_0 = {1'b0};
            bins irq_1 = {1'b1};
        }

        cp_tx_ovf: coverpoint s_tx_ovf { bins hit = {1'b1}; }
        cp_rx_ovf: coverpoint s_rx_ovf { bins hit = {1'b1}; }
        cp_rx_udf: coverpoint s_rx_udf { bins hit = {1'b1}; }
        cp_reset_otf: coverpoint s_reset_otf_hit { bins hit = {1'b1}; }
    endgroup

    function new(string name = "apb_spi_coverage", uvm_component parent = null);
        super.new(name, parent);
        apb_imp     = new("apb_imp", this);
        spi_imp     = new("spi_imp", this);
        cg_apb_csr  = new();
        cg_spi_xfer = new();
        cg_fifo_irq = new();
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(apb_spi_env_cfg)::get(this, "", "env_cfg", cfg)) begin
            `uvm_fatal("NOCFG", "apb_spi_coverage could not find env_cfg in uvm_config_db")
        end
    endfunction

    virtual function void write_apb(apb_seq_item tr);
        s_apb_wr   = tr.write;
        s_apb_addr = tr.addr;
        s_apb_err  = tr.pslverr;
        s_apb_ws   = tr.wait_cycles;
        s_cmd_bits = tr.wdata[2:0];
        cg_apb_csr.sample();

        if (!tr.write && !tr.pslverr && tr.addr == ADDR_STATUS) begin
            s_tx_lvl = tr.rdata[12:8];
            s_rx_lvl = tr.rdata[20:16];
            s_irq    = tr.irq_snapshot;
            cg_fifo_irq.sample();
        end
        if (tr.write && tr.pslverr && tr.addr == ADDR_TX_DATA) begin
            s_tx_ovf = 1'b1;
            cg_fifo_irq.sample();
            s_tx_ovf = 1'b0;
        end
        if (!tr.write && tr.pslverr && tr.addr == ADDR_RX_DATA) begin
            s_rx_udf = 1'b1;
            cg_fifo_irq.sample();
            s_rx_udf = 1'b0;
        end
        if (!tr.write && !tr.pslverr && tr.addr == ADDR_INT_STAT) begin
            s_irq    = tr.irq_snapshot;
            s_rx_ovf = tr.rdata[IRQ_RX_OVF_BIT];
            cg_fifo_irq.sample();
            s_rx_ovf = 1'b0;
        end
    endfunction

    virtual function void write_spi(spi_seq_item tr);
        s_spi_mode  = {tr.cpol, tr.cpha};
        s_spi_fsize = tr.frame_size;
        s_spi_lsb   = tr.lsb_first;
        s_spi_cs    = tr.cs_sel;
        s_spi_lb    = tr.loopback;
        s_clk_div   = cfg.cur_clk_div;
        cg_spi_xfer.sample();
    endfunction

    virtual function void sample_reset_otf();
        s_reset_otf_hit = 1'b1;
        cg_fifo_irq.sample();
        s_reset_otf_hit = 1'b0;
    endfunction

    virtual function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("COV_REPORT",
                  $sformatf("Functional Coverage: cg_apb_csr=%.2f%%, cg_spi_xfer=%.2f%%, cg_fifo_irq=%.2f%%",
                            cg_apb_csr.get_inst_coverage(),
                            cg_spi_xfer.get_inst_coverage(),
                            cg_fifo_irq.get_inst_coverage()),
                  UVM_LOW)
    endfunction

endclass : apb_spi_coverage
