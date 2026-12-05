`timescale 1ns/1ps
// =============================================================================
// Package: apb_spi_pkg
// Description: Shared constants, register offsets, bitfield positions, and
//              reset values for the APB3-to-SPI Master Controller IP.
// =============================================================================
package apb_spi_pkg;

    localparam int unsigned DEF_FIFO_DEPTH = 16;
    localparam int unsigned DEF_NUM_CS     = 4;
    localparam int unsigned DEF_ADDR_WIDTH = 8;

// --- BEGIN INLINED: apb_spi_defs.svh ---
// =============================================================================
// Header: apb_spi_defs.svh
// Description: Single-source-of-truth constants for APB3-to-SPI Master IP.
//              Included by both apb_spi_pkg (for TB/UVM/SVA) and apb_spi_master
//              (for portable Yosys/ASIC/FPGA synthesis compatibility).
// =============================================================================

    // APB3 Register Byte Offsets
    localparam logic [7:0] ADDR_CTRL        = 8'h00;
    localparam logic [7:0] ADDR_CLK_DIV     = 8'h04;
    localparam logic [7:0] ADDR_STATUS      = 8'h08;
    localparam logic [7:0] ADDR_INT_EN      = 8'h0C;
    localparam logic [7:0] ADDR_INT_STAT    = 8'h10;
    localparam logic [7:0] ADDR_TX_DATA     = 8'h14;
    localparam logic [7:0] ADDR_RX_DATA     = 8'h18;
    localparam logic [7:0] ADDR_IP_ID       = 8'h1C;
    localparam logic [7:0] ADDR_FIFO_THRESH = 8'h20;
    localparam logic [7:0] ADDR_CMD         = 8'h24;
    localparam logic [7:0] ADDR_MAX_VALID   = 8'h24;

    // Register Reset Values
    localparam logic [31:0] RST_CTRL        = 32'h0000_0020; // AUTO_CS = 1
    localparam logic [31:0] RST_CLK_DIV     = 32'h0000_0002; // DIV = 2
    localparam logic [31:0] RST_INT_EN      = 32'h0000_0000;
    localparam logic [31:0] RST_INT_STAT    = 32'h0000_0000;
    localparam logic [31:0] RST_IP_ID       = 32'h5350_4901; // "SPI\x01"
    localparam logic [31:0] RST_FIFO_THRESH = 32'h0000_0404; // TX=4, RX=4

    // CTRL Bit Indices
    localparam int CTRL_ENABLE_BIT     = 0;
    localparam int CTRL_CPOL_BIT       = 1;
    localparam int CTRL_CPHA_BIT       = 2;
    localparam int CTRL_LSB_FIRST_BIT  = 3;
    localparam int CTRL_LOOPBACK_BIT   = 4;
    localparam int CTRL_AUTO_CS_BIT    = 5;

    // Interrupt Bit Indices (INT_EN & INT_STAT)
    localparam int IRQ_TX_EMPTY_BIT  = 0;
    localparam int IRQ_RX_FULL_BIT   = 1;
    localparam int IRQ_TX_OVF_BIT    = 2;
    localparam int IRQ_RX_OVF_BIT    = 3;
    localparam int IRQ_RX_UDF_BIT    = 4;
    localparam int IRQ_XFER_DONE_BIT = 5;
// --- END INLINED: apb_spi_defs.svh ---

endpackage : apb_spi_pkg

// =============================================================================
// Module: sync_fifo
// Description: Parameterized synchronous single-clock FIFO with async active-low
//              reset, synchronous flush/clear, and registered occupancy counter.
// =============================================================================
module sync_fifo #(
    parameter int unsigned WIDTH = 32,
    parameter int unsigned DEPTH = 16
) (
    input  logic                      clk_i,
    input  logic                      rst_n_i,
    input  logic                      clear_i,
    input  logic                      push_i,
    input  logic [WIDTH-1:0]          wdata_i,
    input  logic                      pop_i,
    output logic [WIDTH-1:0]          rdata_o,
    output logic                      full_o,
    output logic                      empty_o,
    output logic [$clog2(DEPTH):0]    count_o
);

    localparam int unsigned ADDR_W = $clog2(DEPTH);
    localparam int unsigned CNT_W  = $clog2(DEPTH + 1);

    logic [WIDTH-1:0]  mem_q [0:DEPTH-1];
    logic [ADDR_W-1:0] wr_ptr_q;
    logic [ADDR_W-1:0] rd_ptr_q;
    logic [CNT_W-1:0]  count_q;

    logic do_push;
    logic do_pop;

    assign full_o  = (count_q == CNT_W'(DEPTH));
    assign empty_o = (count_q == CNT_W'(0));
    assign count_o = count_q;
    assign rdata_o = empty_o ? {WIDTH{1'b0}} : mem_q[rd_ptr_q];

    assign do_push = push_i && !full_o;
    assign do_pop  = pop_i  && !empty_o;

    always_ff @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            wr_ptr_q <= {ADDR_W{1'b0}};
            rd_ptr_q <= {ADDR_W{1'b0}};
            count_q  <= {CNT_W{1'b0}};
            for (int i = 0; i < DEPTH; i++) begin
                mem_q[i] <= {WIDTH{1'b0}};
            end
        end else if (clear_i) begin
            wr_ptr_q <= {ADDR_W{1'b0}};
            rd_ptr_q <= {ADDR_W{1'b0}};
            count_q  <= {CNT_W{1'b0}};
        end else begin
            if (do_push) begin
                mem_q[wr_ptr_q] <= wdata_i;
                wr_ptr_q <= (wr_ptr_q == ADDR_W'(DEPTH - 1)) ? {ADDR_W{1'b0}} : (wr_ptr_q + ADDR_W'(1));
            end
            if (do_pop) begin
                rd_ptr_q <= (rd_ptr_q == ADDR_W'(DEPTH - 1)) ? {ADDR_W{1'b0}} : (rd_ptr_q + ADDR_W'(1));
            end
            case ({do_push, do_pop})
                2'b10:   count_q <= count_q + CNT_W'(1);
                2'b01:   count_q <= count_q - CNT_W'(1);
                default: count_q <= count_q;
            endcase
        end
    end

endmodule : sync_fifo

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

// =============================================================================
// Module: apb_spi_master
// Description: APB3-Controlled SPI Master Controller with Dual 16-Deep TX/RX
//              FIFOs, 10 CSRs (RW/RO/W1C/WO/Reserved), 1-ws Data Port Access,
//              PSLVERR checking, Maskable Interrupts, and 10 Bug Injection Hooks.
// =============================================================================
module apb_spi_master #(
    parameter int unsigned FIFO_DEPTH = 16,
    parameter int unsigned NUM_CS     = 4,
    parameter int unsigned ADDR_WIDTH = 8
) (
    // APB3 Slave Interface
    input  logic                  pclk,
    input  logic                  presetn,
    input  logic                  psel,
    input  logic                  penable,
    input  logic                  pwrite,
    input  logic [ADDR_WIDTH-1:0] paddr,
    input  logic [31:0]           pwdata,
    output logic [31:0]           prdata,
    output logic                  pready,
    output logic                  pslverr,

    // SPI Master Interface
    output logic                  sclk,
    output logic                  mosi,
    input  logic                  miso,
    output logic [NUM_CS-1:0]     cs_n,

    // Interrupt Output
    output logic                  irq
);
// --- BEGIN INLINED: apb_spi_defs.svh ---
// =============================================================================
// Header: apb_spi_defs.svh
// Description: Single-source-of-truth constants for APB3-to-SPI Master IP.
//              Included by both apb_spi_pkg (for TB/UVM/SVA) and apb_spi_master
//              (for portable Yosys/ASIC/FPGA synthesis compatibility).
// =============================================================================

    // APB3 Register Byte Offsets
    localparam logic [7:0] ADDR_CTRL        = 8'h00;
    localparam logic [7:0] ADDR_CLK_DIV     = 8'h04;
    localparam logic [7:0] ADDR_STATUS      = 8'h08;
    localparam logic [7:0] ADDR_INT_EN      = 8'h0C;
    localparam logic [7:0] ADDR_INT_STAT    = 8'h10;
    localparam logic [7:0] ADDR_TX_DATA     = 8'h14;
    localparam logic [7:0] ADDR_RX_DATA     = 8'h18;
    localparam logic [7:0] ADDR_IP_ID       = 8'h1C;
    localparam logic [7:0] ADDR_FIFO_THRESH = 8'h20;
    localparam logic [7:0] ADDR_CMD         = 8'h24;
    localparam logic [7:0] ADDR_MAX_VALID   = 8'h24;

    // Register Reset Values
    localparam logic [31:0] RST_CTRL        = 32'h0000_0020; // AUTO_CS = 1
    localparam logic [31:0] RST_CLK_DIV     = 32'h0000_0002; // DIV = 2
    localparam logic [31:0] RST_INT_EN      = 32'h0000_0000;
    localparam logic [31:0] RST_INT_STAT    = 32'h0000_0000;
    localparam logic [31:0] RST_IP_ID       = 32'h5350_4901; // "SPI\x01"
    localparam logic [31:0] RST_FIFO_THRESH = 32'h0000_0404; // TX=4, RX=4

    // CTRL Bit Indices
    localparam int CTRL_ENABLE_BIT     = 0;
    localparam int CTRL_CPOL_BIT       = 1;
    localparam int CTRL_CPHA_BIT       = 2;
    localparam int CTRL_LSB_FIRST_BIT  = 3;
    localparam int CTRL_LOOPBACK_BIT   = 4;
    localparam int CTRL_AUTO_CS_BIT    = 5;

    // Interrupt Bit Indices (INT_EN & INT_STAT)
    localparam int IRQ_TX_EMPTY_BIT  = 0;
    localparam int IRQ_RX_FULL_BIT   = 1;
    localparam int IRQ_TX_OVF_BIT    = 2;
    localparam int IRQ_RX_OVF_BIT    = 3;
    localparam int IRQ_RX_UDF_BIT    = 4;
    localparam int IRQ_XFER_DONE_BIT = 5;
// --- END INLINED: apb_spi_defs.svh ---

    localparam int unsigned CNT_W = $clog2(FIFO_DEPTH + 1);

    // -------------------------------------------------------------------------
    // CSR Registers
    // -------------------------------------------------------------------------
    logic [9:0]  ctrl_q;         // [9:0] active bits of CTRL
    logic [15:0] clk_div_q;      // [15:0] DIV
    logic [5:0]  int_en_q;       // [5:0] INT_EN
    logic [5:0]  int_stat_q;     // [5:0] INT_STAT (W1C)
    logic [3:0]  tx_thresh_q;    // FIFO_THRESH[3:0]
    logic [3:0]  rx_thresh_q;    // FIFO_THRESH[11:8]

    // Self-clearing command pulses (1 cycle)
    logic        cmd_tx_clr_q;
    logic        cmd_rx_clr_q;
    logic        cmd_soft_rst_q;

    // APB wait-state tracker for TX_DATA / RX_DATA (1 wait state)
    logic        apb_wait_seen_q;

    // -------------------------------------------------------------------------
    // FIFO & Shift Engine Signals
    // -------------------------------------------------------------------------
    logic              tx_push;
    logic              tx_pop;
    logic [31:0]       tx_rdata;
    logic              tx_full;
    logic              tx_empty;
    logic [CNT_W-1:0]  tx_count;

    logic              rx_push;
    logic [31:0]       rx_wdata;
    logic              rx_pop;
    logic [31:0]       rx_rdata;
    logic              rx_full;
    logic              rx_empty;
    logic [CNT_W-1:0]  rx_count;

    logic              rx_ovf_pulse;
    logic              xfer_done_pulse;
    logic              spi_busy;

    // Edge-detection helpers for sticky TX_EMPTY_IS / RX_FULL_IS
    logic              tx_empty_d;
    logic              rx_full_d;
    logic              tx_became_empty;
    logic              rx_became_full;

    // APB decode signals
    logic              apb_access;
    logic              is_data_port;
    logic              addr_aligned;
    logic              addr_in_range;
    logic              addr_valid;
    logic              write_to_ro;
    logic              tx_ovf_access;
    logic              rx_udf_access;
    logic              apb_err_cond;
    logic              apb_fire;

    // -------------------------------------------------------------------------
    // APB3 Address Decode, Wait-State & Error Logic
    // -------------------------------------------------------------------------
    assign apb_access    = psel && penable;
    assign addr_aligned  = (paddr[1:0] == 2'b00);
    assign addr_in_range = (paddr <= ADDR_MAX_VALID);
    assign addr_valid    = addr_aligned && addr_in_range;

    assign is_data_port  = (paddr == ADDR_TX_DATA) || (paddr == ADDR_RX_DATA);

    assign write_to_ro   = pwrite && ((paddr == ADDR_STATUS) ||
                                      (paddr == ADDR_RX_DATA) ||
                                      (paddr == ADDR_IP_ID));

    // BUG_1: Off-by-one TX FIFO full check
`ifdef BUG_1
    wire tx_full_effective = (tx_count >= CNT_W'(FIFO_DEPTH - 1));
`else
    wire tx_full_effective = tx_full;
`endif

    assign tx_ovf_access = pwrite && (paddr == ADDR_TX_DATA) && tx_full_effective;
    assign rx_udf_access = !pwrite && (paddr == ADDR_RX_DATA) && rx_empty;

`ifdef BUG_10
    // BUG_10: Unmapped APB address (> 0x24) fails to assert PSLVERR
    assign apb_err_cond = (!addr_aligned && addr_in_range) ||
                          write_to_ro || tx_ovf_access || rx_udf_access;
`else
    assign apb_err_cond = !addr_valid || write_to_ro || tx_ovf_access || rx_udf_access;
`endif

    // PREADY: 1 wait state on TX_DATA / RX_DATA, 0 wait states on all other accesses
    always_comb begin
        if (!apb_access) begin
            pready = 1'b0;
        end else if (is_data_port) begin
            pready = apb_wait_seen_q;
        end else begin
            pready = 1'b1;
        end
    end

    assign apb_fire = apb_access && pready;

`ifdef BUG_2
    // BUG_2: Asserts PSLVERR prematurely during APB SETUP phase (psel && !penable)
    assign pslverr = psel && apb_err_cond && (!penable || pready);
`else
    assign pslverr = apb_fire && apb_err_cond;
`endif

    // APB wait-state flop
    always_ff @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            apb_wait_seen_q <= 1'b0;
        end else if (cmd_soft_rst_q) begin
            apb_wait_seen_q <= 1'b0;
        end else if (apb_access && is_data_port && !apb_wait_seen_q) begin
            apb_wait_seen_q <= 1'b1;
        end else begin
            apb_wait_seen_q <= 1'b0;
        end
    end

    // -------------------------------------------------------------------------
    // FIFO Push/Pop Gating
    // -------------------------------------------------------------------------
    assign tx_push = apb_fire && pwrite && (paddr == ADDR_TX_DATA) && !tx_full_effective;
    assign rx_pop  = apb_fire && !pwrite && (paddr == ADDR_RX_DATA) && !rx_empty;

    // -------------------------------------------------------------------------
    // TX & RX 16-Deep Synchronous FIFOs
    // -------------------------------------------------------------------------
    sync_fifo #(
        .WIDTH(32),
        .DEPTH(FIFO_DEPTH)
    ) u_tx_fifo (
        .clk_i   (pclk),
        .rst_n_i (presetn),
        .clear_i (cmd_tx_clr_q || cmd_soft_rst_q),
        .push_i  (tx_push),
        .wdata_i (pwdata),
        .pop_i   (tx_pop),
        .rdata_o (tx_rdata),
        .full_o  (tx_full),
        .empty_o (tx_empty),
        .count_o (tx_count)
    );

    sync_fifo #(
        .WIDTH(32),
        .DEPTH(FIFO_DEPTH)
    ) u_rx_fifo (
        .clk_i   (pclk),
        .rst_n_i (presetn),
        .clear_i (cmd_rx_clr_q || cmd_soft_rst_q),
        .push_i  (rx_push),
        .wdata_i (rx_wdata),
        .pop_i   (rx_pop),
        .rdata_o (rx_rdata),
        .full_o  (rx_full),
        .empty_o (rx_empty),
        .count_o (rx_count)
    );

    // -------------------------------------------------------------------------
    // SPI Master Shift Engine
    // -------------------------------------------------------------------------
    spi_shift_engine #(
        .NUM_CS(NUM_CS)
    ) u_spi_shift_engine (
        .clk_i          (pclk),
        .rst_n_i        (presetn),
        .soft_rst_i     (cmd_soft_rst_q),
        .enable_i       (ctrl_q[CTRL_ENABLE_BIT]),
        .tx_valid_i     (!tx_empty),
        .tx_data_i      (tx_rdata),
        .cpol_i         (ctrl_q[CTRL_CPOL_BIT]),
        .cpha_i         (ctrl_q[CTRL_CPHA_BIT]),
        .lsb_first_i    (ctrl_q[CTRL_LSB_FIRST_BIT]),
        .loopback_i     (ctrl_q[CTRL_LOOPBACK_BIT]),
        .auto_cs_i      (ctrl_q[CTRL_AUTO_CS_BIT]),
        .cs_sel_i       (ctrl_q[7:6]),
        .frame_size_i   (ctrl_q[9:8]),
        .clk_div_i      (clk_div_q),
        .rx_full_i      (rx_full),
        .tx_pop_o       (tx_pop),
        .rx_push_o      (rx_push),
        .rx_data_o      (rx_wdata),
        .rx_ovf_pulse_o (rx_ovf_pulse),
        .xfer_done_o    (xfer_done_pulse),
        .busy_o         (spi_busy),
        .sclk_o         (sclk),
        .mosi_o         (mosi),
        .miso_i         (miso),
        .cs_n_o         (cs_n)
    );

    // -------------------------------------------------------------------------
    // CSR Write, W1C Interrupt Status & Self-Clearing Command Logic
    // -------------------------------------------------------------------------
    assign tx_became_empty = !tx_empty_d && tx_empty && !(cmd_tx_clr_q || cmd_soft_rst_q);
    assign rx_became_full  = !rx_full_d  && rx_full;

    always_ff @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            ctrl_q         <= RST_CTRL[9:0];
