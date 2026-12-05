// =============================================================================
// Class: spi_monitor
// Description: Passive SPI Protocol Monitor capturing complete frames on
//              MOSI/MISO, verifying bit counts, CS_SEL, SCLK timing, and
//              broadcasting spi_seq_item on spi_ap.
// =============================================================================
class spi_monitor extends uvm_monitor;
    `uvm_component_utils(spi_monitor)

    virtual spi_if.mon_mp vif;
    uvm_analysis_port #(spi_seq_item) spi_ap;

    // Live configuration mirrored from env_cfg (updated via RAL/config)
    apb_spi_env_cfg cfg;

    function new(string name = "spi_monitor", uvm_component parent = null);
        super.new(name, parent);
        spi_ap = new("spi_ap", this);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual spi_if.mon_mp)::get(this, "", "spi_mon_vif", vif)) begin
            `uvm_fatal("NOVIF", "spi_monitor could not find spi_mon_vif in uvm_config_db")
        end
        if (!uvm_config_db#(apb_spi_env_cfg)::get(this, "", "env_cfg", cfg)) begin
            `uvm_fatal("NOCFG", "spi_monitor could not find env_cfg in uvm_config_db")
        end
    endfunction

    function automatic logic [1:0] decode_cs_sel(logic [3:0] cs_n_val);
        case (cs_n_val)
            4'b1110: return 2'd0;
            4'b1101: return 2'd1;
            4'b1011: return 2'd2;
            4'b0111: return 2'd3;
            default: return 2'd0;
        endcase
    endfunction

    virtual task run_phase(uvm_phase phase);
        wait (vif.presetn === 1'b1);

        forever begin
            spi_seq_item tr;
            logic [31:0] mosi_word = 32'h0;
            logic [31:0] miso_word = 32'h0;
            int unsigned bit_cnt   = 0;
            int unsigned half_cyc  = 0;
            int unsigned min_half  = 32'hFFFF_FFFF;
            logic        prev_sclk;
            bit          aborted   = 1'b0;
            bit          cpol_v;
            bit          cpha_v;
            bit          lsb_v;
            logic [1:0]  fsize_v;
            logic [1:0]  cs_v;
            int unsigned exp_bits;

            // Wait until any CS_N drops low
            wait ((vif.presetn === 1'b1) && (vif.cs_n !== 4'b1111));

            // Snapshot active configuration at frame start
            cpol_v   = cfg.cur_cpol;
            cpha_v   = cfg.cur_cpha;
            lsb_v    = cfg.cur_lsb_first;
            fsize_v  = cfg.cur_frame_size;
            cs_v     = decode_cs_sel(vif.cs_n);
            exp_bits = (fsize_v == 2'b01) ? 16 : ((fsize_v == 2'b10) ? 32 : 8);
            prev_sclk = vif.sclk;

            // Track edges synchronously on pclk until CS_N returns all high or reset
            while (1) begin
                @(vif.mon_cb);
                if (!vif.presetn) begin
                    aborted = 1'b1;
                    break;
                end
                if (vif.mon_cb.cs_n === 4'b1111) begin
                    if (cfg.soft_rst_active) aborted = 1'b1;
                    break;
                end

                if (vif.mon_cb.sclk !== prev_sclk) begin
                    logic cur_sclk = vif.mon_cb.sclk;
                    bit   is_sample_edge;

                    if (half_cyc > 0 && half_cyc < min_half) begin
                        min_half = half_cyc;
                    end
                    half_cyc = 1;

                    // Leading edge = (cur_sclk == ~cpol_v); Trailing edge = (cur_sclk == cpol_v)
                    is_sample_edge = (cpha_v == 1'b0) ? (cur_sclk === ~cpol_v) : (cur_sclk === cpol_v);

                    if (is_sample_edge && (bit_cnt < exp_bits)) begin
                        logic miso_pin = cfg.cur_loopback ? vif.mon_cb.mosi : vif.mon_cb.miso;
                        if (lsb_v) begin
                            mosi_word[bit_cnt] = vif.mon_cb.mosi;
                            miso_word[bit_cnt] = miso_pin;
                        end else begin
                            mosi_word[exp_bits - 1 - bit_cnt] = vif.mon_cb.mosi;
                            miso_word[exp_bits - 1 - bit_cnt] = miso_pin;
                        end
                        bit_cnt++;
                    end
                    prev_sclk = cur_sclk;
                end else begin
                    half_cyc++;
                end
            end

            if (!aborted && bit_cnt > 0) begin
                tr = spi_seq_item::type_id::create("tr");
                tr.cpol                 = cpol_v;
                tr.cpha                 = cpha_v;
                tr.lsb_first            = lsb_v;
                tr.frame_size           = fsize_v;
                tr.cs_sel               = cs_v;
                tr.loopback             = cfg.cur_loopback;
                tr.mosi_data            = mosi_word;
                tr.rx_miso_data         = miso_word;
                tr.miso_data            = miso_word;
                tr.bit_count            = bit_cnt;
                tr.sclk_half_period_min = (min_half == 32'hFFFF_FFFF) ? 0 : min_half;
                tr.premature_cs_deassert = (bit_cnt != exp_bits);
                `uvm_info("SPI_MON", tr.convert2string(), UVM_HIGH)
                spi_ap.write(tr);
            end
        end
    endtask

endclass : spi_monitor
