`timescale 1ns/1ps
// =============================================================================
// Module: tb_uvm_top
// Description: Top-level UVM 1.2 testbench harness connecting DUT, APB/SPI
//              interfaces, SystemVerilog bind SVA checker, uvm_config_db, and
//              run_test() entry point.
// =============================================================================
module tb_uvm_top;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import apb_spi_pkg::*;
    import apb_spi_agents_pkg::*;
    import apb_spi_reg_pkg::*;
    import apb_spi_tb_pkg::*;

    // 100 MHz APB/System Clock
    logic pclk;
    logic presetn;

    initial begin
        pclk = 1'b0;
        forever #5ns pclk = ~pclk;
    end

    // Interfaces
    reset_if                         u_rst_if (pclk, presetn);
    apb_if #(.ADDR_WIDTH(8))         u_apb_if (pclk, presetn);
    spi_if #(.NUM_CS(4))             u_spi_if (pclk, presetn);

    // DUT Instance
    apb_spi_master #(
        .FIFO_DEPTH (16),
        .NUM_CS     (4),
        .ADDR_WIDTH (8)
    ) dut (
        .pclk    (pclk),
        .presetn (presetn),
        .psel    (u_apb_if.psel),
        .penable (u_apb_if.penable),
        .pwrite  (u_apb_if.pwrite),
        .paddr   (u_apb_if.paddr),
        .pwdata  (u_apb_if.pwdata),
        .prdata  (u_apb_if.prdata),
        .pready  (u_apb_if.pready),
        .pslverr (u_apb_if.pslverr),
        .sclk    (u_spi_if.sclk),
        .mosi    (u_spi_if.mosi),
        .miso    (u_spi_if.miso),
        .cs_n    (u_spi_if.cs_n),
        .irq     (u_apb_if.irq)
    );

    // Hardware Reset Generation
    initial begin
        u_rst_if.pulse_reset(5);
    end

    // Register virtual interfaces in uvm_config_db and start UVM
    initial begin
        uvm_config_db#(virtual apb_if.mst_mp)::set(null, "uvm_test_top.env.apb_ag.drv", "apb_mst_vif", u_apb_if.mst_mp);
        uvm_config_db#(virtual apb_if.mon_mp)::set(null, "uvm_test_top.env.apb_ag.mon", "apb_mon_vif", u_apb_if.mon_mp);
        uvm_config_db#(virtual spi_if.slv_mp)::set(null, "uvm_test_top.env.spi_ag.drv", "spi_slv_vif", u_spi_if.slv_mp);
        uvm_config_db#(virtual spi_if.mon_mp)::set(null, "uvm_test_top.env.spi_ag.mon", "spi_mon_vif", u_spi_if.mon_mp);
        uvm_config_db#(virtual reset_if)::set     (null, "*",                            "reset_vif",   u_rst_if);

        run_test("apb_spi_full_reg_test");
    end

    // Bind 20 concurrent SVA assertions + 6 cover properties to DUT
    `include "apb_spi_bind.sv"

endmodule : tb_uvm_top
