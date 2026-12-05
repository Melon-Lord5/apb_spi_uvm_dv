// =============================================================================
// File: apb_spi_bind.sv
// Description: Binds apb_spi_sva into every instance of apb_spi_master without
//              modifying RTL ports. Used in Questa/VCS/Xcelium/Riviera-PRO.
// =============================================================================
bind apb_spi_master apb_spi_sva #(
    .FIFO_DEPTH (FIFO_DEPTH),
    .NUM_CS     (NUM_CS),
    .ADDR_WIDTH (ADDR_WIDTH)
) u_apb_spi_sva (
    .pclk           (pclk),
    .presetn        (presetn),
    .psel           (psel),
    .penable        (penable),
    .pwrite         (pwrite),
    .paddr          (paddr),
    .pwdata         (pwdata),
    .pready         (pready),
    .pslverr        (pslverr),
    .sclk           (sclk),
    .mosi           (mosi),
    .cs_n           (cs_n),
    .irq            (irq),
    .spi_busy       (spi_busy),
    .cpol           (ctrl_q[1]),
    .cpha           (ctrl_q[2]),
    .auto_cs        (ctrl_q[5]),
    .tx_count       (tx_count),
    .rx_count       (rx_count),
    .tx_empty       (tx_empty),
    .tx_full_eff    (tx_full_effective),
    .rx_empty       (rx_empty),
    .rx_full        (rx_full),
    .int_en         (int_en_q),
    .int_stat       (int_stat_q),
    .cmd_tx_clr     (cmd_tx_clr_q),
    .cmd_rx_clr     (cmd_rx_clr_q),
    .cmd_soft_rst   (cmd_soft_rst_q),
    .hw_irq_set     ({xfer_done_pulse,
                      (apb_fire && rx_udf_access),
`ifdef BUG_8
                      1'b0,
`else
                      rx_ovf_pulse,
`endif
                      (apb_fire && tx_ovf_access),
                      rx_became_full,
                      tx_became_empty}),
    .sva_eval_cnt_o (),
    .sva_err_cnt_o  ()
);
