// =============================================================================
// Interface: apb_if
// Description: APB3 Slave Bus Interface with Master/Monitor Clocking Blocks
//              and Modports for race-free UVM 1.2 verification.
// =============================================================================
interface apb_if #(
    parameter int unsigned ADDR_WIDTH = 8
) (
    input logic pclk,
    input logic presetn
);
    logic                  psel;
    logic                  penable;
    logic                  pwrite;
    logic [ADDR_WIDTH-1:0] paddr;
    logic [31:0]           pwdata;
    logic [31:0]           prdata;
    logic                  pready;
    logic                  pslverr;
    logic                  irq;

    // Master clocking block (drives inputs to DUT, samples DUT outputs)
    clocking mst_cb @(posedge pclk);
        default input #1step output #1ns;
        output psel;
        output penable;
        output pwrite;
        output paddr;
        output pwdata;
        input  prdata;
        input  pready;
        input  pslverr;
        input  irq;
    endclocking

    // Passive monitor clocking block (samples all signals cleanly)
    clocking mon_cb @(posedge pclk);
        default input #1step;
        input psel;
        input penable;
        input pwrite;
        input paddr;
        input pwdata;
        input prdata;
        input pready;
        input pslverr;
        input irq;
    endclocking

    modport mst_mp (clocking mst_cb, input pclk, presetn);
    modport mon_mp (clocking mon_cb, input pclk, presetn);

endinterface : apb_if

// =============================================================================
// Interface: reset_if
// Description: Active-low hardware reset controller interface allowing UVM
//              virtual sequences (e.g., reset-on-the-fly) to pulse presetn.
// =============================================================================
interface reset_if (
    input  logic pclk,
    output logic presetn
);
    initial presetn = 1'b0;

    task automatic pulse_reset(int unsigned cycles = 5);
        presetn = 1'b0;
        repeat (cycles) @(posedge pclk);
        @(negedge pclk);
        presetn = 1'b1;
        @(posedge pclk);
    endtask
endinterface : reset_if
