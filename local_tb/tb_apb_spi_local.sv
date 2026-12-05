`timescale 1ns/1ps
// =============================================================================
// Module: tb_apb_spi_local
// Description: Self-checking SystemVerilog testbench for apb_spi_master
//              executable locally in Verilator 5.032 (--binary --timing --assert).
//              Tests T01..T11 + 20 live SVA assertions + golden reference model.
// =============================================================================
module tb_apb_spi_local;
    import apb_spi_pkg::*;

    localparam int unsigned FIFO_DEPTH = 16;
    localparam int unsigned NUM_CS     = 4;
    localparam int unsigned ADDR_WIDTH = 8;

    // -------------------------------------------------------------------------
    // Signals
    // -------------------------------------------------------------------------
    logic                  pclk;
    logic                  presetn;
    logic                  psel;
    logic                  penable;
    logic                  pwrite;
    logic [ADDR_WIDTH-1:0] paddr;
    logic [31:0]           pwdata;
    logic [31:0]           prdata;
    logic                  pready;
    logic                  pslverr;

    logic                  sclk;
    logic                  mosi;
    logic                  miso;
    logic [NUM_CS-1:0]     cs_n;
    logic                  irq;

    longint unsigned       sva_eval_cnt;
    longint unsigned       sva_err_cnt;

    int unsigned           tests_passed = 0;
    int unsigned           tests_failed = 0;
    int unsigned           sb_matches   = 0;
    int unsigned           sb_mismatches = 0;

    // Coverage-tracking bins for local sanity visibility
    bit cov_mode [4];
    bit cov_fsize[4];
    bit cov_lsb  [2];
    bit cov_cs   [4];
    bit cov_lb   [2];

    // -------------------------------------------------------------------------
    // Clock Generation (100 MHz)
    // -------------------------------------------------------------------------
    initial pclk = 1'b0;
    always #5 pclk = ~pclk;

    // -------------------------------------------------------------------------
    // DUT Instance
    // -------------------------------------------------------------------------
    apb_spi_master #(
        .FIFO_DEPTH (FIFO_DEPTH),
        .NUM_CS     (NUM_CS),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) dut (
        .pclk    (pclk),
        .presetn (presetn),
        .psel    (psel),
        .penable (penable),
        .pwrite  (pwrite),
        .paddr   (paddr),
        .pwdata  (pwdata),
        .prdata  (prdata),
        .pready  (pready),
        .pslverr (pslverr),
        .sclk    (sclk),
        .mosi    (mosi),
        .miso    (miso),
        .cs_n    (cs_n),
        .irq     (irq)
    );

    // -------------------------------------------------------------------------
    // SVA Checker Instance (connected to DUT ports + internal signals)
    // -------------------------------------------------------------------------
    apb_spi_sva #(
        .FIFO_DEPTH (FIFO_DEPTH),
        .NUM_CS     (NUM_CS),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) u_sva (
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
        .spi_busy       (dut.spi_busy),
        .cpol           (dut.ctrl_q[1]),
        .cpha           (dut.ctrl_q[2]),
        .auto_cs        (dut.ctrl_q[5]),
        .tx_count       (dut.tx_count),
        .rx_count       (dut.rx_count),
        .tx_empty       (dut.tx_empty),
        .tx_full_eff    (dut.tx_full_effective),
        .rx_empty       (dut.rx_empty),
        .rx_full        (dut.rx_full),
        .int_en         (dut.int_en_q),
        .int_stat       (dut.int_stat_q),
        .cmd_tx_clr     (dut.cmd_tx_clr_q),
        .cmd_rx_clr     (dut.cmd_rx_clr_q),
        .cmd_soft_rst   (dut.cmd_soft_rst_q),
        .hw_irq_set     ({dut.xfer_done_pulse,
                          (dut.apb_fire && dut.rx_udf_access),
`ifdef BUG_8
                          1'b0,
