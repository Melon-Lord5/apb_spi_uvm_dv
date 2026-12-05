// =============================================================================
// Class: apb_spi_cov_closure_vseq
// Description: Directed coverage-closure sequence sweeping all 128 cross bins
//              of (mode x frame_size x lsb_first x cs_sel), mode transitions,
//              divider ranges, loopback, interrupts, and reset-on-the-fly.
// =============================================================================
class apb_spi_cov_closure_vseq extends apb_spi_base_vseq;
    `uvm_object_utils(apb_spi_cov_closure_vseq)

    function new(string name = "apb_spi_cov_closure_vseq");
        super.new(name);
    endfunction

    virtual task body();
        apb_spi_ral_vseq         ral_seq;
        apb_spi_fifo_stress_vseq fifo_seq;
        apb_spi_err_vseq         err_seq;
        apb_spi_reset_otf_vseq   rst_seq;
        logic [15:0]             divs[4] = '{16'd0, 16'd1, 16'd4, 16'd10};

        // 1. Run RAL, FIFO stress, Error, and Reset-OTF sequences
        ral_seq  = apb_spi_ral_vseq::type_id::create("ral_seq");
        fifo_seq = apb_spi_fifo_stress_vseq::type_id::create("fifo_seq");
        err_seq  = apb_spi_err_vseq::type_id::create("err_seq");
        rst_seq  = apb_spi_reset_otf_vseq::type_id::create("rst_seq");

        ral_seq.start(p_sequencer);
        fifo_seq.start(p_sequencer);
        err_seq.start(p_sequencer);
        rst_seq.start(p_sequencer);

        // 2. Sweep all 4 modes x 4 frame_sizes x 2 lsb_first x 4 cs_sel = 128 cross bins
        for (int m = 0; m < 4; m++) begin
            for (int f = 0; f < 4; f++) begin
                for (int l = 0; l < 2; l++) begin
                    for (int c = 0; c < 4; c++) begin
                        bit          lb  = ((m + f + l + c) % 4 == 0);
                        logic [15:0] dv  = divs[(m + f + c) % 4];
                        logic [31:0] txw = 32'hA500_0000 ^ (m << 20) ^ (f << 12) ^ (l << 8) ^ (c << 4) ^ 32'h1357_2468;
                        logic [31:0] slv = 32'h5A00_0000 ^ (m << 16) ^ (f << 8)  ^ (c << 2) ^ 32'h9BDF_0246;
                        run_spi_frame(m[1], m[0], l[0], lb, c[1:0], f[1:0], dv, txw, slv);
                    end
                end
            end
        end

        // 3. Explicit mode transition 0 -> 1 -> 2 -> 3 & IRQ enable toggle
        ral_write(p_sequencer.reg_model.INT_EN, 32'h0000_003F);
        for (int m = 0; m < 4; m++) begin
            run_spi_frame(m[1], m[0], 1'b0, 1'b1, 2'd0, 2'b00, 16'd1, 32'h0000_00A0 + m, 32'h0);
        end
        ral_write(p_sequencer.reg_model.INT_STAT, 32'h0000_003F);
        ral_write(p_sequencer.reg_model.INT_EN, 32'h0000_0000);

        // 4. Hit TX_DATA read & CMD write coverage bins cleanly
        begin
            logic [31:0] rd_unused;
            ral_read(p_sequencer.reg_model.TX_DATA, rd_unused);
            ral_read(p_sequencer.reg_model.CMD,     rd_unused);
            ral_read(p_sequencer.reg_model.CTRL,    rd_unused);
            ral_read(p_sequencer.reg_model.FIFO_THRESH, rd_unused);
        end
    endtask

endclass : apb_spi_cov_closure_vseq
