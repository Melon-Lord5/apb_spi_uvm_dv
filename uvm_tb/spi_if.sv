// =============================================================================
// Interface: spi_if
// Description: SPI Master Physical Interface with Slave-Responder/Monitor
//              Clocking Blocks and Modports for UVM 1.2 verification.
// =============================================================================
interface spi_if #(
    parameter int unsigned NUM_CS = 4
) (
    input logic pclk,
    input logic presetn
);
    logic              sclk;
    logic              mosi;
    logic              miso;
    logic [NUM_CS-1:0] cs_n;

    // Monitor clocking block aligned to pclk for deterministic protocol capture
    clocking mon_cb @(posedge pclk);
        default input #1step;
        input sclk;
        input mosi;
        input miso;
        input cs_n;
    endclocking

    // Slave driver clocking block
    clocking slv_cb @(posedge pclk);
        default input #1step;
        input  sclk;
        input  mosi;
        input  cs_n;
    endclocking

    modport slv_mp (clocking slv_cb, input pclk, presetn, sclk, mosi, cs_n, output miso);
    modport mon_mp (clocking mon_cb, input pclk, presetn, sclk, mosi, miso, cs_n);

endinterface : spi_if