`else
                          dut.rx_ovf_pulse,
`endif
                          (dut.apb_fire && dut.tx_ovf_access),
                          dut.rx_became_full,
                          dut.tx_became_empty}),
        .sva_eval_cnt_o (sva_eval_cnt),
        .sva_err_cnt_o  (sva_err_cnt)
    );

    // -------------------------------------------------------------------------
    // Reactive SPI Slave BFM
    // -------------------------------------------------------------------------
    spi_slave_bfm u_bfm (
        .rst_n (presetn),
        .sclk  (sclk),
        .mosi  (mosi),
        .miso  (miso),
        .cs_n  (cs_n)
    );

    // -------------------------------------------------------------------------
    // Helper Tasks & Functions
    // -------------------------------------------------------------------------
    function automatic logic [31:0] frame_mask(input logic [1:0] fsize);
        case (fsize)
            2'b00:   return 32'h0000_00FF;
            2'b01:   return 32'h0000_FFFF;
            2'b10:   return 32'hFFFF_FFFF;
            default: return 32'h0000_00FF;
        endcase
    endfunction

    function automatic int unsigned frame_nbits(input logic [1:0] fsize);
        case (fsize)
            2'b00:   return 8;
            2'b01:   return 16;
            2'b10:   return 32;
            default: return 8;
        endcase
    endfunction

    task automatic check_eq(
        input string       tag,
        input logic [31:0] actual,
        input logic [31:0] expected
    );
        if (actual !== expected) begin
            sb_mismatches++;
            $display("[CHECK FAIL][%s] @%0t: got=0x%08X exp=0x%08X", tag, $time, actual, expected);
        end else begin
            sb_matches++;
        end
    endtask

    task automatic apply_hw_reset(input int cycles = 5);
        presetn = 1'b0;
        psel    = 1'b0;
        penable = 1'b0;
        pwrite  = 1'b0;
        paddr   = 8'h00;
        pwdata  = 32'h0;
        repeat (cycles) @(posedge pclk);
        #1;
        presetn = 1'b1;
        @(posedge pclk);
    endtask

    task automatic apb_xfer(
        input  logic        wr,
        input  logic [7:0]  addr,
        input  logic [31:0] wdata,
        output logic [31:0] rdata,
        output logic        err,
        output int unsigned wait_cycles
    );
        // SETUP phase
        @(negedge pclk);
        psel    = 1'b1;
        penable = 1'b0;
        pwrite  = wr;
        paddr   = addr;
        pwdata  = wdata;

        @(posedge pclk);
        if (pslverr) begin
            sb_mismatches++;
            $display("[APB FAIL] @%0t: PSLVERR asserted during SETUP phase (addr=0x%02X)", $time, addr);
        end

        // ACCESS phase
        @(negedge pclk);
        penable     = 1'b1;
        wait_cycles = 0;

        while (1) begin
            @(posedge pclk);
            if (pready) begin
                rdata = prdata;
                err   = pslverr;
                break;
            end
            wait_cycles++;
            if (wait_cycles > 10) begin
                sb_mismatches++;
                $display("[APB FAIL] @%0t: PREADY timeout on addr=0x%02X", $time, addr);
                rdata = 32'h0;
                err   = 1'b1;
                break;
            end
        end

        // Return to IDLE
        @(negedge pclk);
        psel    = 1'b0;
        penable = 1'b0;
        pwrite  = 1'b0;
        paddr   = 8'h00;
        pwdata  = 32'h0;
    endtask

    task automatic apb_write_ok(input logic [7:0] addr, input logic [31:0] wdata);
        logic [31:0] rd_unused;
        logic        err;
        int unsigned ws;
        apb_xfer(1'b1, addr, wdata, rd_unused, err, ws);
        if (err) begin
            sb_mismatches++;
            $display("[APB FAIL] @%0t: Unexpected PSLVERR on write addr=0x%02X data=0x%08X", $time, addr, wdata);
        end
    endtask

    task automatic apb_read_ok(input logic [7:0] addr, output logic [31:0] rdata);
        logic        err;
        int unsigned ws;
        apb_xfer(1'b0, addr, 32'h0, rdata, err, ws);
        if (err) begin
            sb_mismatches++;
            $display("[APB FAIL] @%0t: Unexpected PSLVERR on read addr=0x%02X", $time, addr);
        end
    endtask

    task automatic wait_spi_idle(input int max_cycles = 2000);
        logic [31:0] st;
        int cyc = 0;
        while (cyc < max_cycles) begin
            apb_read_ok(ADDR_STATUS, st);
            if (st[0] == 1'b0 && st[1] == 1'b1) return; // !BUSY && TX_EMPTY
            cyc++;
        end
        sb_mismatches++;
        $display("[TIMEOUT FAIL] @%0t: SPI did not go idle within %0d polls", $time, max_cycles);
    endtask

    task automatic record_test_result(
        input string       name,
        input int unsigned err_before,
        input longint unsigned sva_before,
        input int unsigned bfm_before
    );
        if (sb_mismatches == err_before &&
            sva_err_cnt == sva_before &&
            u_bfm.premature_cs_errs == bfm_before) begin
            tests_passed++;
            $display("[PASS] %s (sb_matches=%0d, sva_eval=%0d)", name, sb_matches, sva_eval_cnt);
        end else begin
            tests_failed++;
            $display("[FAIL] %s (new_sb_err=%0d, new_sva_err=%0d, new_bfm_cs_err=%0d)",
                     name,
                     sb_mismatches - err_before,
                     sva_err_cnt - sva_before,
                     u_bfm.premature_cs_errs - bfm_before);
        end
    endtask

    // -------------------------------------------------------------------------
    // Test Cases T01 .. T11
    // -------------------------------------------------------------------------
    task automatic run_T01_reset_values();
        int unsigned     err0 = sb_mismatches;
        longint unsigned sva0 = sva_err_cnt;
        int unsigned     bfm0 = u_bfm.premature_cs_errs;
        logic [31:0] rd;
        apply_hw_reset(5);
        apb_read_ok(ADDR_CTRL,        rd); check_eq("T01_CTRL",        rd, RST_CTRL);
        apb_read_ok(ADDR_CLK_DIV,     rd); check_eq("T01_CLK_DIV",     rd, RST_CLK_DIV);
        apb_read_ok(ADDR_STATUS,      rd); check_eq("T01_STATUS",      rd, 32'h0000_000A);
        apb_read_ok(ADDR_INT_EN,      rd); check_eq("T01_INT_EN",      rd, RST_INT_EN);
        apb_read_ok(ADDR_INT_STAT,    rd); check_eq("T01_INT_STAT",    rd, RST_INT_STAT);
        apb_read_ok(ADDR_TX_DATA,     rd); check_eq("T01_TX_DATA",     rd, 32'h0);
        apb_read_ok(ADDR_IP_ID,       rd); check_eq("T01_IP_ID",       rd, RST_IP_ID);
        apb_read_ok(ADDR_FIFO_THRESH, rd); check_eq("T01_FIFO_THRESH", rd, RST_FIFO_THRESH);
        apb_read_ok(ADDR_CMD,         rd); check_eq("T01_CMD",         rd, 32'h0);
        check_eq("T01_CS_N", {28'h0, cs_n}, 32'h0000_000F);
        check_eq("T01_SCLK", {31'h0, sclk}, 32'h0);
        check_eq("T01_IRQ",  {31'h0, irq},  32'h0);
        record_test_result("T01_reset_values", err0, sva0, bfm0);
    endtask

    task automatic run_T02_csr_bit_bash();
        int unsigned     err0 = sb_mismatches;
        longint unsigned sva0 = sva_err_cnt;
        int unsigned     bfm0 = u_bfm.premature_cs_errs;
        logic [31:0] rd;
        logic        err;
        int unsigned ws;
        logic [31:0] patterns [4] = '{32'hFFFF_FFFF, 32'h5555_5555, 32'hAAAA_AAAA, 32'h0000_0000};

        foreach (patterns[i]) begin
            // CTRL: active bits [9:0] (keep ENABLE=0 during bit bash)
            apb_write_ok(ADDR_CTRL, patterns[i] & 32'hFFFF_FFFE);
            apb_read_ok(ADDR_CTRL, rd);
            check_eq("T02_CTRL_RW", rd, (patterns[i] & 32'h0000_03FE));

            // CLK_DIV: active bits [15:0]
            apb_write_ok(ADDR_CLK_DIV, patterns[i]);
            apb_read_ok(ADDR_CLK_DIV, rd);
            check_eq("T02_CLK_DIV_RW", rd, (patterns[i] & 32'h0000_FFFF));

            // INT_EN: active bits [5:0]
            apb_write_ok(ADDR_INT_EN, patterns[i]);
            apb_read_ok(ADDR_INT_EN, rd);
            check_eq("T02_INT_EN_RW", rd, (patterns[i] & 32'h0000_003F));

            // FIFO_THRESH: bits [11:8] and [3:0]
            apb_write_ok(ADDR_FIFO_THRESH, patterns[i]);
            apb_read_ok(ADDR_FIFO_THRESH, rd);
            check_eq("T02_THRESH_RW", rd, (patterns[i] & 32'h0000_0F0F));
        end

        // Write RO IP_ID -> must return PSLVERR and remain unchanged
        apb_xfer(1'b1, ADDR_IP_ID, 32'hDEAD_BEEF, rd, err, ws);
        check_eq("T02_IP_ID_RO_ERR", {31'h0, err}, 32'h1);
        apb_read_ok(ADDR_IP_ID, rd);
        check_eq("T02_IP_ID_RO_VAL", rd, RST_IP_ID);

        // Restore defaults via SOFT_RST
        apb_write_ok(ADDR_CMD, 32'h0000_0004);
        @(posedge pclk);
        record_test_result("T02_csr_bit_bash", err0, sva0, bfm0);
    endtask

    task automatic run_single_spi_xfer(
        input logic        cpol_v,
        input logic        cpha_v,
        input logic        lsb_v,
        input logic        lb_v,
        input logic [1:0]  cs_v,
        input logic [1:0]  fsize_v,
        input logic [15:0] div_v,
        input logic [31:0] tx_word,
        input logic [31:0] slave_tx_word
    );
        logic [31:0] ctrl_val;
        logic [31:0] rx_word;
        logic [31:0] mask;
        logic [31:0] exp_master_rx;
        logic [31:0] exp_slave_rx;
        logic [31:0] bfm_got;

        mask = frame_mask(fsize_v);
        cov_mode[{cpol_v, cpha_v}] = 1'b1;
        cov_fsize[fsize_v]         = 1'b1;
        cov_lsb[lsb_v]             = 1'b1;
        cov_cs[cs_v]               = 1'b1;
        cov_lb[lb_v]               = 1'b1;

        u_bfm.clear_queues();
        u_bfm.cfg_cpol       = cpol_v;
        u_bfm.cfg_cpha       = cpha_v;
        u_bfm.cfg_lsb_first  = lsb_v;
        u_bfm.cfg_frame_bits = frame_nbits(fsize_v);
        u_bfm.cfg_cs_sel     = cs_v;
        u_bfm.cfg_check_len  = 1'b1;
        u_bfm.push_tx_word(slave_tx_word & mask);

        apb_write_ok(ADDR_CLK_DIV, {16'h0, div_v});
        ctrl_val = {22'h0, fsize_v, cs_v, 1'b1 /*AUTO_CS*/, lb_v, lsb_v, cpha_v, cpol_v, 1'b1 /*ENABLE*/};
        apb_write_ok(ADDR_CTRL, ctrl_val);
        apb_write_ok(ADDR_TX_DATA, tx_word);

        wait_spi_idle(3000);

        apb_read_ok(ADDR_RX_DATA, rx_word);
        exp_master_rx = (lb_v ? tx_word : slave_tx_word) & mask;
        check_eq($sformatf("SPI_MRX_m%0d%0d_f%0d_l%0d_lb%0d", cpol_v, cpha_v, fsize_v, lsb_v, lb_v),
                 rx_word, exp_master_rx);

        if (u_bfm.rx_queue.size() != 1) begin
            sb_mismatches++;
            $display("[BFM FAIL] Expected 1 captured frame, got %0d", u_bfm.rx_queue.size());
        end else begin
            bfm_got      = u_bfm.rx_queue.pop_front();
            exp_slave_rx = tx_word & mask;
            check_eq($sformatf("SPI_SRX_m%0d%0d_f%0d_l%0d", cpol_v, cpha_v, fsize_v, lsb_v),
                     bfm_got & mask, exp_slave_rx);
        end
    endtask

    task automatic run_T03_spi_modes();
        int unsigned     err0 = sb_mismatches;
        longint unsigned sva0 = sva_err_cnt;
        int unsigned     bfm0 = u_bfm.premature_cs_errs;
        for (int m = 0; m < 4; m++) begin
            logic cpol_v = m[1];
            logic cpha_v = m[0];
            run_single_spi_xfer(cpol_v, cpha_v, 1'b0, 1'b0, 2'd0, 2'b00, 16'd2,
                                32'h0000_00A5 + m, 32'h0000_005A - m);
            run_single_spi_xfer(cpol_v, cpha_v, 1'b0, 1'b0, 2'd1, 2'b01, 16'd1,
                                32'h0000_BEEF ^ m, 32'h0000_CAFE ^ m);
        end
        record_test_result("T03_spi_modes_all4", err0, sva0, bfm0);
    endtask

    task automatic run_T04_widths_and_bitorder();
        int unsigned     err0 = sb_mismatches;
        longint unsigned sva0 = sva_err_cnt;
        int unsigned     bfm0 = u_bfm.premature_cs_errs;
        logic [1:0] fizes [4] = '{2'b00, 2'b01, 2'b10, 2'b11};
        foreach (fizes[i]) begin
            // MSB-first
            run_single_spi_xfer(1'b0, 1'b0, 1'b0, 1'b0, 2'd0, fizes[i], 16'd1,
                                32'h81C3_5A7E, 32'hD492_6B13);
            // LSB-first (asymmetric bytes so reversal is always detected)
            run_single_spi_xfer(1'b1, 1'b1, 1'b1, 1'b0, 2'd2, fizes[i], 16'd1,
                                32'hA371_4E29, 32'h9C52_8B14);
        end
        record_test_result("T04_widths_and_bitorder", err0, sva0, bfm0);
    endtask

    task automatic run_T05_loopback_and_cs_sel();
        int unsigned     err0 = sb_mismatches;
        longint unsigned sva0 = sva_err_cnt;
        int unsigned     bfm0 = u_bfm.premature_cs_errs;
        // Loopback across all frame sizes and LSB/MSB
        run_single_spi_xfer(1'b0, 1'b0, 1'b0, 1'b1, 2'd0, 2'b00, 16'd1, 32'h0000_00D7, 32'h0);
        run_single_spi_xfer(1'b0, 1'b1, 1'b1, 1'b1, 2'd1, 2'b01, 16'd1, 32'h0000_9A3C, 32'h0);
        run_single_spi_xfer(1'b1, 1'b0, 1'b0, 1'b1, 2'd2, 2'b10, 16'd1, 32'hCAFE_BABE, 32'h0);
        run_single_spi_xfer(1'b1, 1'b1, 1'b1, 1'b1, 2'd3, 2'b10, 16'd2, 32'h1234_5678, 32'h0);

        // Multi-CS check (CS 0..3)
        for (int cs = 0; cs < 4; cs++) begin
            run_single_spi_xfer(1'b0, 1'b0, 1'b0, 1'b0, cs[1:0], 2'b00, 16'd1,
                                32'h0000_0030 + cs, 32'h0000_00C0 + cs);
        end

        // AUTO_CS=0 manual hold check (disable BFM length check since no SCLK is toggled)
        u_bfm.cfg_check_len = 1'b0;
        apb_write_ok(ADDR_CTRL, 32'h0000_00C1); // ENABLE=1, AUTO_CS=0, CS_SEL=3
        repeat (2) @(posedge pclk);
        #1;
        check_eq("T05_MANUAL_CS_LOW", {28'h0, cs_n}, 32'h0000_0007);
        apb_write_ok(ADDR_CTRL, 32'h0000_0020); // ENABLE=0, AUTO_CS=1
        repeat (2) @(posedge pclk);
        #1;
        check_eq("T05_AUTO_CS_HIGH", {28'h0, cs_n}, 32'h0000_000F);
        u_bfm.cfg_check_len = 1'b1;

        record_test_result("T05_loopback_and_cs_sel", err0, sva0, bfm0);
    endtask

    task automatic run_T06_fifo_boundaries();
        int unsigned     err0 = sb_mismatches;
        longint unsigned sva0 = sva_err_cnt;
        int unsigned     bfm0 = u_bfm.premature_cs_errs;
        logic [31:0] rd;
        logic        err;
        int unsigned ws;

        // Soft reset to start clean
        apb_write_ok(ADDR_CMD, 32'h0000_0004);
        @(posedge pclk);

        // Keep ENABLE=0 so TX FIFO stays full
        apb_write_ok(ADDR_CTRL, 32'h0000_0030); // LOOPBACK=1, AUTO_CS=1, ENABLE=0

        // Push exactly 16 words; verify TX_FULL=0 for first 15, TX_FULL=1 on 16th
        for (int i = 0; i < 16; i++) begin
            apb_xfer(1'b1, ADDR_TX_DATA, 32'h0000_00A0 + i, rd, err, ws);
            check_eq($sformatf("T06_PUSH_OK_%0d", i), {31'h0, err}, 32'h0);
            check_eq($sformatf("T06_DATA_WS_%0d", i), ws, 32'd1);
            apb_read_ok(ADDR_STATUS, rd);
            check_eq($sformatf("T06_TX_LVL_%0d", i), {27'h0, rd[12:8]}, 32'(i + 1));
            check_eq($sformatf("T06_TX_FULL_%0d", i), {31'h0, rd[2]}, (i == 15) ? 32'h1 : 32'h0);
        end

        // 17th push must return PSLVERR=1 and set TX_OVF_IS
        apb_xfer(1'b1, ADDR_TX_DATA, 32'h0000_00FF, rd, err, ws);
        check_eq("T06_TX_OVF_ERR", {31'h0, err}, 32'h1);
        apb_read_ok(ADDR_INT_STAT, rd);
        check_eq("T06_TX_OVF_IS", {31'h0, rd[IRQ_TX_OVF_BIT]}, 32'h1);

        // Read RX_DATA while empty -> PSLVERR=1 and RX_UDF_IS=1
        apb_xfer(1'b0, ADDR_RX_DATA, 32'h0, rd, err, ws);
        check_eq("T06_RX_UDF_ERR", {31'h0, err}, 32'h1);
        check_eq("T06_RX_UDF_VAL", rd, 32'h0);
        apb_read_ok(ADDR_INT_STAT, rd);
        check_eq("T06_RX_UDF_IS", {31'h0, rd[IRQ_RX_UDF_BIT]}, 32'h1);

        // Enable SPI and drain all 16 loopback frames
        apb_write_ok(ADDR_CLK_DIV, 32'd1);
        apb_write_ok(ADDR_CTRL, 32'h0000_0031); // ENABLE=1, LOOPBACK=1, AUTO_CS=1
        wait_spi_idle(5000);

        for (int i = 0; i < 16; i++) begin
            apb_read_ok(ADDR_RX_DATA, rd);
            check_eq($sformatf("T06_DRAIN_%0d", i), rd, 32'h0000_00A0 + i);
        end

        // Clear sticky flags
        apb_write_ok(ADDR_INT_STAT, 32'h0000_003F);
        record_test_result("T06_fifo_boundaries", err0, sva0, bfm0);
    endtask

    task automatic run_T07_rx_overflow();
        int unsigned     err0 = sb_mismatches;
        longint unsigned sva0 = sva_err_cnt;
        int unsigned     bfm0 = u_bfm.premature_cs_errs;
        logic [31:0] rd;

        apb_write_ok(ADDR_CMD, 32'h0000_0004);
        @(posedge pclk);
        apb_write_ok(ADDR_CLK_DIV, 32'd1);
        apb_write_ok(ADDR_CTRL, 32'h0000_0030); // LOOPBACK=1, AUTO_CS=1, ENABLE=0

        // Push 16 words, start transfer, then push 17th while draining
        for (int i = 0; i < 16; i++) begin
            apb_write_ok(ADDR_TX_DATA, 32'h0000_0010 + i);
        end
        apb_write_ok(ADDR_CTRL, 32'h0000_0031); // ENABLE=1
        // Wait briefly until TX FIFO has room for 1 more, then push 17th
        repeat (40) @(posedge pclk);
        apb_write_ok(ADDR_TX_DATA, 32'h0000_00EE);

        wait_spi_idle(6000);

        apb_read_ok(ADDR_STATUS, rd);
        check_eq("T07_RX_FULL", {31'h0, rd[4]}, 32'h1);
        check_eq("T07_RX_LVL",  {27'h0, rd[20:16]}, 32'd16);

        apb_read_ok(ADDR_INT_STAT, rd);
        check_eq("T07_RX_FULL_IS", {31'h0, rd[IRQ_RX_FULL_BIT]}, 32'h1);
        check_eq("T07_RX_OVF_IS",  {31'h0, rd[IRQ_RX_OVF_BIT]},  32'h1);

        // Verify original 16 words are intact (17th was dropped)
        for (int i = 0; i < 16; i++) begin
            apb_read_ok(ADDR_RX_DATA, rd);
            check_eq($sformatf("T07_RX_KEEP_%0d", i), rd, 32'h0000_0010 + i);
        end

        apb_write_ok(ADDR_INT_STAT, 32'h0000_003F);
        record_test_result("T07_rx_overflow", err0, sva0, bfm0);
    endtask

    task automatic run_T08_irq_and_w1c();
        int unsigned     err0 = sb_mismatches;
        longint unsigned sva0 = sva_err_cnt;
        int unsigned     bfm0 = u_bfm.premature_cs_errs;
        logic [31:0] rd;

        apb_write_ok(ADDR_CMD, 32'h0000_0004);
        @(posedge pclk);
        apb_write_ok(ADDR_CLK_DIV, 32'd1);
        apb_write_ok(ADDR_INT_EN, 32'h0000_0000); // All IRQs masked
        apb_write_ok(ADDR_CTRL, 32'h0000_0031);   // Loopback, 8b, ENABLE=1
        apb_write_ok(ADDR_TX_DATA, 32'h0000_0055);
        wait_spi_idle(2000);

        // XFER_DONE_IS & TX_EMPTY_IS must be set, but irq must remain 0 while masked
        apb_read_ok(ADDR_INT_STAT, rd);
        check_eq("T08_XFER_DONE_SET", {31'h0, rd[IRQ_XFER_DONE_BIT]}, 32'h1);
        check_eq("T08_TX_EMPTY_SET",  {31'h0, rd[IRQ_TX_EMPTY_BIT]},  32'h1);
        check_eq("T08_IRQ_MASKED_0",  {31'h0, irq}, 32'h0);

        // Unmask XFER_DONE_IE -> irq must assert
        apb_write_ok(ADDR_INT_EN, (32'h1 << IRQ_XFER_DONE_BIT));
        #1;
        check_eq("T08_IRQ_UNMASKED_1", {31'h0, irq}, 32'h1);

        // Writing 0 to INT_STAT must NOT clear sticky bits
        apb_write_ok(ADDR_INT_STAT, 32'h0000_0000);
        apb_read_ok(ADDR_INT_STAT, rd);
        check_eq("T08_W0_NO_CLR", {31'h0, rd[IRQ_XFER_DONE_BIT]}, 32'h1);

        // W1C on XFER_DONE_IS -> must clear bit 5 and deassert irq
        apb_write_ok(ADDR_INT_STAT, (32'h1 << IRQ_XFER_DONE_BIT));
        apb_read_ok(ADDR_INT_STAT, rd);
        check_eq("T08_W1C_CLEARED", {31'h0, rd[IRQ_XFER_DONE_BIT]}, 32'h0);
        check_eq("T08_IRQ_CLEARED", {31'h0, irq}, 32'h0);

        // Drain RX FIFO and clear remaining status
        apb_read_ok(ADDR_RX_DATA, rd);
        apb_write_ok(ADDR_INT_STAT, 32'h0000_003F);
        record_test_result("T08_irq_and_w1c", err0, sva0, bfm0);
    endtask

    task automatic run_T09_apb_errors_and_waitstates();
        int unsigned     err0 = sb_mismatches;
        longint unsigned sva0 = sva_err_cnt;
        int unsigned     bfm0 = u_bfm.premature_cs_errs;
        logic [31:0] rd;
        logic        err;
        int unsigned ws;

        // Unmapped address 0x28 and 0xFC
        apb_xfer(1'b1, 8'h28, 32'h1234_5678, rd, err, ws);
        check_eq("T09_UNMAP_WR_28", {31'h0, err}, 32'h1);
        apb_xfer(1'b0, 8'hFC, 32'h0, rd, err, ws);
        check_eq("T09_UNMAP_RD_FC", {31'h0, err}, 32'h1);

        // Unaligned address 0x02
        apb_xfer(1'b0, 8'h02, 32'h0, rd, err, ws);
        check_eq("T09_UNALIGN_RD_02", {31'h0, err}, 32'h1);

        // Write to RO registers: STATUS (0x08), RX_DATA (0x18), IP_ID (0x1C)
        apb_xfer(1'b1, ADDR_STATUS,  32'hFFFF_FFFF, rd, err, ws);
        check_eq("T09_WR_STATUS_ERR", {31'h0, err}, 32'h1);
        check_eq("T09_STATUS_WS", ws, 32'd0);

        apb_xfer(1'b1, ADDR_RX_DATA, 32'hFFFF_FFFF, rd, err, ws);
        check_eq("T09_WR_RXDATA_ERR", {31'h0, err}, 32'h1);
        check_eq("T09_RXDATA_WS", ws, 32'd1);

        apb_xfer(1'b1, ADDR_IP_ID,   32'h0000_0000, rd, err, ws);
        check_eq("T09_WR_IPID_ERR", {31'h0, err}, 32'h1);
        check_eq("T09_IPID_WS", ws, 32'd0);

        record_test_result("T09_apb_errors_and_waitstates", err0, sva0, bfm0);
    endtask

    task automatic run_T10_reset_and_soft_reset();
        int unsigned     err0 = sb_mismatches;
        longint unsigned sva0 = sva_err_cnt;
        int unsigned     bfm0 = u_bfm.premature_cs_errs;
        logic [31:0] rd;

        // 1. Mid-transfer SOFT_RST via CMD[2]
        apb_write_ok(ADDR_CLK_DIV, 32'd4);
        apb_write_ok(ADDR_CTRL, 32'h0000_0231); // 32b, loopback, enable
        apb_write_ok(ADDR_TX_DATA, 32'hDEAD_BEEF);
        repeat (20) @(posedge pclk);
        apb_write_ok(ADDR_CMD, 32'h0000_0004); // SOFT_RST mid-transfer
        repeat (2) @(posedge pclk);
        apb_read_ok(ADDR_CLK_DIV, rd); check_eq("T10_SRST_CLKDIV", rd, RST_CLK_DIV);
        apb_read_ok(ADDR_STATUS,  rd); check_eq("T10_SRST_STATUS", rd, 32'h0000_000A);
        check_eq("T10_SRST_CSN", {28'h0, cs_n}, 32'h0000_000F);

        // 2. Mid-transfer async hardware reset (presetn=0 on the fly)
        apb_write_ok(ADDR_CLK_DIV, 32'd4);
        apb_write_ok(ADDR_CTRL, 32'h0000_0231);
        apb_write_ok(ADDR_TX_DATA, 32'hCAFE_1234);
        repeat (25) @(posedge pclk);
        apply_hw_reset(4);

        apb_read_ok(ADDR_CTRL, rd); check_eq("T10_HRST_CTRL", rd, RST_CTRL);
        apb_read_ok(ADDR_STATUS, rd); check_eq("T10_HRST_STATUS", rd, 32'h0000_000A);

        // 3. Post-reset clean functional transfer
        run_single_spi_xfer(1'b0, 1'b0, 1'b0, 1'b0, 2'd0, 2'b01, 16'd1,
                            32'h0000_4321, 32'h0000_8765);

        record_test_result("T10_reset_and_soft_reset", err0, sva0, bfm0);
    endtask

    task automatic run_T11_random_stress();
        int unsigned     err0 = sb_mismatches;
        longint unsigned sva0 = sva_err_cnt;
        int unsigned     bfm0 = u_bfm.premature_cs_errs;
        int unsigned seed = 32'h2026_1205;
        logic [15:0] div_choices [5] = '{16'd0, 16'd1, 16'd2, 16'd3, 16'd5};

        for (int iter = 0; iter < 120; iter++) begin
            logic [31:0] r0      = $urandom(seed);
            logic [31:0] r1      = $urandom(seed);
            logic [31:0] r2      = $urandom(seed);
            logic [31:0] r3      = $urandom(seed);
            logic [31:0] r4      = $urandom(seed);
            logic [31:0] r5      = $urandom(seed);
            logic [31:0] r6      = $urandom(seed);
            logic        cpol_v  = r0[0];
            logic        cpha_v  = r1[0];
            logic        lsb_v   = r2[0];
            logic        lb_v    = ((r3 % 32'd4) == 32'd0);
            logic [1:0]  cs_v    = 2'(r4 % 32'd4);
            logic [1:0]  fsize_v = 2'(r5 % 32'd4);
            logic [15:0] div_v   = div_choices[r6 % 32'd5];
            logic [31:0] tx_w    = $urandom(seed);
            logic [31:0] slv_w   = $urandom(seed);

            run_single_spi_xfer(cpol_v, cpha_v, lsb_v, lb_v, cs_v, fsize_v, div_v, tx_w, slv_w);
        end
        record_test_result("T11_random_stress_120x", err0, sva0, bfm0);
    endtask

    // -------------------------------------------------------------------------
    // Main Runner
    // -------------------------------------------------------------------------
    initial begin
        $display("======================================================================");
        $display(" APB3-to-SPI Master Local Verification Suite (Verilator + SVA)");
        $display("======================================================================");

        run_T01_reset_values();
        run_T02_csr_bit_bash();
        run_T03_spi_modes();
        run_T04_widths_and_bitorder();
        run_T05_loopback_and_cs_sel();
        run_T06_fifo_boundaries();
        run_T07_rx_overflow();
        run_T08_irq_and_w1c();
        run_T09_apb_errors_and_waitstates();
        run_T10_reset_and_soft_reset();
        run_T11_random_stress();

        $display("----------------------------------------------------------------------");
        $display(" SUMMARY: Tests Passed=%0d, Tests Failed=%0d", tests_passed, tests_failed);
        $display("          Scoreboard Matches=%0d, Mismatches=%0d", sb_matches, sb_mismatches);
        $display("          SVA Evaluations=%0d, SVA Errors=%0d", sva_eval_cnt, sva_err_cnt);
        $display("          BFM Premature CS Errors=%0d", u_bfm.premature_cs_errs);
        $display("          Local Bins: modes=%0b%0b%0b%0b fsize=%0b%0b%0b%0b lsb=%0b%0b cs=%0b%0b%0b%0b lb=%0b%0b",
                 cov_mode[0], cov_mode[1], cov_mode[2], cov_mode[3],
                 cov_fsize[0], cov_fsize[1], cov_fsize[2], cov_fsize[3],
                 cov_lsb[0], cov_lsb[1],
                 cov_cs[0], cov_cs[1], cov_cs[2], cov_cs[3],
                 cov_lb[0], cov_lb[1]);
        $display("======================================================================");

        if (tests_failed != 0 || sb_mismatches != 0 || sva_err_cnt != 0 || u_bfm.premature_cs_errs != 0) begin
            $fatal(1, "REGRESSION FAILED");
        end
        $display("ALL LOCAL TESTS PASSED!");
        $finish;
    end

endmodule : tb_apb_spi_local
