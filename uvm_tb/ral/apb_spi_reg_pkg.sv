// =============================================================================
// Package: apb_spi_reg_pkg
// Description: UVM 1.2 Register Abstraction Layer (RAL) model for all 10 CSRs
//              of apb_spi_master, plus apb_reg_adapter for bus translation.
// =============================================================================
package apb_spi_reg_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import apb_spi_agents_pkg::*;

    // -------------------------------------------------------------------------
    // 0x00: CTRL (RW, reset 32'h0000_0020)
    // -------------------------------------------------------------------------
    class reg_ctrl extends uvm_reg;
        `uvm_object_utils(reg_ctrl)
        rand uvm_reg_field enable;
        rand uvm_reg_field cpol;
        rand uvm_reg_field cpha;
        rand uvm_reg_field lsb_first;
        rand uvm_reg_field loopback;
        rand uvm_reg_field auto_cs;
        rand uvm_reg_field cs_sel;
        rand uvm_reg_field frame_size;

        function new(string name = "reg_ctrl");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        virtual function void build();
            enable     = uvm_reg_field::type_id::create("enable");
            cpol       = uvm_reg_field::type_id::create("cpol");
            cpha       = uvm_reg_field::type_id::create("cpha");
            lsb_first  = uvm_reg_field::type_id::create("lsb_first");
            loopback   = uvm_reg_field::type_id::create("loopback");
            auto_cs    = uvm_reg_field::type_id::create("auto_cs");
            cs_sel     = uvm_reg_field::type_id::create("cs_sel");
            frame_size = uvm_reg_field::type_id::create("frame_size");

            enable.configure    (this, 1, 0, "RW", 0, 1'b0,  1, 1, 1);
            cpol.configure      (this, 1, 1, "RW", 0, 1'b0,  1, 1, 1);
            cpha.configure      (this, 1, 2, "RW", 0, 1'b0,  1, 1, 1);
            lsb_first.configure (this, 1, 3, "RW", 0, 1'b0,  1, 1, 1);
            loopback.configure  (this, 1, 4, "RW", 0, 1'b0,  1, 1, 1);
            auto_cs.configure   (this, 1, 5, "RW", 0, 1'b1,  1, 1, 1);
            cs_sel.configure    (this, 2, 6, "RW", 0, 2'b00, 1, 1, 1);
            frame_size.configure(this, 2, 8, "RW", 0, 2'b00, 1, 1, 1);
        endfunction
    endclass : reg_ctrl

    // -------------------------------------------------------------------------
    // 0x04: CLK_DIV (RW, reset 32'h0000_0002)
    // -------------------------------------------------------------------------
    class reg_clk_div extends uvm_reg;
        `uvm_object_utils(reg_clk_div)
        rand uvm_reg_field div;

        function new(string name = "reg_clk_div");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        virtual function void build();
            div = uvm_reg_field::type_id::create("div");
            div.configure(this, 16, 0, "RW", 0, 16'h0002, 1, 1, 1);
        endfunction
    endclass : reg_clk_div

    // -------------------------------------------------------------------------
    // 0x08: STATUS (RO, reset 32'h0000_000A)
    // -------------------------------------------------------------------------
    class reg_status extends uvm_reg;
        `uvm_object_utils(reg_status)
        uvm_reg_field busy;
        uvm_reg_field tx_empty;
        uvm_reg_field tx_full;
        uvm_reg_field rx_empty;
        uvm_reg_field rx_full;
        uvm_reg_field tx_level;
        uvm_reg_field rx_level;

        function new(string name = "reg_status");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        virtual function void build();
            busy     = uvm_reg_field::type_id::create("busy");
            tx_empty = uvm_reg_field::type_id::create("tx_empty");
            tx_full  = uvm_reg_field::type_id::create("tx_full");
            rx_empty = uvm_reg_field::type_id::create("rx_empty");
            rx_full  = uvm_reg_field::type_id::create("rx_full");
            tx_level = uvm_reg_field::type_id::create("tx_level");
            rx_level = uvm_reg_field::type_id::create("rx_level");

            busy.configure    (this, 1,  0, "RO", 1, 1'b0, 1, 0, 0);
            tx_empty.configure(this, 1,  1, "RO", 1, 1'b1, 1, 0, 0);
            tx_full.configure (this, 1,  2, "RO", 1, 1'b0, 1, 0, 0);
            rx_empty.configure(this, 1,  3, "RO", 1, 1'b1, 1, 0, 0);
            rx_full.configure (this, 1,  4, "RO", 1, 1'b0, 1, 0, 0);
            tx_level.configure(this, 5,  8, "RO", 1, 5'd0, 1, 0, 0);
            rx_level.configure(this, 5, 16, "RO", 1, 5'd0, 1, 0, 0);
        endfunction
    endclass : reg_status

    // -------------------------------------------------------------------------
    // 0x0C: INT_EN (RW, reset 32'h0000_0000)
    // -------------------------------------------------------------------------
    class reg_int_en extends uvm_reg;
        `uvm_object_utils(reg_int_en)
        rand uvm_reg_field tx_empty_ie;
        rand uvm_reg_field rx_full_ie;
        rand uvm_reg_field tx_ovf_ie;
        rand uvm_reg_field rx_ovf_ie;
        rand uvm_reg_field rx_udf_ie;
        rand uvm_reg_field xfer_done_ie;

        function new(string name = "reg_int_en");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        virtual function void build();
            tx_empty_ie  = uvm_reg_field::type_id::create("tx_empty_ie");
            rx_full_ie   = uvm_reg_field::type_id::create("rx_full_ie");
            tx_ovf_ie    = uvm_reg_field::type_id::create("tx_ovf_ie");
            rx_ovf_ie    = uvm_reg_field::type_id::create("rx_ovf_ie");
            rx_udf_ie    = uvm_reg_field::type_id::create("rx_udf_ie");
            xfer_done_ie = uvm_reg_field::type_id::create("xfer_done_ie");

            tx_empty_ie.configure (this, 1, 0, "RW", 0, 1'b0, 1, 1, 1);
            rx_full_ie.configure  (this, 1, 1, "RW", 0, 1'b0, 1, 1, 1);
            tx_ovf_ie.configure   (this, 1, 2, "RW", 0, 1'b0, 1, 1, 1);
            rx_ovf_ie.configure   (this, 1, 3, "RW", 0, 1'b0, 1, 1, 1);
            rx_udf_ie.configure   (this, 1, 4, "RW", 0, 1'b0, 1, 1, 1);
            xfer_done_ie.configure(this, 1, 5, "RW", 0, 1'b0, 1, 1, 1);
        endfunction
    endclass : reg_int_en

    // -------------------------------------------------------------------------
    // 0x10: INT_STAT (W1C, reset 32'h0000_0000)
    // -------------------------------------------------------------------------
    class reg_int_stat extends uvm_reg;
        `uvm_object_utils(reg_int_stat)
        rand uvm_reg_field tx_empty_is;
        rand uvm_reg_field rx_full_is;
        rand uvm_reg_field tx_ovf_is;
        rand uvm_reg_field rx_ovf_is;
        rand uvm_reg_field rx_udf_is;
        rand uvm_reg_field xfer_done_is;

        function new(string name = "reg_int_stat");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        virtual function void build();
            tx_empty_is  = uvm_reg_field::type_id::create("tx_empty_is");
            rx_full_is   = uvm_reg_field::type_id::create("rx_full_is");
            tx_ovf_is    = uvm_reg_field::type_id::create("tx_ovf_is");
            rx_ovf_is    = uvm_reg_field::type_id::create("rx_ovf_is");
            rx_udf_is    = uvm_reg_field::type_id::create("rx_udf_is");
            xfer_done_is = uvm_reg_field::type_id::create("xfer_done_is");

            tx_empty_is.configure (this, 1, 0, "W1C", 1, 1'b0, 1, 1, 1);
            rx_full_is.configure  (this, 1, 1, "W1C", 1, 1'b0, 1, 1, 1);
            tx_ovf_is.configure   (this, 1, 2, "W1C", 1, 1'b0, 1, 1, 1);
            rx_ovf_is.configure   (this, 1, 3, "W1C", 1, 1'b0, 1, 1, 1);
            rx_udf_is.configure   (this, 1, 4, "W1C", 1, 1'b0, 1, 1, 1);
            xfer_done_is.configure(this, 1, 5, "W1C", 1, 1'b0, 1, 1, 1);
        endfunction
    endclass : reg_int_stat

    // -------------------------------------------------------------------------
    // 0x14: TX_DATA (WO, reset 32'h0000_0000)
    // -------------------------------------------------------------------------
    class reg_tx_data extends uvm_reg;
        `uvm_object_utils(reg_tx_data)
        rand uvm_reg_field data;

        function new(string name = "reg_tx_data");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        virtual function void build();
            data = uvm_reg_field::type_id::create("data");
            data.configure(this, 32, 0, "WO", 1, 32'h0, 1, 1, 1);
        endfunction
    endclass : reg_tx_data

    // -------------------------------------------------------------------------
    // 0x18: RX_DATA (RO, reset 32'h0000_0000)
    // -------------------------------------------------------------------------
    class reg_rx_data extends uvm_reg;
        `uvm_object_utils(reg_rx_data)
        uvm_reg_field data;

        function new(string name = "reg_rx_data");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        virtual function void build();
            data = uvm_reg_field::type_id::create("data");
            data.configure(this, 32, 0, "RO", 1, 32'h0, 1, 0, 0);
        endfunction
    endclass : reg_rx_data

    // -------------------------------------------------------------------------
    // 0x1C: IP_ID (RO, reset 32'h5350_4901)
    // -------------------------------------------------------------------------
    class reg_ip_id extends uvm_reg;
        `uvm_object_utils(reg_ip_id)
        uvm_reg_field id;

        function new(string name = "reg_ip_id");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        virtual function void build();
            id = uvm_reg_field::type_id::create("id");
            id.configure(this, 32, 0, "RO", 0, 32'h5350_4901, 1, 0, 0);
        endfunction
    endclass : reg_ip_id

    // -------------------------------------------------------------------------
    // 0x20: FIFO_THRESH (RW, reset 32'h0000_0404)
    // -------------------------------------------------------------------------
    class reg_fifo_thresh extends uvm_reg;
        `uvm_object_utils(reg_fifo_thresh)
        rand uvm_reg_field tx_thresh;
        rand uvm_reg_field rx_thresh;

        function new(string name = "reg_fifo_thresh");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        virtual function void build();
            tx_thresh = uvm_reg_field::type_id::create("tx_thresh");
            rx_thresh = uvm_reg_field::type_id::create("rx_thresh");

            tx_thresh.configure(this, 4, 0, "RW", 0, 4'h4, 1, 1, 1);
            rx_thresh.configure(this, 4, 8, "RW", 0, 4'h4, 1, 1, 1);
        endfunction
    endclass : reg_fifo_thresh

    // -------------------------------------------------------------------------
    // 0x24: CMD (WO self-clearing, reset 32'h0000_0000)
    // -------------------------------------------------------------------------
    class reg_cmd extends uvm_reg;
        `uvm_object_utils(reg_cmd)
        rand uvm_reg_field tx_fifo_clr;
        rand uvm_reg_field rx_fifo_clr;
        rand uvm_reg_field soft_rst;

        function new(string name = "reg_cmd");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        virtual function void build();
            tx_fifo_clr = uvm_reg_field::type_id::create("tx_fifo_clr");
            rx_fifo_clr = uvm_reg_field::type_id::create("rx_fifo_clr");
            soft_rst    = uvm_reg_field::type_id::create("soft_rst");

            tx_fifo_clr.configure(this, 1, 0, "WO", 0, 1'b0, 1, 1, 1);
            rx_fifo_clr.configure(this, 1, 1, "WO", 0, 1'b0, 1, 1, 1);
            soft_rst.configure   (this, 1, 2, "WO", 0, 1'b0, 1, 1, 1);
        endfunction
    endclass : reg_cmd

    // -------------------------------------------------------------------------
    // Top Register Block: apb_spi_reg_block
    // -------------------------------------------------------------------------
    class apb_spi_reg_block extends uvm_reg_block;
        `uvm_object_utils(apb_spi_reg_block)

        rand reg_ctrl        CTRL;
        rand reg_clk_div     CLK_DIV;
             reg_status      STATUS;
        rand reg_int_en      INT_EN;
        rand reg_int_stat    INT_STAT;
        rand reg_tx_data     TX_DATA;
             reg_rx_data     RX_DATA;
             reg_ip_id       IP_ID;
        rand reg_fifo_thresh FIFO_THRESH;
        rand reg_cmd         CMD;

        uvm_reg_map apb_map;

        function new(string name = "apb_spi_reg_block");
            super.new(name, UVM_NO_COVERAGE);
        endfunction

        virtual function void build();
            CTRL        = reg_ctrl::type_id::create("CTRL");
            CLK_DIV     = reg_clk_div::type_id::create("CLK_DIV");
            STATUS      = reg_status::type_id::create("STATUS");
            INT_EN      = reg_int_en::type_id::create("INT_EN");
            INT_STAT    = reg_int_stat::type_id::create("INT_STAT");
            TX_DATA     = reg_tx_data::type_id::create("TX_DATA");
            RX_DATA     = reg_rx_data::type_id::create("RX_DATA");
            IP_ID       = reg_ip_id::type_id::create("IP_ID");
            FIFO_THRESH = reg_fifo_thresh::type_id::create("FIFO_THRESH");
            CMD         = reg_cmd::type_id::create("CMD");

            CTRL.configure       (this, null, ""); CTRL.build();
            CLK_DIV.configure    (this, null, ""); CLK_DIV.build();
            STATUS.configure     (this, null, ""); STATUS.build();
            INT_EN.configure     (this, null, ""); INT_EN.build();
            INT_STAT.configure   (this, null, ""); INT_STAT.build();
            TX_DATA.configure    (this, null, ""); TX_DATA.build();
            RX_DATA.configure    (this, null, ""); RX_DATA.build();
            IP_ID.configure      (this, null, ""); IP_ID.build();
            FIFO_THRESH.configure(this, null, ""); FIFO_THRESH.build();
            CMD.configure        (this, null, ""); CMD.build();

            apb_map = create_map("apb_map", 'h0, 4, UVM_LITTLE_ENDIAN);
            default_map = apb_map;
            apb_map.add_reg(CTRL,        'h00, "RW");
            apb_map.add_reg(CLK_DIV,     'h04, "RW");
            apb_map.add_reg(STATUS,      'h08, "RO");
            apb_map.add_reg(INT_EN,      'h0C, "RW");
            apb_map.add_reg(INT_STAT,    'h10, "RW");
            apb_map.add_reg(TX_DATA,     'h14, "WO");
            apb_map.add_reg(RX_DATA,     'h18, "RO");
            apb_map.add_reg(IP_ID,       'h1C, "RO");
            apb_map.add_reg(FIFO_THRESH, 'h20, "RW");
            apb_map.add_reg(CMD,         'h24, "WO");

            // Exclude side-effect / RO-error registers from automated bit-bash
            // (RO writes assert PSLVERR -> UVM_NOT_OK; CMD.SOFT_RST resets CSRs;
            //  RX_DATA read when empty triggers RX_UDF_IS + PSLVERR)
            uvm_resource_db#(bit)::set({"REG::", STATUS.get_full_name()},  "NO_REG_BIT_BASH_TEST", 1, this);
            uvm_resource_db#(bit)::set({"REG::", TX_DATA.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1, this);
            uvm_resource_db#(bit)::set({"REG::", RX_DATA.get_full_name()}, "NO_REG_TESTS",         1, this);
            uvm_resource_db#(bit)::set({"REG::", IP_ID.get_full_name()},   "NO_REG_BIT_BASH_TEST", 1, this);
            uvm_resource_db#(bit)::set({"REG::", CMD.get_full_name()},     "NO_REG_BIT_BASH_TEST", 1, this);

            // Backdoor HDL paths for optional peek/poke
            add_hdl_path("tb_uvm_top.dut", "RTL");
            CTRL.add_hdl_path_slice("ctrl_q",        0, 10);
            CLK_DIV.add_hdl_path_slice("clk_div_q",  0, 16);
            INT_EN.add_hdl_path_slice("int_en_q",    0, 6);
            INT_STAT.add_hdl_path_slice("int_stat_q",0, 6);

            lock_model();
        endfunction
    endclass : apb_spi_reg_block

    // -------------------------------------------------------------------------
    // Adapter: apb_reg_adapter (RAL <-> apb_seq_item)
    // -------------------------------------------------------------------------
    class apb_reg_adapter extends uvm_reg_adapter;
        `uvm_object_utils(apb_reg_adapter)

        function new(string name = "apb_reg_adapter");
            super.new(name);
            supports_byte_enable = 0;
            provides_responses   = 0;
        endfunction

        virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
            apb_seq_item tr = apb_seq_item::type_id::create("tr");
            tr.write = (rw.kind == UVM_WRITE);
            tr.addr  = rw.addr[7:0];
            tr.wdata = rw.data[31:0];
            return tr;
        endfunction

        virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
            apb_seq_item tr;
            if (!$cast(tr, bus_item)) begin
                `uvm_fatal("CASTFAIL", "apb_reg_adapter::bus2reg failed cast to apb_seq_item")
            end
            rw.kind   = tr.write ? UVM_WRITE : UVM_READ;
            rw.addr   = tr.addr;
            rw.data   = tr.write ? tr.wdata : tr.rdata;
            rw.status = tr.pslverr ? UVM_NOT_OK : UVM_IS_OK;
        endfunction
    endclass : apb_reg_adapter

endpackage : apb_spi_reg_pkg
