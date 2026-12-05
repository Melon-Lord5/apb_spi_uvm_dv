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
