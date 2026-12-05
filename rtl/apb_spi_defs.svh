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