`ifdef BUG_5
            // BUG_5: CLK_DIV reset value mismatch (0x0005 instead of 0x0002)
            clk_div_q      <= 16'h0005;
`else
            clk_div_q      <= RST_CLK_DIV[15:0];
`endif
            int_en_q       <= RST_INT_EN[5:0];
            int_stat_q     <= RST_INT_STAT[5:0];
            tx_thresh_q    <= RST_FIFO_THRESH[3:0];
            rx_thresh_q    <= RST_FIFO_THRESH[11:8];
            cmd_tx_clr_q   <= 1'b0;
            cmd_rx_clr_q   <= 1'b0;
            cmd_soft_rst_q <= 1'b0;
            tx_empty_d     <= 1'b1;
            rx_full_d      <= 1'b0;
        end else if (cmd_soft_rst_q) begin
            ctrl_q         <= RST_CTRL[9:0];
`ifdef BUG_5
            clk_div_q      <= 16'h0005;
`else
            clk_div_q      <= RST_CLK_DIV[15:0];
`endif
            int_en_q       <= RST_INT_EN[5:0];
            int_stat_q     <= RST_INT_STAT[5:0];
            tx_thresh_q    <= RST_FIFO_THRESH[3:0];
            rx_thresh_q    <= RST_FIFO_THRESH[11:8];
            cmd_tx_clr_q   <= 1'b0;
            cmd_rx_clr_q   <= 1'b0;
            cmd_soft_rst_q <= 1'b0;
            tx_empty_d     <= 1'b1;
            rx_full_d      <= 1'b0;
        end else begin
            logic [5:0] w1c_mask;
            logic [5:0] hw_set_mask;

            // Self-clearing command bits default to 0 each cycle
            cmd_tx_clr_q   <= 1'b0;
            cmd_rx_clr_q   <= 1'b0;
            cmd_soft_rst_q <= 1'b0;

            tx_empty_d     <= tx_empty;
            rx_full_d      <= rx_full;

            w1c_mask    = 6'b0;
            hw_set_mask = 6'b0;

            // Hardware interrupt sources
            hw_set_mask[IRQ_TX_EMPTY_BIT]  = tx_became_empty;
            hw_set_mask[IRQ_RX_FULL_BIT]   = rx_became_full;
            hw_set_mask[IRQ_TX_OVF_BIT]    = apb_fire && tx_ovf_access;
