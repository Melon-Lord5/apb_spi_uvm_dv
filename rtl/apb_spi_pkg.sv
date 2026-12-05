// =============================================================================
// Package: apb_spi_pkg
// Description: Shared constants, register offsets, bitfield positions, and
//              reset values for the APB3-to-SPI Master Controller IP.
// =============================================================================
package apb_spi_pkg;

    localparam int unsigned DEF_FIFO_DEPTH = 16;
    localparam int unsigned DEF_NUM_CS     = 4;
    localparam int unsigned DEF_ADDR_WIDTH = 8;

    `include "apb_spi_defs.svh"

endpackage : apb_spi_pkg
