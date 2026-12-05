// =============================================================================
// Class: spi_slave_driver
// Description: Reactive SPI Slave Responder UVM Driver supporting all 4
//              CPOL/CPHA modes, 8/16/32-bit frames, MSB/LSB-first ordering,
//              and clean abort on mid-frame hardware reset.
// =============================================================================
class spi_slave_driver extends uvm_driver #(spi_seq_item);
    `uvm_component_utils(spi_slave_driver)

    virtual spi_if.slv_mp vif;

    function new(string name = "spi_slave_driver", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual spi_if.slv_mp)::get(this, "", "spi_slv_vif", vif)) begin
            `uvm_fatal("NOVIF", "spi_slave_driver could not find spi_slv_vif in uvm_config_db")
        end
    endfunction

    function automatic logic get_tx_bit(spi_seq_item tr, int unsigned idx);
        int unsigned nbits = tr.get_frame_bits();
        if (idx >= nbits) return 1'b0;
        if (tr.lsb_first) return tr.miso_data[idx];
        else              return tr.miso_data[nbits - 1 - idx];
    endfunction

    virtual task run_phase(uvm_phase phase);
        vif.miso = 1'b0;
        wait (vif.presetn === 1'b1);

        forever begin
            spi_seq_item req;
            seq_item_port.get_next_item(req);
            if (!vif.presetn) begin
                vif.miso = 1'b0;
                wait (vif.presetn === 1'b1);
            end
            respond_frame(req);
            seq_item_port.item_done();
        end
    endtask

    virtual task respond_frame(spi_seq_item req);
        int unsigned nbits   = req.get_frame_bits();
        int unsigned bit_cnt = 0;
        logic [31:0] mosi_cap = 32'h0;
        bit          aborted  = 1'b0;

        req.premature_cs_deassert = 1'b0;

        // Wait for CS_N[cs_sel] assertion or reset
        fork
            begin
                wait (vif.cs_n[req.cs_sel] === 1'b0);
            end
            begin
                @(negedge vif.presetn);
                aborted = 1'b1;
            end
        join_any
        disable fork;

        if (aborted) begin
            vif.miso = 1'b0;
            req.premature_cs_deassert = 1'b1;
            return;
        end

        // CPHA=0 drives first MISO bit immediately upon CS_N falling
        if (req.cpha == 1'b0) begin
            vif.miso = get_tx_bit(req, 0);
        end else begin
            vif.miso = 1'b0;
        end

        // Shift bits until CS_N deasserts or presetn drops
        fork
            begin : shift_loop
                forever begin
                    @(posedge vif.sclk or negedge vif.sclk);
                    if (vif.cs_n[req.cs_sel] !== 1'b0) break;
                    if (vif.sclk === ~req.cpol) begin
                        // Leading edge
                        if (req.cpha == 1'b0) begin
                            if (bit_cnt < nbits) begin
                                if (req.lsb_first) mosi_cap[bit_cnt] = vif.mosi;
                                else               mosi_cap[nbits - 1 - bit_cnt] = vif.mosi;
                                bit_cnt++;
                            end
                        end else begin
                            vif.miso = get_tx_bit(req, bit_cnt);
                        end
                    end else begin
                        // Trailing edge
                        if (req.cpha == 1'b0) begin
                            vif.miso = get_tx_bit(req, bit_cnt);
                        end else begin
                            if (bit_cnt < nbits) begin
                                if (req.lsb_first) mosi_cap[bit_cnt] = vif.mosi;
                                else               mosi_cap[nbits - 1 - bit_cnt] = vif.mosi;
                                bit_cnt++;
                            end
                        end
                    end
                end
            end
            begin : cs_rise_watch
                @(posedge vif.cs_n[req.cs_sel]);
            end
            begin : rst_watch
                @(negedge vif.presetn);
                aborted = 1'b1;
            end
        join_any
        disable fork;

        vif.miso      = 1'b0;
        req.mosi_data = mosi_cap;
        req.bit_count = bit_cnt;
        if (aborted || (bit_cnt != nbits)) begin
            req.premature_cs_deassert = 1'b1;
        end

        `uvm_info("SPI_SLV_DRV", $sformatf("Responded frame bits=%0d/%0d mosi=0x%08X miso=0x%08X",
                                           bit_cnt, nbits, mosi_cap, req.miso_data), UVM_HIGH)
    endtask

endclass : spi_slave_driver
