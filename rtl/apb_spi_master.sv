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
    `include "apb_spi_defs.svh"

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
