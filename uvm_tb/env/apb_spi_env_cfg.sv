// =============================================================================
// Class: apb_spi_env_cfg
// Description: Shared environment configuration object holding active/passive
//              agent settings, coverage enables, and live SPI protocol config.
// =============================================================================
class apb_spi_env_cfg extends uvm_object;
    `uvm_object_utils(apb_spi_env_cfg)

    uvm_active_passive_enum apb_is_active = UVM_ACTIVE;
    uvm_active_passive_enum spi_is_active = UVM_ACTIVE;
    bit                     has_scoreboard = 1'b1;
    bit                     has_coverage   = 1'b1;
    bit                     has_ral        = 1'b1;

    // Live mirrored SPI configuration for monitor synchronization
    bit         cur_enable     = 1'b0;
    bit         cur_cpol       = 1'b0;
    bit         cur_cpha       = 1'b0;
    bit         cur_lsb_first  = 1'b0;
    bit         cur_loopback   = 1'b0;
    bit         cur_auto_cs    = 1'b1;
    logic [1:0] cur_cs_sel     = 2'b00;
    logic [1:0] cur_frame_size = 2'b00;
    logic [15:0] cur_clk_div   = 16'h0002;
    bit          soft_rst_active = 1'b0;

    function new(string name = "apb_spi_env_cfg");
        super.new(name);
    endfunction

    function void update_from_ctrl(logic [31:0] ctrl_val);
        cur_enable     = ctrl_val[0];
        cur_cpol       = ctrl_val[1];
        cur_cpha       = ctrl_val[2];
        cur_lsb_first  = ctrl_val[3];
        cur_loopback   = ctrl_val[4];
        cur_auto_cs    = ctrl_val[5];
        cur_cs_sel     = ctrl_val[7:6];
        cur_frame_size = ctrl_val[9:8];
    endfunction

    function void reset_ctrl();
        cur_enable     = 1'b0;
        cur_cpol       = 1'b0;
        cur_cpha       = 1'b0;
        cur_lsb_first  = 1'b0;
        cur_loopback   = 1'b0;
        cur_auto_cs    = 1'b1;
        cur_cs_sel     = 2'b00;
        cur_frame_size = 2'b00;
        cur_clk_div    = 16'h0002;
    endfunction

endclass : apb_spi_env_cfg
