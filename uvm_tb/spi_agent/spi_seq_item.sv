// =============================================================================
// Class: spi_seq_item
// Description: SPI physical frame transaction item for spi_slave_driver,
//              spi_monitor, scoreboard, and functional coverage.
// =============================================================================
class spi_seq_item extends uvm_sequence_item;

    rand logic [31:0] miso_data;
    rand bit          cpol;
    rand bit          cpha;
    rand bit          lsb_first;
    rand logic [1:0]  frame_size; // 00:8b, 01:16b, 10:32b, 11:8b
    rand logic [1:0]  cs_sel;

    // Observed fields captured on the SPI bus
    logic [31:0]      mosi_data;
    logic [31:0]      rx_miso_data;
    int unsigned      bit_count;
    int unsigned      sclk_half_period_min;
    bit               premature_cs_deassert;
    bit               loopback;

    `uvm_object_utils_begin(spi_seq_item)
        `uvm_field_int(miso_data,             UVM_ALL_ON)
        `uvm_field_int(cpol,                  UVM_ALL_ON)
        `uvm_field_int(cpha,                  UVM_ALL_ON)
        `uvm_field_int(lsb_first,             UVM_ALL_ON)
        `uvm_field_int(frame_size,            UVM_ALL_ON)
        `uvm_field_int(cs_sel,                UVM_ALL_ON)
        `uvm_field_int(mosi_data,             UVM_ALL_ON)
        `uvm_field_int(rx_miso_data,          UVM_ALL_ON)
        `uvm_field_int(bit_count,             UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(sclk_half_period_min,  UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(premature_cs_deassert, UVM_ALL_ON)
        `uvm_field_int(loopback,              UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "spi_seq_item");
        super.new(name);
    endfunction

    function int unsigned get_frame_bits();
        case (frame_size)
            2'b00:   return 8;
            2'b01:   return 16;
            2'b10:   return 32;
            default: return 8;
        endcase
    endfunction

    function logic [31:0] get_frame_mask();
        case (frame_size)
            2'b00:   return 32'h0000_00FF;
            2'b01:   return 32'h0000_FFFF;
            2'b10:   return 32'hFFFF_FFFF;
            default: return 32'h0000_00FF;
        endcase
    endfunction

    virtual function string convert2string();
        return $sformatf("SPI cs=%0d mode=%0d%0d bits=%0d lsb=%0b lb=%0b mosi=0x%08X miso=0x%08X rx_miso=0x%08X",
                         cs_sel, cpol, cpha, get_frame_bits(), lsb_first, loopback,
                         mosi_data, miso_data, rx_miso_data);
    endfunction

endclass : spi_seq_item
