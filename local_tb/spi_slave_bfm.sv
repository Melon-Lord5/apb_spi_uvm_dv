// =============================================================================
// Module: spi_slave_bfm
// Description: Verilator-compatible reactive SPI Slave Behavioral Model.
//              Supports all 4 CPOL/CPHA modes, 8/16/32-bit frames, MSB/LSB
//              bit ordering, multi-CS monitoring, and premature CS_N checks.
// =============================================================================
module spi_slave_bfm (
    input  logic       rst_n,
    input  logic       sclk,
    input  logic       mosi,
    output logic       miso,
    input  logic [3:0] cs_n
);

    // Runtime configuration set by testbench before each transfer
    logic       cfg_cpol        = 1'b0;
    logic       cfg_cpha        = 1'b0;
    logic       cfg_lsb_first   = 1'b0;
    int unsigned cfg_frame_bits = 8;
    logic [1:0] cfg_cs_sel      = 2'd0;
    logic       cfg_check_len   = 1'b1;

    logic [31:0] tx_queue[$];
    logic [31:0] rx_queue[$];
    int unsigned rx_bit_cnt_q[$];
    int unsigned premature_cs_errs = 0;

    logic [31:0] cur_tx_word = 32'h0;
    logic [31:0] cur_rx_word = 32'h0;
    int unsigned bit_cnt     = 0;
    logic        cs_active   = 1'b0;

    wire cs_sel_n = cs_n[cfg_cs_sel];

    function automatic logic get_tx_bit(input logic [31:0] w, input int unsigned idx);
        if (cfg_lsb_first) begin
            return w[idx];
        end else begin
            return w[cfg_frame_bits - 1 - idx];
        end
    endfunction

    task automatic push_tx_word(input logic [31:0] w);
        tx_queue.push_back(w);
    endtask

    task automatic clear_queues();
        tx_queue.delete();
        rx_queue.delete();
        rx_bit_cnt_q.delete();
        premature_cs_errs = 0;
    endtask

    // Reset state
    always @(negedge rst_n) begin
        cs_active   = 1'b0;
        bit_cnt     = 0;
        cur_rx_word = 32'h0;
        miso        = 1'b0;
    end

    // CS falling edge: start frame
    always @(negedge cs_sel_n) begin
        if (rst_n) begin
            cs_active   = 1'b1;
            bit_cnt     = 0;
            cur_rx_word = 32'h0;
            if (tx_queue.size() > 0) begin
                cur_tx_word = tx_queue.pop_front();
            end else begin
                cur_tx_word = 32'hA5A5_5A5A;
            end
            if (cfg_cpha == 1'b0) begin
                miso = get_tx_bit(cur_tx_word, 0);
            end else begin
                miso = 1'b0;
            end
        end
    end

    // CS rising edge: end frame
    always @(posedge cs_sel_n) begin
        if (rst_n && cs_active) begin
            cs_active = 1'b0;
            if (cfg_check_len && (bit_cnt != cfg_frame_bits)) begin
                premature_cs_errs++;
                $display("[BFM FAIL] @%0t: CS_N[%0d] deasserted after %0d bits (expected %0d)",
                         $time, cfg_cs_sel, bit_cnt, cfg_frame_bits);
            end
            rx_queue.push_back(cur_rx_word);
            rx_bit_cnt_q.push_back(bit_cnt);
            miso = 1'b0;
        end
    end

    // SCLK edge handler
    always @(posedge sclk or negedge sclk) begin
        if (rst_n && cs_active && !cs_sel_n) begin
            logic is_leading;
            is_leading = (sclk == ~cfg_cpol);

            if (is_leading) begin
                if (cfg_cpha == 1'b0) begin
                    // Sample MOSI on leading edge
                    if (bit_cnt < cfg_frame_bits) begin
                        if (cfg_lsb_first) begin
                            cur_rx_word[bit_cnt] = mosi;
                        end else begin
                            cur_rx_word[cfg_frame_bits - 1 - bit_cnt] = mosi;
                        end
                        bit_cnt++;
                    end
                end else begin
                    // CPHA=1: drive MISO on leading edge
                    if (bit_cnt < cfg_frame_bits) begin
                        miso = get_tx_bit(cur_tx_word, bit_cnt);
                    end
                end
            end else begin
                // Trailing edge
                if (cfg_cpha == 1'b0) begin
                    // CPHA=0: drive next MISO bit after trailing edge
                    if (bit_cnt < cfg_frame_bits) begin
                        miso = get_tx_bit(cur_tx_word, bit_cnt);
                    end else begin
                        miso = 1'b0;
                    end
                end else begin
                    // CPHA=1: sample MOSI on trailing edge
                    if (bit_cnt < cfg_frame_bits) begin
                        if (cfg_lsb_first) begin
                            cur_rx_word[bit_cnt] = mosi;
                        end else begin
                            cur_rx_word[cfg_frame_bits - 1 - bit_cnt] = mosi;
                        end
                        bit_cnt++;
                    end
                end
            end
        end
    end

endmodule : spi_slave_bfm