`ifdef BUG_8
            // BUG_8: RX FIFO overflow fails to set RX_OVF_IS
            hw_set_mask[IRQ_RX_OVF_BIT]    = 1'b0;
`else
            hw_set_mask[IRQ_RX_OVF_BIT]    = rx_ovf_pulse;
`endif
            hw_set_mask[IRQ_RX_UDF_BIT]    = apb_fire && rx_udf_access;
            hw_set_mask[IRQ_XFER_DONE_BIT] = xfer_done_pulse;

            if (apb_fire && pwrite && addr_valid) begin
                case (paddr)
                    ADDR_CTRL:        ctrl_q      <= pwdata[9:0];
                    ADDR_CLK_DIV:     clk_div_q   <= pwdata[15:0];
                    ADDR_INT_EN:      int_en_q    <= pwdata[5:0];
                    ADDR_INT_STAT: begin
`ifdef BUG_3
                        // BUG_3: W1C fails to clear INT_STAT[5] (XFER_DONE_IS)
                        w1c_mask = {1'b0, pwdata[4:0]};
`else
                        w1c_mask = pwdata[5:0];
`endif
                    end
                    ADDR_FIFO_THRESH: begin
                        tx_thresh_q <= pwdata[3:0];
                        rx_thresh_q <= pwdata[11:8];
                    end
                    ADDR_CMD: begin
                        cmd_tx_clr_q   <= pwdata[0];
                        cmd_rx_clr_q   <= pwdata[1];
                        cmd_soft_rst_q <= pwdata[2];
                    end
                    default: ;
                endcase
            end

            // Hardware set takes priority over simultaneous W1C on the same bit
            int_stat_q <= (int_stat_q & ~w1c_mask) | hw_set_mask;
        end
    end

    // -------------------------------------------------------------------------
    // CSR Read Multiplexer
    // -------------------------------------------------------------------------
    always_comb begin
        prdata = 32'h0;
        if (psel && !pwrite && addr_valid) begin
            case (paddr)
                ADDR_CTRL:        prdata = {22'h0, ctrl_q};
                ADDR_CLK_DIV:     prdata = {16'h0, clk_div_q};
                ADDR_STATUS:      prdata = {11'h0,
                                            rx_count,
                                            3'b000,
                                            tx_count,
                                            3'b000,
                                            rx_full,
                                            rx_empty,
                                            tx_full_effective,
                                            tx_empty,
                                            spi_busy};
                ADDR_INT_EN:      prdata = {26'h0, int_en_q};
                ADDR_INT_STAT:    prdata = {26'h0, int_stat_q};
                ADDR_TX_DATA:     prdata = 32'h0;
                ADDR_RX_DATA:     prdata = rx_empty ? 32'h0 : rx_rdata;
                ADDR_IP_ID:       prdata = RST_IP_ID;
                ADDR_FIFO_THRESH: prdata = {20'h0, rx_thresh_q, 4'h0, tx_thresh_q};
                ADDR_CMD:         prdata = 32'h0;
                default:          prdata = 32'h0;
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // Interrupt Output
    // -------------------------------------------------------------------------
`ifdef BUG_9
    // BUG_9: Interrupt mask bypass (ignores INT_EN)
    assign irq = |int_stat_q;
`else
    assign irq = |(int_stat_q & int_en_q);
`endif

endmodule : apb_spi_master

// =============================================================================
// Module: apb_spi_sva
// Description: 20 Concurrent SVA Protocol, FIFO, IRQ, and W1C Assertions +
//              6 Cover Properties for apb_spi_master.
//              - Commercial Simulators (Questa/VCS/Xcelium/Riviera-PRO): Full
//                IEEE 1800-2017 concurrent SVA properties & cover properties.
//              - Verilator (--binary --assert): Clocked cycle-accurate mirror
//                of all 20 rules with live eval/error counters.
// =============================================================================
module apb_spi_sva #(
    parameter int unsigned FIFO_DEPTH = 16,
    parameter int unsigned NUM_CS     = 4,
    parameter int unsigned ADDR_WIDTH = 8
) (
    input  logic                        pclk,
    input  logic                        presetn,
    // APB3 interface
    input  logic                        psel,
    input  logic                        penable,
    input  logic                        pwrite,
    input  logic [ADDR_WIDTH-1:0]       paddr,
    input  logic [31:0]                 pwdata,
    input  logic                        pready,
    input  logic                        pslverr,
    // SPI interface
    input  logic                        sclk,
    input  logic                        mosi,
    input  logic [NUM_CS-1:0]           cs_n,
    input  logic                        irq,
    // Internal DUT observation signals (bound via bind)
    input  logic                        spi_busy,
    input  logic                        cpol,
    input  logic                        cpha,
    input  logic                        auto_cs,
    input  logic [$clog2(FIFO_DEPTH):0] tx_count,
    input  logic [$clog2(FIFO_DEPTH):0] rx_count,
    input  logic                        tx_empty,
    input  logic                        tx_full_eff,
    input  logic                        rx_empty,
    input  logic                        rx_full,
    input  logic [5:0]                  int_en,
    input  logic [5:0]                  int_stat,
    input  logic                        cmd_tx_clr,
    input  logic                        cmd_rx_clr,
    input  logic                        cmd_soft_rst,
    input  logic [5:0]                  hw_irq_set,
    // Diagnostic counters (useful in local_tb & UVM)
    output longint unsigned             sva_eval_cnt_o,
    output longint unsigned             sva_err_cnt_o
);

`ifndef VERILATOR
    // =========================================================================
    // IEEE 1800-2017 Concurrent SVA Properties (Questa / VCS / Xcelium / Riviera)
    // =========================================================================
    default clocking cb @(posedge pclk); endclocking
    default disable iff (!presetn || cmd_soft_rst);

    // -------------------------------------------------------------------------
    // APB3 Protocol Assertions (1..7)
    // -------------------------------------------------------------------------
    // 1. PENABLE cannot be high without PSEL
    property p_apb_penable_valid;
        penable |-> psel;
    endproperty
    AST_APB_PENABLE_VALID: assert property (p_apb_penable_valid)
        else $error("[SVA FAIL][AST_APB_PENABLE_VALID] PENABLE asserted without PSEL");

    // 2. APB SETUP phase must transition to ACCESS phase with stable controls
    property p_apb_setup_to_access;
        (psel && !penable) |=> (psel && penable &&
                                 $stable(pwrite) && $stable(paddr) && $stable(pwdata));
    endproperty
    AST_APB_SETUP_TO_ACCESS: assert property (p_apb_setup_to_access)
        else $error("[SVA FAIL][AST_APB_SETUP_TO_ACCESS] APB SETUP did not hold into ACCESS");

    // 3. Control/address/write-data must stay stable across APB wait states
    property p_apb_stable_wait;
        (psel && penable && !pready) |=> (psel && penable &&
                                          $stable(pwrite) && $stable(paddr) && $stable(pwdata));
    endproperty
    AST_APB_STABLE_WAIT: assert property (p_apb_stable_wait)
        else $error("[SVA FAIL][AST_APB_STABLE_WAIT] APB signals changed during wait state");

    // 4. PREADY must be low outside ACCESS phase
    property p_apb_pready_low_idle;
        !(psel && penable) |-> !pready;
    endproperty
    AST_APB_PREADY_LOW_IDLE: assert property (p_apb_pready_low_idle)
        else $error("[SVA FAIL][AST_APB_PREADY_LOW_IDLE] PREADY high outside APB ACCESS");

    // 5. PSLVERR may only assert during ACCESS when PREADY is high (catches BUG_2)
    property p_apb_pslverr_only_access;
        !(psel && penable && pready) |-> !pslverr;
    endproperty
    AST_APB_PSLVERR_ONLY_ACCESS: assert property (p_apb_pslverr_only_access)
        else $error("[SVA FAIL][AST_APB_PSLVERR_ONLY_ACCESS] PSLVERR asserted outside completed ACCESS");

    // 6. TX_DATA (0x14) and RX_DATA (0x18) require exactly 1 wait state
    property p_apb_data_wait_state;
        (psel && !penable && (paddr == 8'h14 || paddr == 8'h18))
            |=> (psel && penable && !pready) ##1 (psel && penable && pready);
    endproperty
    AST_APB_DATA_WAIT_STATE: assert property (p_apb_data_wait_state)
        else $error("[SVA FAIL][AST_APB_DATA_WAIT_STATE] Data port did not insert exactly 1 wait state");

    // 7. All non-data CSR accesses complete with 0 wait states
    property p_apb_csr_zero_ws;
        (psel && !penable && (paddr != 8'h14 && paddr != 8'h18))
            |=> (psel && penable && pready);
    endproperty
    AST_APB_CSR_ZERO_WS: assert property (p_apb_csr_zero_ws)
        else $error("[SVA FAIL][AST_APB_CSR_ZERO_WS] CSR access did not complete with 0 wait states");

    // -------------------------------------------------------------------------
    // SPI Protocol Assertions (8..13)
    // -------------------------------------------------------------------------
    // 8. At most one CS_N line active (low) at any cycle
    property p_spi_cs_onehot;
        (cs_n != {NUM_CS{1'b1}}) |-> $onehot(~cs_n);
    endproperty
    AST_SPI_CS_ONEHOT: assert property (p_spi_cs_onehot)
        else $error("[SVA FAIL][AST_SPI_CS_ONEHOT] Multiple CS_N lines asserted simultaneously");

    // 9. When SPI engine is idle and AUTO_CS=1, all CS_N lines must be deasserted
    property p_spi_cs_deassert_idle;
        (!spi_busy && auto_cs) |-> (cs_n == {NUM_CS{1'b1}});
    endproperty
    AST_SPI_CS_DEASSERT_IDLE: assert property (p_spi_cs_deassert_idle)
        else $error("[SVA FAIL][AST_SPI_CS_DEASSERT_IDLE] CS_N asserted while idle with AUTO_CS=1");

    // 10. While SPI shift engine is busy, CS_N stays asserted and glitch-free (catches BUG_6)
    property p_spi_cs_no_glitch;
        (spi_busy && $past(spi_busy)) |-> ((cs_n != {NUM_CS{1'b1}}) && $stable(cs_n));
    endproperty
    AST_SPI_CS_NO_GLITCH: assert property (p_spi_cs_no_glitch)
        else $error("[SVA FAIL][AST_SPI_CS_NO_GLITCH] CS_N deasserted or glitched mid-transfer");

    // 11. SCLK must match CPOL whenever SPI shift engine is idle
    property p_spi_sclk_idle;
        (!spi_busy) |-> (sclk == cpol);
    endproperty
    AST_SPI_SCLK_IDLE: assert property (p_spi_sclk_idle)
        else $error("[SVA FAIL][AST_SPI_SCLK_IDLE] SCLK does not match CPOL while idle");

    // 12. In CPHA=0, MOSI must be stable across leading SCLK edge (cpol -> ~cpol)
    property p_spi_cpha0_mosi_stable;
        (spi_busy && $past(spi_busy) && !cpha && (sclk != $past(sclk)) && (sclk == ~cpol))
            |-> $stable(mosi);
    endproperty
    AST_SPI_CPHA0_MOSI_STABLE: assert property (p_spi_cpha0_mosi_stable)
        else $error("[SVA FAIL][AST_SPI_CPHA0_MOSI_STABLE] MOSI changed on CPHA=0 leading edge");

    // 13. In CPHA=1, MOSI must be stable across trailing SCLK edge (~cpol -> cpol)
    property p_spi_cpha1_mosi_stable;
        (spi_busy && $past(spi_busy) && cpha && (sclk != $past(sclk)) && (sclk == cpol))
            |-> $stable(mosi);
    endproperty
    AST_SPI_CPHA1_MOSI_STABLE: assert property (p_spi_cpha1_mosi_stable)
        else $error("[SVA FAIL][AST_SPI_CPHA1_MOSI_STABLE] MOSI changed on CPHA=1 trailing edge");

    // -------------------------------------------------------------------------
    // FIFO Assertions (14..17)
    // -------------------------------------------------------------------------
    // 14. TX FIFO count within [0, FIFO_DEPTH]
    property p_fifo_tx_bounds;
        tx_count <= FIFO_DEPTH;
    endproperty
    AST_FIFO_TX_BOUNDS: assert property (p_fifo_tx_bounds)
        else $error("[SVA FAIL][AST_FIFO_TX_BOUNDS] TX FIFO occupancy exceeded FIFO_DEPTH");

    // 15. RX FIFO count within [0, FIFO_DEPTH]
    property p_fifo_rx_bounds;
        rx_count <= FIFO_DEPTH;
    endproperty
    AST_FIFO_RX_BOUNDS: assert property (p_fifo_rx_bounds)
        else $error("[SVA FAIL][AST_FIFO_RX_BOUNDS] RX FIFO occupancy exceeded FIFO_DEPTH");

    // 16. TX EMPTY/FULL flags match occupancy count (catches BUG_1)
    property p_fifo_tx_flags;
        (tx_empty == (tx_count == 0)) && (tx_full_eff == (tx_count == FIFO_DEPTH));
    endproperty
    AST_FIFO_TX_FLAGS: assert property (p_fifo_tx_flags)
        else $error("[SVA FAIL][AST_FIFO_TX_FLAGS] TX FIFO empty/full flag mismatch with count");

    // 17. RX EMPTY/FULL flags match occupancy count
    property p_fifo_rx_flags;
        (rx_empty == (rx_count == 0)) && (rx_full == (rx_count == FIFO_DEPTH));
    endproperty
    AST_FIFO_RX_FLAGS: assert property (p_fifo_rx_flags)
        else $error("[SVA FAIL][AST_FIFO_RX_FLAGS] RX FIFO empty/full flag mismatch with count");

    // -------------------------------------------------------------------------
    // IRQ, Self-Clearing CMD & W1C Assertions (18..20)
    // -------------------------------------------------------------------------
    // 18. IRQ output equals masked OR of INT_STAT & INT_EN (catches BUG_9)
    property p_irq_mask_match;
        irq == |(int_stat & int_en);
    endproperty
    AST_IRQ_MASK_MATCH: assert property (p_irq_mask_match)
        else $error("[SVA FAIL][AST_IRQ_MASK_MATCH] IRQ output violates INT_STAT & INT_EN mask");

    // 19. Self-clearing command pulses last at most 1 clock cycle
    property p_cmd_self_clear;
        (cmd_tx_clr || cmd_rx_clr || cmd_soft_rst)
            |=> (!cmd_tx_clr && !cmd_rx_clr && !cmd_soft_rst);
    endproperty
    AST_CMD_SELF_CLEAR: assert property (p_cmd_self_clear)
        else $error("[SVA FAIL][AST_CMD_SELF_CLEAR] CMD pulse failed to self-clear in 1 cycle");

    // 20. W1C on INT_STAT (0x10) clears written 1 bits when no concurrent HW set occurs (catches BUG_3)
    property p_w1c_clears;
        logic [5:0] clr_vec;
        (psel && penable && pready && pwrite && (paddr == 8'h10),
            clr_vec = pwdata[5:0] & ~hw_irq_set)
            |=> ((int_stat & clr_vec) == 6'h0);
    endproperty
    AST_W1C_CLEARS: assert property (p_w1c_clears)
        else $error("[SVA FAIL][AST_W1C_CLEARS] W1C write to INT_STAT failed to clear bits");

    // -------------------------------------------------------------------------
    // Functional Cover Properties (6 protocol scenarios)
    // -------------------------------------------------------------------------
    COV_APB_DATA_WAIT:   cover property (psel && penable && !pready && (paddr == 8'h14 || paddr == 8'h18));
    COV_APB_PSLVERR:     cover property (psel && penable && pready && pslverr);
    COV_SPI_TX_FULL:     cover property (tx_full_eff);
    COV_SPI_RX_FULL:     cover property (rx_full);
    COV_IRQ_ASSERTED:    cover property (irq);
    COV_W1C_CLEAR:       cover property (psel && penable && pready && pwrite && (paddr == 8'h10) && (pwdata[5:0] != 6'h0));

    // Simple evaluation counter in non-Verilator mode
    always_ff @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            sva_eval_cnt_o <= 64'd0;
            sva_err_cnt_o  <= 64'd0;
        end else begin
            sva_eval_cnt_o <= sva_eval_cnt_o + 64'd20;
        end
    end

`else
    // =========================================================================
    // Clocked SVA Implementation for Open-Source Verilator (20 Rules Live)
    // =========================================================================
    localparam int unsigned CNT_W = $clog2(FIFO_DEPTH + 1);

    logic                  prev_setup_q;
    logic                  prev_wait_q;
    logic                  prev_data_setup_q;
    logic                  prev_data_wait_q;
    logic                  prev_csr_setup_q;
    logic                  prev_pwrite_q;
    logic [ADDR_WIDTH-1:0] prev_paddr_q;
    logic [31:0]           prev_pwdata_q;
    logic                  prev_spi_busy_q;
    logic [NUM_CS-1:0]     prev_cs_n_q;
    logic                  prev_sclk_q;
    logic                  prev_mosi_q;
    logic                  prev_cmd_any_q;
    logic                  prev_w1c_valid_q;
    logic [5:0]            prev_w1c_clr_q;
    logic                  prev_valid_q;

    task automatic report_sva_fail(input string rule_id, input string msg);
        sva_err_cnt_o <= sva_err_cnt_o + 64'd1;
        $display("[SVA FAIL][%s] @%0t: %s", rule_id, $time, msg);
    endtask

    always_ff @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            prev_setup_q      <= 1'b0;
            prev_wait_q       <= 1'b0;
            prev_data_setup_q <= 1'b0;
            prev_data_wait_q  <= 1'b0;
            prev_csr_setup_q  <= 1'b0;
            prev_pwrite_q     <= 1'b0;
            prev_paddr_q      <= {ADDR_WIDTH{1'b0}};
            prev_pwdata_q     <= 32'h0;
            prev_spi_busy_q   <= 1'b0;
            prev_cs_n_q       <= {NUM_CS{1'b1}};
            prev_sclk_q       <= 1'b0;
            prev_mosi_q       <= 1'b0;
            prev_cmd_any_q    <= 1'b0;
            prev_w1c_valid_q  <= 1'b0;
            prev_w1c_clr_q    <= 6'h0;
            prev_valid_q      <= 1'b0;
            sva_eval_cnt_o    <= 64'd0;
            sva_err_cnt_o     <= 64'd0;
        end else if (cmd_soft_rst) begin
            prev_setup_q      <= 1'b0;
            prev_wait_q       <= 1'b0;
            prev_data_setup_q <= 1'b0;
            prev_data_wait_q  <= 1'b0;
            prev_csr_setup_q  <= 1'b0;
            prev_spi_busy_q   <= 1'b0;
            prev_cmd_any_q    <= 1'b0;
            prev_w1c_valid_q  <= 1'b0;
            prev_w1c_clr_q    <= 6'h0;
            prev_valid_q      <= 1'b0;
            sva_eval_cnt_o    <= sva_eval_cnt_o + 64'd20;
        end else begin
            sva_eval_cnt_o <= sva_eval_cnt_o + 64'd20;

            // 1. AST_APB_PENABLE_VALID
            if (penable && !psel)
                report_sva_fail("AST_APB_PENABLE_VALID", "PENABLE high without PSEL");

            // 2. AST_APB_SETUP_TO_ACCESS
            if (prev_setup_q) begin
                if (!(psel && penable &&
                      pwrite == prev_pwrite_q && paddr == prev_paddr_q && pwdata == prev_pwdata_q))
                    report_sva_fail("AST_APB_SETUP_TO_ACCESS", "APB SETUP did not hold into ACCESS");
            end

            // 3. AST_APB_STABLE_WAIT
            if (prev_wait_q) begin
                if (!(psel && penable &&
                      pwrite == prev_pwrite_q && paddr == prev_paddr_q && pwdata == prev_pwdata_q))
                    report_sva_fail("AST_APB_STABLE_WAIT", "APB signals changed during wait state");
            end

            // 4. AST_APB_PREADY_LOW_IDLE
            if (!(psel && penable) && pready)
                report_sva_fail("AST_APB_PREADY_LOW_IDLE", "PREADY high outside APB ACCESS");

            // 5. AST_APB_PSLVERR_ONLY_ACCESS (catches BUG_2)
            if (!(psel && penable && pready) && pslverr)
                report_sva_fail("AST_APB_PSLVERR_ONLY_ACCESS", "PSLVERR asserted outside completed ACCESS");

            // 6. AST_APB_DATA_WAIT_STATE
            if (prev_data_setup_q) begin
                if (!(psel && penable && !pready))
                    report_sva_fail("AST_APB_DATA_WAIT_STATE", "Data port missed 1st wait-state cycle");
            end
            if (prev_data_wait_q) begin
                if (!(psel && penable && pready))
                    report_sva_fail("AST_APB_DATA_WAIT_STATE", "Data port missed 2nd ready cycle");
            end

            // 7. AST_APB_CSR_ZERO_WS
            if (prev_csr_setup_q) begin
                if (!(psel && penable && pready))
                    report_sva_fail("AST_APB_CSR_ZERO_WS", "Non-data CSR did not complete in 0 wait states");
            end

            // 8. AST_SPI_CS_ONEHOT
            if (cs_n != {NUM_CS{1'b1}} && !$onehot(~cs_n))
                report_sva_fail("AST_SPI_CS_ONEHOT", "Multiple CS_N lines low simultaneously");

            // 9. AST_SPI_CS_DEASSERT_IDLE
            if (!spi_busy && auto_cs && (cs_n != {NUM_CS{1'b1}}))
                report_sva_fail("AST_SPI_CS_DEASSERT_IDLE", "CS_N asserted while idle with AUTO_CS=1");

            // 10. AST_SPI_CS_NO_GLITCH (catches BUG_6)
            if (prev_valid_q && spi_busy && prev_spi_busy_q) begin
                if ((cs_n == {NUM_CS{1'b1}}) || (cs_n != prev_cs_n_q))
                    report_sva_fail("AST_SPI_CS_NO_GLITCH", "CS_N deasserted or glitched mid-transfer");
            end

            // 11. AST_SPI_SCLK_IDLE
            if (!spi_busy && (sclk != cpol))
                report_sva_fail("AST_SPI_SCLK_IDLE", "SCLK != CPOL while idle");

            // 12. AST_SPI_CPHA0_MOSI_STABLE
            if (prev_valid_q && spi_busy && prev_spi_busy_q && !cpha &&
                (sclk != prev_sclk_q) && (sclk == ~cpol)) begin
                if (mosi != prev_mosi_q)
                    report_sva_fail("AST_SPI_CPHA0_MOSI_STABLE", "MOSI changed on CPHA=0 leading edge");
            end

            // 13. AST_SPI_CPHA1_MOSI_STABLE
            if (prev_valid_q && spi_busy && prev_spi_busy_q && cpha &&
                (sclk != prev_sclk_q) && (sclk == cpol)) begin
                if (mosi != prev_mosi_q)
                    report_sva_fail("AST_SPI_CPHA1_MOSI_STABLE", "MOSI changed on CPHA=1 trailing edge");
            end

            // 14. AST_FIFO_TX_BOUNDS
            if (tx_count > CNT_W'(FIFO_DEPTH))
                report_sva_fail("AST_FIFO_TX_BOUNDS", "TX FIFO count > FIFO_DEPTH");

            // 15. AST_FIFO_RX_BOUNDS
            if (rx_count > CNT_W'(FIFO_DEPTH))
                report_sva_fail("AST_FIFO_RX_BOUNDS", "RX FIFO count > FIFO_DEPTH");

            // 16. AST_FIFO_TX_FLAGS (catches BUG_1)
            if ((tx_empty != (tx_count == CNT_W'(0))) ||
                (tx_full_eff != (tx_count == CNT_W'(FIFO_DEPTH))))
                report_sva_fail("AST_FIFO_TX_FLAGS", "TX FIFO empty/full flag mismatch with count");

            // 17. AST_FIFO_RX_FLAGS
            if ((rx_empty != (rx_count == CNT_W'(0))) ||
                (rx_full != (rx_count == CNT_W'(FIFO_DEPTH))))
                report_sva_fail("AST_FIFO_RX_FLAGS", "RX FIFO empty/full flag mismatch with count");

            // 18. AST_IRQ_MASK_MATCH (catches BUG_9)
            if (irq != (|(int_stat & int_en)))
                report_sva_fail("AST_IRQ_MASK_MATCH", "IRQ output does not match (INT_STAT & INT_EN)");

            // 19. AST_CMD_SELF_CLEAR
            if (prev_cmd_any_q && (cmd_tx_clr || cmd_rx_clr || cmd_soft_rst))
                report_sva_fail("AST_CMD_SELF_CLEAR", "CMD pulse remained high > 1 cycle");

            // 20. AST_W1C_CLEARS (catches BUG_3)
            if (prev_w1c_valid_q && ((int_stat & prev_w1c_clr_q) != 6'h0))
                report_sva_fail("AST_W1C_CLEARS", "W1C write to INT_STAT failed to clear bits");

            // Update history flops
            prev_setup_q      <= psel && !penable;
            prev_wait_q       <= psel && penable && !pready;
            prev_data_setup_q <= psel && !penable && (paddr == 8'h14 || paddr == 8'h18);
            prev_data_wait_q  <= prev_data_setup_q;
            prev_csr_setup_q  <= psel && !penable && (paddr != 8'h14 && paddr != 8'h18);
            prev_pwrite_q     <= pwrite;
            prev_paddr_q      <= paddr;
            prev_pwdata_q     <= pwdata;
            prev_spi_busy_q   <= spi_busy;
            prev_cs_n_q       <= cs_n;
            prev_sclk_q       <= sclk;
            prev_mosi_q       <= mosi;
            prev_cmd_any_q    <= (cmd_tx_clr || cmd_rx_clr || cmd_soft_rst);
            prev_w1c_valid_q  <= psel && penable && pready && pwrite && (paddr == 8'h10);
            prev_w1c_clr_q    <= pwdata[5:0] & ~hw_irq_set;
            prev_valid_q      <= 1'b1;
        end
    end
`endif

endmodule : apb_spi_sva
