// =============================================================================
// Module: spi_shift_engine
// Description: Full-duplex SPI Master Shift Engine supporting all 4 CPOL/CPHA
//              modes, 8/16/32-bit frames, MSB/LSB-first ordering, 4 CS lines,
//              internal loopback, programmable SCLK divider, and soft reset.
// =============================================================================
module spi_shift_engine #(
    parameter int unsigned NUM_CS = 4
) (
    input  logic              clk_i,
    input  logic              rst_n_i,
    input  logic              soft_rst_i,
    input  logic              enable_i,
    input  logic              tx_valid_i,
    input  logic [31:0]       tx_data_i,
    input  logic              cpol_i,
    input  logic              cpha_i,
    input  logic              lsb_first_i,
    input  logic              loopback_i,
    input  logic              auto_cs_i,
    input  logic [1:0]        cs_sel_i,
    input  logic [1:0]        frame_size_i,
    input  logic [15:0]       clk_div_i,
    input  logic              rx_full_i,

    output logic              tx_pop_o,
    output logic              rx_push_o,
    output logic [31:0]       rx_data_o,
    output logic              rx_ovf_pulse_o,
    output logic              xfer_done_o,
    output logic              busy_o,

    output logic              sclk_o,
    output logic              mosi_o,
    input  logic              miso_i,
    output logic [NUM_CS-1:0] cs_n_o
);

    typedef enum logic [1:0] {
        ST_IDLE     = 2'd0,
        ST_CS_SETUP = 2'd1,
        ST_SHIFT    = 2'd2,
        ST_CS_HOLD  = 2'd3
    } spi_state_e;

    spi_state_e       state_q;
    logic [31:0]      tx_shreg_q;
    logic [31:0]      rx_shreg_q;
    logic [15:0]      div_cnt_q;
    logic [15:0]      active_div_q;
    logic [5:0]       half_cnt_q;
    logic [5:0]       last_half_q;   // 2 * frame_bits - 2
    logic             active_cpol_q;
    logic             active_cpha_q;
    logic             active_lsb_q;
    logic             active_loopback_q;
    logic [1:0]       active_fsize_q;
    logic             sclk_q;
    logic [NUM_CS-1:0] cs_n_q;

    logic [15:0]      eff_div;
    logic             miso_in;
    logic [31:0]      rx_aligned;

    assign eff_div = (clk_div_i == 16'd0) ? 16'd1 : clk_div_i;
    assign miso_in = (state_q == ST_IDLE) ? (loopback_i ? mosi_o : miso_i)
                                          : (active_loopback_q ? mosi_o : miso_i);

    assign busy_o = (state_q != ST_IDLE);
    assign sclk_o = (state_q == ST_IDLE) ? cpol_i : sclk_q;
    assign mosi_o = (state_q == ST_IDLE) ? 1'b0 :
                    (active_lsb_q ? tx_shreg_q[0] : tx_shreg_q[31]);
    assign cs_n_o = (state_q == ST_IDLE && (auto_cs_i || !enable_i)) ? {NUM_CS{1'b1}} : cs_n_q;

    // Pop 1 word from TX FIFO when starting a new frame from ST_IDLE
    assign tx_pop_o = (state_q == ST_IDLE) && !soft_rst_i && enable_i && tx_valid_i;

    // Align captured RX bits into lower bits based on frame size and bit order
    always_comb begin
        if (active_lsb_q) begin
`ifdef BUG_7
            // BUG_7: LSB-first RX bit-order reversal (treats LSB-first RX as MSB-first)
            case (active_fsize_q)
                2'b00:   rx_aligned = {24'h0, rx_shreg_q[7:0]};
                2'b01:   rx_aligned = {16'h0, rx_shreg_q[15:0]};
                2'b10:   rx_aligned = rx_shreg_q;
                default: rx_aligned = {24'h0, rx_shreg_q[7:0]};
            endcase
`else
            case (active_fsize_q)
                2'b00:   rx_aligned = {24'h0, rx_shreg_q[31:24]};
                2'b01:   rx_aligned = {16'h0, rx_shreg_q[31:16]};
                2'b10:   rx_aligned = rx_shreg_q;
                default: rx_aligned = {24'h0, rx_shreg_q[31:24]};
            endcase
`endif
        end else begin
            case (active_fsize_q)
                2'b00:   rx_aligned = {24'h0, rx_shreg_q[7:0]};
                2'b01:   rx_aligned = {16'h0, rx_shreg_q[15:0]};
                2'b10:   rx_aligned = rx_shreg_q;
                default: rx_aligned = {24'h0, rx_shreg_q[7:0]};
            endcase
        end
    end

    // Push RX word and assert xfer_done at the end of ST_CS_HOLD
    assign rx_push_o      = (state_q == ST_CS_HOLD) && !soft_rst_i && (div_cnt_q == 16'd0) && !rx_full_i;
    assign rx_ovf_pulse_o = (state_q == ST_CS_HOLD) && !soft_rst_i && (div_cnt_q == 16'd0) && rx_full_i;
    assign xfer_done_o    = (state_q == ST_CS_HOLD) && !soft_rst_i && (div_cnt_q == 16'd0);
    assign rx_data_o      = rx_aligned;

    // Helper function to load TX shift register aligned for MSB or LSB first
    function automatic logic [31:0] load_tx_word(
        input logic [31:0] data_in,
        input logic [1:0]  fsize,
        input logic        lsb_first
    );
        if (lsb_first) begin
            case (fsize)
                2'b00:   load_tx_word = {24'h0, data_in[7:0]};
                2'b01:   load_tx_word = {16'h0, data_in[15:0]};
                2'b10:   load_tx_word = data_in;
                default: load_tx_word = {24'h0, data_in[7:0]};
            endcase
        end else begin
            case (fsize)
                2'b00:   load_tx_word = {data_in[7:0],  24'h0};
                2'b01:   load_tx_word = {data_in[15:0], 16'h0};
                2'b10:   load_tx_word = data_in;
                default: load_tx_word = {data_in[7:0],  24'h0};
            endcase
        end
    endfunction

    function automatic logic [5:0] calc_last_half(input logic [1:0] fsize);
        case (fsize)
            2'b00:   calc_last_half = 6'd14; // 2*8  - 2
            2'b01:   calc_last_half = 6'd30; // 2*16 - 2
            2'b10:   calc_last_half = 6'd62; // 2*32 - 2
            default: calc_last_half = 6'd14;
        endcase
    endfunction

    // Helper to shift RX register by 1 bit
    function automatic logic [31:0] shift_rx_bit(
        input logic [31:0] cur_rx,
        input logic        bit_in,
        input logic        lsb_first
    );
`ifdef BUG_7
        // BUG_7: always shifts left (MSB-first) even when lsb_first==1
        shift_rx_bit = {cur_rx[30:0], bit_in};
`else
        if (lsb_first) begin
            shift_rx_bit = {bit_in, cur_rx[31:1]};
        end else begin
            shift_rx_bit = {cur_rx[30:0], bit_in};
        end
`endif
    endfunction

    // Helper to advance TX shift register by 1 bit
    function automatic logic [31:0] shift_tx_bit(
        input logic [31:0] cur_tx,
        input logic        lsb_first
    );
        if (lsb_first) begin
            shift_tx_bit = {1'b0, cur_tx[31:1]};
        end else begin
            shift_tx_bit = {cur_tx[30:0], 1'b0};
        end
    endfunction

    always_ff @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            state_q           <= ST_IDLE;
            tx_shreg_q        <= 32'h0;
            rx_shreg_q        <= 32'h0;
            div_cnt_q         <= 16'd0;
            active_div_q      <= 16'd2;
            half_cnt_q        <= 6'd0;
            last_half_q       <= 6'd14;
            active_cpol_q     <= 1'b0;
            active_cpha_q     <= 1'b0;
            active_lsb_q      <= 1'b0;
            active_loopback_q <= 1'b0;
            active_fsize_q    <= 2'd0;
            sclk_q            <= 1'b0;
            cs_n_q            <= {NUM_CS{1'b1}};
        end else if (soft_rst_i) begin
            state_q           <= ST_IDLE;
            tx_shreg_q        <= 32'h0;
            rx_shreg_q        <= 32'h0;
            div_cnt_q         <= 16'd0;
            active_div_q      <= 16'd2;
            half_cnt_q        <= 6'd0;
            last_half_q       <= 6'd14;
            active_cpol_q     <= 1'b0;
            active_cpha_q     <= 1'b0;
            active_lsb_q      <= 1'b0;
            active_loopback_q <= 1'b0;
            active_fsize_q    <= 2'd0;
            sclk_q            <= 1'b0;
            cs_n_q            <= {NUM_CS{1'b1}};
        end else begin
            case (state_q)
                ST_IDLE: begin
                    sclk_q <= cpol_i;
                    if (enable_i && tx_valid_i) begin
                        state_q           <= ST_CS_SETUP;
                        active_div_q      <= eff_div;
                        div_cnt_q         <= eff_div - 16'd1;
                        half_cnt_q        <= 6'd0;
                        last_half_q       <= calc_last_half(frame_size_i);
                        active_cpol_q     <= cpol_i;
                        active_cpha_q     <= cpha_i;
                        active_lsb_q      <= lsb_first_i;
                        active_loopback_q <= loopback_i;
                        active_fsize_q    <= frame_size_i;
                        tx_shreg_q        <= load_tx_word(tx_data_i, frame_size_i, lsb_first_i);
                        rx_shreg_q        <= 32'h0;
                        cs_n_q            <= ~(NUM_CS'(1) << cs_sel_i);
                    end else begin
                        if (!auto_cs_i && enable_i) begin
                            cs_n_q <= ~(NUM_CS'(1) << cs_sel_i);
                        end else begin
                            cs_n_q <= {NUM_CS{1'b1}};
                        end
                    end
                end

                ST_CS_SETUP: begin
                    if (div_cnt_q == 16'd0) begin
                        // Leading edge of bit 0: sclk transitions cpol -> ~cpol
                        state_q    <= ST_SHIFT;
                        sclk_q     <= ~active_cpol_q;
                        div_cnt_q  <= active_div_q - 16'd1;
                        half_cnt_q <= 6'd0;
                        if (active_cpha_q == 1'b0) begin
                            rx_shreg_q <= shift_rx_bit(rx_shreg_q, miso_in, active_lsb_q);
                        end
`ifdef BUG_4
                        else begin
                            // BUG_4: Wrong sampling edge in CPHA==1 (samples on leading edge)
                            rx_shreg_q <= shift_rx_bit(rx_shreg_q, miso_in, active_lsb_q);
                        end
`endif
                    end else begin
                        div_cnt_q <= div_cnt_q - 16'd1;
                    end
                end

                ST_SHIFT: begin
`ifdef BUG_6
                    // BUG_6: Premature cs_n deassertion during final bit shift before trailing edge
                    if (half_cnt_q == last_half_q) begin
                        cs_n_q <= {NUM_CS{1'b1}};
                    end
`endif
                    if (div_cnt_q == 16'd0) begin
                        div_cnt_q <= active_div_q - 16'd1;
                        if (half_cnt_q[0] == 1'b0) begin
                            // Trailing edge: sclk transitions ~cpol -> cpol
                            sclk_q <= active_cpol_q;
                            if (active_cpha_q == 1'b0) begin
                                tx_shreg_q <= shift_tx_bit(tx_shreg_q, active_lsb_q);
                            end
`ifndef BUG_4
                            else begin
                                // CPHA==1 samples MISO on trailing edge
                                rx_shreg_q <= shift_rx_bit(rx_shreg_q, miso_in, active_lsb_q);
                            end
`endif
                            if (half_cnt_q == last_half_q) begin
                                state_q <= ST_CS_HOLD;
                            end else begin
                                half_cnt_q <= half_cnt_q + 6'd1;
                            end
                        end else begin
                            // Leading edge of bits 1..N-1: sclk transitions cpol -> ~cpol
                            sclk_q     <= ~active_cpol_q;
                            half_cnt_q <= half_cnt_q + 6'd1;
                            if (active_cpha_q == 1'b0) begin
                                rx_shreg_q <= shift_rx_bit(rx_shreg_q, miso_in, active_lsb_q);
                            end else begin
                                tx_shreg_q <= shift_tx_bit(tx_shreg_q, active_lsb_q);
`ifdef BUG_4
                                // BUG_4: Wrong sampling edge in CPHA==1 (samples on leading edge)
                                rx_shreg_q <= shift_rx_bit(rx_shreg_q, miso_in, active_lsb_q);
`endif
                            end
                        end
                    end else begin
                        div_cnt_q <= div_cnt_q - 16'd1;
                    end
                end

                ST_CS_HOLD: begin
                    sclk_q <= active_cpol_q;
                    if (div_cnt_q == 16'd0) begin
                        state_q <= ST_IDLE;
                        if (auto_cs_i || !enable_i) begin
                            cs_n_q <= {NUM_CS{1'b1}};
                        end
                    end else begin
                        div_cnt_q <= div_cnt_q - 16'd1;
                    end
                end

                default: begin
                    state_q <= ST_IDLE;
                    cs_n_q  <= {NUM_CS{1'b1}};
                end
            endcase
        end
    end

endmodule : spi_shift_engine
