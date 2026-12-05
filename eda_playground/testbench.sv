`timescale 1ns/1ps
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

  clocking mon_cb @(posedge pclk);
    default input #1step;
    input sclk;
    input mosi;
    input miso;
    input cs_n;
  endclocking

  clocking slv_cb @(posedge pclk);
    default input #1step;
    input  sclk;
    input  mosi;
    input  cs_n;
  endclocking

  modport slv_mp (clocking slv_cb, input pclk, presetn, sclk, mosi, cs_n, output miso);
  modport mon_mp (clocking mon_cb, input pclk, presetn, sclk, mosi, miso, cs_n);

endinterface : spi_if
package apb_spi_agents_pkg;
  import uvm_pkg::*;
    `include "uvm_macros.svh"
  import apb_spi_pkg::*;

class apb_spi_env_cfg extends uvm_object;
  `uvm_object_utils(apb_spi_env_cfg)

  uvm_active_passive_enum apb_is_active = UVM_ACTIVE;
  uvm_active_passive_enum spi_is_active = UVM_ACTIVE;
  bit                     has_scoreboard = 1'b1;
  bit                     has_coverage   = 1'b1;
  bit                     has_ral        = 1'b1;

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
class apb_seq_item extends uvm_sequence_item;

  rand bit          write;
  rand logic [7:0]  addr;
  rand logic [31:0] wdata;

  logic [31:0]      rdata;
  logic             pslverr;
  int unsigned      wait_cycles;
  logic             irq_snapshot;

  constraint c_valid_addr {
    soft addr inside {8'h00, 8'h04, 8'h08, 8'h0C, 8'h10,
             8'h14, 8'h18, 8'h1C, 8'h20, 8'h24};
  }

  `uvm_object_utils_begin(apb_seq_item)
    `uvm_field_int(write,        UVM_ALL_ON)
    `uvm_field_int(addr,         UVM_ALL_ON)
    `uvm_field_int(wdata,        UVM_ALL_ON)
    `uvm_field_int(rdata,        UVM_ALL_ON)
    `uvm_field_int(pslverr,      UVM_ALL_ON)
    `uvm_field_int(wait_cycles,  UVM_ALL_ON | UVM_DEC)
    `uvm_field_int(irq_snapshot, UVM_ALL_ON)
  `uvm_object_utils_end

  function new(string name = "apb_seq_item");
    super.new(name);
  endfunction

  virtual function string convert2string();
    return $sformatf("%s addr=0x%02X wdata=0x%08X rdata=0x%08X err=%0b ws=%0d irq=%0b",
            (write ? "WR" : "RD"), addr, wdata, rdata, pslverr, wait_cycles, irq_snapshot);
  endfunction

endclass : apb_seq_item
class apb_sequencer extends uvm_sequencer #(apb_seq_item);
  `uvm_component_utils(apb_sequencer)

  function new(string name = "apb_sequencer", uvm_component parent = null);
    super.new(name, parent);
  endfunction

endclass : apb_sequencer
class apb_driver extends uvm_driver #(apb_seq_item);
  `uvm_component_utils(apb_driver)

  virtual apb_if.mst_mp vif;

  function new(string name = "apb_driver", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual apb_if.mst_mp)::get(this, "", "apb_mst_vif", vif)) begin
      `uvm_fatal("NOVIF", "apb_driver could not find apb_mst_vif in uvm_config_db")
    end
  endfunction

  virtual task run_phase(uvm_phase phase);
    drive_idle();
    wait (vif.presetn === 1'b1);
    @(vif.mst_cb);

    forever begin
      apb_seq_item req;
      seq_item_port.get_next_item(req);
      if (!vif.presetn) begin
        drive_idle();
        wait (vif.presetn === 1'b1);
        @(vif.mst_cb);
      end
      drive_apb_xfer(req);
      seq_item_port.item_done();
    end
  endtask

  virtual task drive_idle();
    vif.mst_cb.psel    <= 1'b0;
    vif.mst_cb.penable <= 1'b0;
    vif.mst_cb.pwrite  <= 1'b0;
    vif.mst_cb.paddr   <= 8'h00;
    vif.mst_cb.pwdata  <= 32'h0;
  endtask

  virtual task drive_apb_xfer(apb_seq_item req);
    bit reset_aborted = 1'b0;

    req.wait_cycles = 0;
    req.pslverr     = 1'b0;
    req.rdata       = 32'h0;

    fork
      begin : xfer_proc
        vif.mst_cb.psel    <= 1'b1;
        vif.mst_cb.penable <= 1'b0;
        vif.mst_cb.pwrite  <= req.write;
        vif.mst_cb.paddr   <= req.addr;
        vif.mst_cb.pwdata  <= req.write ? req.wdata : 32'h0;
        @(vif.mst_cb);

        vif.mst_cb.penable <= 1'b1;
        @(vif.mst_cb);

        while (vif.mst_cb.pready !== 1'b1) begin
          req.wait_cycles++;
          if (req.wait_cycles > 50) begin
            `uvm_error("APB_TIMEOUT", $sformatf("PREADY timeout for %s", req.convert2string()))
            break;
          end
          @(vif.mst_cb);
        end

        req.rdata        = vif.mst_cb.prdata;
        req.pslverr      = vif.mst_cb.pslverr;
        req.irq_snapshot = vif.mst_cb.irq;

        drive_idle();
        @(vif.mst_cb);
      end
      begin : rst_watch
        @(negedge vif.presetn);
        reset_aborted = 1'b1;
        drive_idle();
      end
    join_any
    disable fork;

    if (reset_aborted) begin
      `uvm_info("APB_DRV", $sformatf("Transfer aborted by presetn: %s", req.convert2string()), UVM_MEDIUM)
      req.pslverr = 1'b0;
    end else begin
      `uvm_info("APB_DRV", req.convert2string(), UVM_HIGH)
    end
  endtask

endclass : apb_driver
class apb_monitor extends uvm_monitor;
  `uvm_component_utils(apb_monitor)

  virtual apb_if.mon_mp vif;
  uvm_analysis_port #(apb_seq_item) apb_ap;

  function new(string name = "apb_monitor", uvm_component parent = null);
    super.new(name, parent);
    apb_ap = new("apb_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual apb_if.mon_mp)::get(this, "", "apb_mon_vif", vif)) begin
      `uvm_fatal("NOVIF", "apb_monitor could not find apb_mon_vif in uvm_config_db")
    end
  endfunction

  virtual task run_phase(uvm_phase phase);
    int unsigned ws_cnt = 0;

    forever begin
      @(vif.mon_cb);
      if (!vif.presetn) begin
        ws_cnt = 0;
        continue;
      end

      if (vif.mon_cb.psel === 1'b1 && vif.mon_cb.penable === 1'b1) begin
        if (vif.mon_cb.pready === 1'b1) begin
          apb_seq_item tr = apb_seq_item::type_id::create("tr");
          tr.write        = vif.mon_cb.pwrite;
          tr.addr         = vif.mon_cb.paddr;
          tr.wdata        = vif.mon_cb.pwdata;
          tr.rdata        = vif.mon_cb.prdata;
          tr.pslverr      = vif.mon_cb.pslverr;
          tr.wait_cycles  = ws_cnt;
          tr.irq_snapshot = vif.mon_cb.irq;
          ws_cnt          = 0;
          `uvm_info("APB_MON", tr.convert2string(), UVM_HIGH)
          apb_ap.write(tr);
        end else begin
          ws_cnt++;
        end
      end else begin
        ws_cnt = 0;
      end
    end
  endtask

endclass : apb_monitor
class apb_agent extends uvm_agent;
  `uvm_component_utils(apb_agent)

  apb_sequencer sqr;
  apb_driver    drv;
  apb_monitor   mon;

  uvm_analysis_port #(apb_seq_item) apb_ap;

  function new(string name = "apb_agent", uvm_component parent = null);
    super.new(name, parent);
    apb_ap = new("apb_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    mon = apb_monitor::type_id::create("mon", this);
    if (get_is_active() == UVM_ACTIVE) begin
      sqr = apb_sequencer::type_id::create("sqr", this);
      drv = apb_driver::type_id::create("drv", this);
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    mon.apb_ap.connect(apb_ap);
    if (get_is_active() == UVM_ACTIVE) begin
      drv.seq_item_port.connect(sqr.seq_item_export);
    end
  endfunction

endclass : apb_agent
class spi_seq_item extends uvm_sequence_item;

  rand logic [31:0] miso_data;
  rand bit          cpol;
  rand bit          cpha;
  rand bit          lsb_first;
  rand logic [1:0]  frame_size; // 00:8b, 01:16b, 10:32b, 11:8b
  rand logic [1:0]  cs_sel;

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
class spi_sequencer extends uvm_sequencer #(spi_seq_item);
  `uvm_component_utils(spi_sequencer)

  function new(string name = "spi_sequencer", uvm_component parent = null);
    super.new(name, parent);
  endfunction

endclass : spi_sequencer
class spi_slave_driver extends uvm_driver #(spi_seq_item);
  `uvm_component_utils(spi_slave_driver)

  virtual spi_if.slv_mp vif;

  function new(string name = "spi_slave_driver", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual spi_if.slv_mp)::get(this, "", "spi_slv_vif", vif)) begin
      `uvm_fatal("NOVIF", "spi_slave_driver could not find spi_slv_vif in uvm_config_db")
    end
  endfunction

  function automatic logic get_tx_bit(spi_seq_item tr, int unsigned idx);
    int unsigned nbits = tr.get_frame_bits();
    if (idx >= nbits) return 1'b0;
    if (tr.lsb_first) return tr.miso_data[idx];
    else              return tr.miso_data[nbits - 1 - idx];
  endfunction

  virtual task run_phase(uvm_phase phase);
    vif.miso = 1'b0;
    wait (vif.presetn === 1'b1);

    forever begin
      spi_seq_item req;
      seq_item_port.get_next_item(req);
      if (!vif.presetn) begin
        vif.miso = 1'b0;
        wait (vif.presetn === 1'b1);
      end
      respond_frame(req);
      seq_item_port.item_done();
    end
  endtask

  virtual task respond_frame(spi_seq_item req);
    int unsigned nbits   = req.get_frame_bits();
    int unsigned bit_cnt = 0;
    logic [31:0] mosi_cap = 32'h0;
    bit          aborted  = 1'b0;

    req.premature_cs_deassert = 1'b0;

    fork
      begin
        wait (vif.cs_n[req.cs_sel] === 1'b0);
      end
      begin
        @(negedge vif.presetn);
        aborted = 1'b1;
      end
    join_any
    disable fork;

    if (aborted) begin
      vif.miso = 1'b0;
      req.premature_cs_deassert = 1'b1;
      return;
    end

    if (req.cpha == 1'b0) begin
      vif.miso = get_tx_bit(req, 0);
    end else begin
      vif.miso = 1'b0;
    end

    fork
      begin : shift_loop
        forever begin
          @(posedge vif.sclk or negedge vif.sclk);
          if (vif.cs_n[req.cs_sel] !== 1'b0) break;
          if (vif.sclk === ~req.cpol) begin
            if (req.cpha == 1'b0) begin
              if (bit_cnt < nbits) begin
                if (req.lsb_first) mosi_cap[bit_cnt] = vif.mosi;
                else               mosi_cap[nbits - 1 - bit_cnt] = vif.mosi;
                bit_cnt++;
              end
            end else begin
              vif.miso = get_tx_bit(req, bit_cnt);
            end
          end else begin
            if (req.cpha == 1'b0) begin
              vif.miso = get_tx_bit(req, bit_cnt);
            end else begin
              if (bit_cnt < nbits) begin
                if (req.lsb_first) mosi_cap[bit_cnt] = vif.mosi;
                else               mosi_cap[nbits - 1 - bit_cnt] = vif.mosi;
                bit_cnt++;
              end
            end
          end
        end
      end
      begin : cs_rise_watch
        @(posedge vif.cs_n[req.cs_sel]);
      end
      begin : rst_watch
        @(negedge vif.presetn);
        aborted = 1'b1;
      end
    join_any
    disable fork;

    vif.miso      = 1'b0;
    req.mosi_data = mosi_cap;
    req.bit_count = bit_cnt;
    if (aborted || (bit_cnt != nbits)) begin
      req.premature_cs_deassert = 1'b1;
    end

    `uvm_info("SPI_SLV_DRV", $sformatf("Responded frame bits=%0d/%0d mosi=0x%08X miso=0x%08X",
                     bit_cnt, nbits, mosi_cap, req.miso_data), UVM_HIGH)
  endtask

endclass : spi_slave_driver
class spi_monitor extends uvm_monitor;
  `uvm_component_utils(spi_monitor)

  virtual spi_if.mon_mp vif;
  uvm_analysis_port #(spi_seq_item) spi_ap;

  apb_spi_env_cfg cfg;

  function new(string name = "spi_monitor", uvm_component parent = null);
    super.new(name, parent);
    spi_ap = new("spi_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual spi_if.mon_mp)::get(this, "", "spi_mon_vif", vif)) begin
      `uvm_fatal("NOVIF", "spi_monitor could not find spi_mon_vif in uvm_config_db")
    end
    if (!uvm_config_db#(apb_spi_env_cfg)::get(this, "", "env_cfg", cfg)) begin
      `uvm_fatal("NOCFG", "spi_monitor could not find env_cfg in uvm_config_db")
    end
  endfunction

  function automatic logic [1:0] decode_cs_sel(logic [3:0] cs_n_val);
    case (cs_n_val)
      4'b1110: return 2'd0;
      4'b1101: return 2'd1;
      4'b1011: return 2'd2;
      4'b0111: return 2'd3;
      default: return 2'd0;
    endcase
  endfunction

  virtual task run_phase(uvm_phase phase);
    wait (vif.presetn === 1'b1);

    forever begin
      spi_seq_item tr;
      logic [31:0] mosi_word = 32'h0;
      logic [31:0] miso_word = 32'h0;
      int unsigned bit_cnt   = 0;
      int unsigned half_cyc  = 0;
      int unsigned min_half  = 32'hFFFF_FFFF;
      logic        prev_sclk;
      bit          aborted   = 1'b0;
      bit          cpol_v;
      bit          cpha_v;
      bit          lsb_v;
      logic [1:0]  fsize_v;
      logic [1:0]  cs_v;
      int unsigned exp_bits;

      wait ((vif.presetn === 1'b1) && (vif.cs_n !== 4'b1111));

      cpol_v   = cfg.cur_cpol;
      cpha_v   = cfg.cur_cpha;
      lsb_v    = cfg.cur_lsb_first;
      fsize_v  = cfg.cur_frame_size;
      cs_v     = decode_cs_sel(vif.cs_n);
      exp_bits = (fsize_v == 2'b01) ? 16 : ((fsize_v == 2'b10) ? 32 : 8);
      prev_sclk = vif.sclk;

      while (1) begin
        @(vif.mon_cb);
        if (!vif.presetn) begin
          aborted = 1'b1;
          break;
        end
        if (vif.mon_cb.cs_n === 4'b1111) begin
          if (cfg.soft_rst_active) aborted = 1'b1;
          break;
        end

        if (vif.mon_cb.sclk !== prev_sclk) begin
          logic cur_sclk = vif.mon_cb.sclk;
          bit   is_sample_edge;

          if (half_cyc > 0 && half_cyc < min_half) begin
            min_half = half_cyc;
          end
          half_cyc = 1;

          is_sample_edge = (cpha_v == 1'b0) ? (cur_sclk === ~cpol_v) : (cur_sclk === cpol_v);

          if (is_sample_edge && (bit_cnt < exp_bits)) begin
            logic miso_pin = cfg.cur_loopback ? vif.mon_cb.mosi : vif.mon_cb.miso;
            if (lsb_v) begin
              mosi_word[bit_cnt] = vif.mon_cb.mosi;
              miso_word[bit_cnt] = miso_pin;
            end else begin
              mosi_word[exp_bits - 1 - bit_cnt] = vif.mon_cb.mosi;
              miso_word[exp_bits - 1 - bit_cnt] = miso_pin;
            end
            bit_cnt++;
          end
          prev_sclk = cur_sclk;
        end else begin
          half_cyc++;
        end
      end

      if (!aborted && bit_cnt > 0) begin
        tr = spi_seq_item::type_id::create("tr");
        tr.cpol                 = cpol_v;
        tr.cpha                 = cpha_v;
        tr.lsb_first            = lsb_v;
        tr.frame_size           = fsize_v;
        tr.cs_sel               = cs_v;
        tr.loopback             = cfg.cur_loopback;
        tr.mosi_data            = mosi_word;
        tr.rx_miso_data         = miso_word;
        tr.miso_data            = miso_word;
        tr.bit_count            = bit_cnt;
        tr.sclk_half_period_min = (min_half == 32'hFFFF_FFFF) ? 0 : min_half;
        tr.premature_cs_deassert = (bit_cnt != exp_bits);
        `uvm_info("SPI_MON", tr.convert2string(), UVM_HIGH)
        spi_ap.write(tr);
      end
    end
  endtask

endclass : spi_monitor
class spi_agent extends uvm_agent;
  `uvm_component_utils(spi_agent)

  spi_sequencer    sqr;
  spi_slave_driver drv;
  spi_monitor      mon;

  uvm_analysis_port #(spi_seq_item) spi_ap;

  function new(string name = "spi_agent", uvm_component parent = null);
    super.new(name, parent);
    spi_ap = new("spi_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    mon = spi_monitor::type_id::create("mon", this);
    if (get_is_active() == UVM_ACTIVE) begin
      sqr = spi_sequencer::type_id::create("sqr", this);
      drv = spi_slave_driver::type_id::create("drv", this);
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    mon.spi_ap.connect(spi_ap);
    if (get_is_active() == UVM_ACTIVE) begin
      drv.seq_item_port.connect(sqr.seq_item_export);
    end
  endfunction

endclass : spi_agent

endpackage : apb_spi_agents_pkg
package apb_spi_reg_pkg;
  import uvm_pkg::*;
    `include "uvm_macros.svh"
  import apb_spi_agents_pkg::*;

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

      uvm_resource_db#(bit)::set({"REG::", STATUS.get_full_name()},  "NO_REG_BIT_BASH_TEST", 1, this);
      uvm_resource_db#(bit)::set({"REG::", TX_DATA.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1, this);
      uvm_resource_db#(bit)::set({"REG::", RX_DATA.get_full_name()}, "NO_REG_TESTS",         1, this);
      uvm_resource_db#(bit)::set({"REG::", IP_ID.get_full_name()},   "NO_REG_BIT_BASH_TEST", 1, this);
      uvm_resource_db#(bit)::set({"REG::", CMD.get_full_name()},     "NO_REG_BIT_BASH_TEST", 1, this);

      add_hdl_path("tb_uvm_top.dut", "RTL");
      CTRL.add_hdl_path_slice("ctrl_q",        0, 10);
      CLK_DIV.add_hdl_path_slice("clk_div_q",  0, 16);
      INT_EN.add_hdl_path_slice("int_en_q",    0, 6);
      INT_STAT.add_hdl_path_slice("int_stat_q",0, 6);

      lock_model();
    endfunction
  endclass : apb_spi_reg_block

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
package apb_spi_tb_pkg;
  import uvm_pkg::*;
    `include "uvm_macros.svh"

  import apb_spi_pkg::*;
  import apb_spi_agents_pkg::*;
  import apb_spi_reg_pkg::*;

class apb_spi_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(apb_spi_scoreboard)

  uvm_analysis_export #(apb_seq_item) apb_export;
  uvm_analysis_export #(spi_seq_item) spi_export;

  uvm_tlm_analysis_fifo #(apb_seq_item) apb_fifo;
  uvm_tlm_analysis_fifo #(spi_seq_item) spi_fifo;

  apb_spi_env_cfg cfg;

  logic [31:0] shadow_ctrl;
  logic [31:0] shadow_clk_div;
  logic [31:0] shadow_int_en;
  logic [31:0] shadow_thresh;
  logic [31:0] tx_model_q[$];
  logic [31:0] rx_model_q[$];

  int unsigned match_cnt    = 0;
  int unsigned mismatch_cnt = 0;

  function new(string name = "apb_spi_scoreboard", uvm_component parent = null);
    super.new(name, parent);
    apb_export = new("apb_export", this);
    spi_export = new("spi_export", this);
    apb_fifo   = new("apb_fifo",   this);
    spi_fifo   = new("spi_fifo",   this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(apb_spi_env_cfg)::get(this, "", "env_cfg", cfg)) begin
      `uvm_fatal("NOCFG", "apb_spi_scoreboard could not find env_cfg in uvm_config_db")
    end
    reset_golden_model();
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    apb_export.connect(apb_fifo.analysis_export);
    spi_export.connect(spi_fifo.analysis_export);
  endfunction

  virtual function void reset_golden_model();
    shadow_ctrl        = RST_CTRL;
    shadow_clk_div     = RST_CLK_DIV;
    shadow_int_en      = RST_INT_EN;
    shadow_thresh      = RST_FIFO_THRESH;
    tx_model_q.delete();
    rx_model_q.delete();
    if (cfg != null) cfg.reset_ctrl();
  endfunction

  function automatic void check_val(string tag, logic [31:0] act, logic [31:0] exp);
    if (act !== exp) begin
      mismatch_cnt++;
      `uvm_error("SCB_MISMATCH", $sformatf("[%s] actual=0x%08X expected=0x%08X", tag, act, exp))
    end else begin
      match_cnt++;
    end
  endfunction

  virtual task run_phase(uvm_phase phase);
    fork
      begin
        forever begin
          apb_seq_item apb_tr;
          apb_fifo.get(apb_tr);
          process_apb_item(apb_tr);
        end
      end
      begin
        forever begin
          spi_seq_item spi_tr;
          spi_fifo.get(spi_tr);
          process_spi_item(spi_tr);
        end
      end
    join
  endtask

  virtual task process_apb_item(apb_seq_item tr);
    bit          addr_ok;
    bit          ro_wr;
    bit          tx_ovf;
    bit          rx_udf;
    bit          exp_err;
    int unsigned exp_ws;

    int unsigned max_tx_pending;

    addr_ok        = (tr.addr <= ADDR_MAX_VALID) && (tr.addr[1:0] == 2'b00);
    ro_wr          = tr.write && (tr.addr inside {ADDR_STATUS, ADDR_RX_DATA, ADDR_IP_ID});
    max_tx_pending = shadow_ctrl[0] ? (DEF_FIFO_DEPTH + 1) : DEF_FIFO_DEPTH;
    tx_ovf         = tr.write && (tr.addr == ADDR_TX_DATA) && (tx_model_q.size() >= max_tx_pending);
    rx_udf  = !tr.write && (tr.addr == ADDR_RX_DATA) && (rx_model_q.size() == 0);
    exp_err = !addr_ok || ro_wr || tx_ovf || rx_udf;
    exp_ws  = (tr.addr inside {ADDR_TX_DATA, ADDR_RX_DATA}) ? 1 : 0;

    check_val($sformatf("APB_WS_%s_0x%02X", tr.write ? "WR" : "RD", tr.addr),
         tr.wait_cycles, exp_ws);
    check_val($sformatf("APB_ERR_%s_0x%02X", tr.write ? "WR" : "RD", tr.addr),
         {31'h0, tr.pslverr}, {31'h0, exp_err});

    if (tr.pslverr) begin
      return;
    end

    if (tr.write) begin
      case (tr.addr)
        ADDR_CTRL: begin
          shadow_ctrl = {22'h0, tr.wdata[9:0]};
          cfg.update_from_ctrl(shadow_ctrl);
        end
        ADDR_CLK_DIV: begin
          shadow_clk_div  = {16'h0, tr.wdata[15:0]};
          cfg.cur_clk_div = tr.wdata[15:0];
        end
        ADDR_INT_EN: begin
          shadow_int_en = {26'h0, tr.wdata[5:0]};
        end
        ADDR_TX_DATA: begin
          tx_model_q.push_back(tr.wdata);
        end
        ADDR_FIFO_THRESH: begin
          shadow_thresh = {20'h0, tr.wdata[11:8], 4'h0, tr.wdata[3:0]};
        end
        ADDR_CMD: begin
          if (tr.wdata[0]) tx_model_q.delete();
          if (tr.wdata[1]) rx_model_q.delete();
          if (tr.wdata[2]) reset_golden_model();
        end
        default: ;
      endcase
    end else begin
      case (tr.addr)
        ADDR_CTRL:        check_val("RD_CTRL",   tr.rdata, shadow_ctrl);
        ADDR_CLK_DIV:     check_val("RD_CLKDIV", tr.rdata, shadow_clk_div);
        ADDR_INT_EN:      check_val("RD_INTEN",  tr.rdata, shadow_int_en);
        ADDR_FIFO_THRESH: check_val("RD_THRESH", tr.rdata, shadow_thresh);
        ADDR_IP_ID:       check_val("RD_IPID",   tr.rdata, RST_IP_ID);
        ADDR_TX_DATA:     check_val("RD_TXDATA", tr.rdata, 32'h0);
        ADDR_CMD:         check_val("RD_CMD",    tr.rdata, 32'h0);
        ADDR_RX_DATA: begin
          if (rx_model_q.size() == 0) #1ns;
          if (rx_model_q.size() == 0) begin
            mismatch_cnt++;
            `uvm_error("SCB_MISMATCH", "[RD_RXDATA] Golden RX queue empty on non-error read")
          end else begin
            logic [31:0] exp_rx = rx_model_q.pop_front();
            check_val("RD_RXDATA", tr.rdata, exp_rx);
          end
        end
        default: ;
      endcase
    end
  endtask

  virtual task process_spi_item(spi_seq_item tr);
    logic [31:0] mask = tr.get_frame_mask();
    logic [31:0] exp_tx;
    logic [31:0] exp_rx;

    if (tr.premature_cs_deassert) begin
      mismatch_cnt++;
      `uvm_error("SCB_SPI_CS", $sformatf("Premature CS_N deassertion: %s", tr.convert2string()))
    end else begin
      match_cnt++;
    end

    if (tx_model_q.size() == 0) begin
      mismatch_cnt++;
      `uvm_error("SCB_SPI_UNEXP", $sformatf("Unexpected SPI frame observed: %s", tr.convert2string()))
      return;
    end

    exp_tx = tx_model_q.pop_front() & mask;
    check_val("SPI_MOSI", tr.mosi_data & mask, exp_tx);

    exp_rx = (tr.loopback ? tr.mosi_data : tr.rx_miso_data) & mask;
    if (rx_model_q.size() < DEF_FIFO_DEPTH) begin
      rx_model_q.push_back(exp_rx);
    end
  endtask

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (mismatch_cnt != 0) begin
      `uvm_error("SCB_FAIL", $sformatf("Scoreboard finished with %0d mismatches!", mismatch_cnt))
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("SCB_REPORT",
         $sformatf("Scoreboard Summary: matches=%0d, mismatches=%0d, pending_tx=%0d, pending_rx=%0d",
              match_cnt, mismatch_cnt, tx_model_q.size(), rx_model_q.size()),
         UVM_LOW)
  endfunction

endclass : apb_spi_scoreboard
`uvm_analysis_imp_decl(_apb)
`uvm_analysis_imp_decl(_spi)

class apb_spi_coverage extends uvm_component;
  `uvm_component_utils(apb_spi_coverage)

  uvm_analysis_imp_apb #(apb_seq_item, apb_spi_coverage) apb_imp;
  uvm_analysis_imp_spi #(spi_seq_item, apb_spi_coverage) spi_imp;

  apb_spi_env_cfg cfg;

  bit          s_apb_wr;
  logic [7:0]  s_apb_addr;
  logic        s_apb_err;
  int unsigned s_apb_ws;
  logic [2:0]  s_cmd_bits;

  logic [1:0]  s_spi_mode;
  logic [1:0]  s_spi_fsize;
  bit          s_spi_lsb;
  logic [1:0]  s_spi_cs;
  bit          s_spi_lb;
  logic [15:0] s_clk_div;

  logic [4:0]  s_tx_lvl;
  logic [4:0]  s_rx_lvl;
  bit          s_irq;
  bit          s_tx_ovf;
  bit          s_rx_ovf;
  bit          s_rx_udf;
  bit          s_reset_otf_hit;

  covergroup cg_apb_csr;
    option.per_instance = 1;

    cp_addr: coverpoint s_apb_addr {
      bins ctrl        = {8'h00};
      bins clk_div     = {8'h04};
      bins status      = {8'h08};
      bins int_en      = {8'h0C};
      bins int_stat    = {8'h10};
      bins tx_data     = {8'h14};
      bins rx_data     = {8'h18};
      bins ip_id       = {8'h1C};
      bins fifo_thresh = {8'h20};
      bins cmd         = {8'h24};
      bins unmapped    = {[8'h28:8'hFC]} with (item[1:0] == 2'b00);
      bins unaligned   = {[8'h01:8'hFF]} with (item[1:0] != 2'b00);
    }

    cp_dir: coverpoint s_apb_wr {
      bins rd = {1'b0};
      bins wr = {1'b1};
    }

    cp_wait_states: coverpoint s_apb_ws {
      bins ws_0           = {0};
      bins ws_1           = {1};
      illegal_bins ws_gt1 = {[2:$]};
    }

    cp_pslverr: coverpoint s_apb_err {
      bins ok  = {1'b0};
      bins err = {1'b1};
    }

    cp_cmd_ops: coverpoint s_cmd_bits iff (s_apb_wr && s_apb_addr == 8'h24) {
      bins tx_clr   = {3'b001};
      bins rx_clr   = {3'b010};
      bins soft_rst = {3'b100};
    }

    cx_addr_dir_err: cross cp_addr, cp_dir, cp_pslverr {
      ignore_bins unmapped_ok   = binsof(cp_addr.unmapped)  && binsof(cp_pslverr.ok);
      ignore_bins unaligned_ok  = binsof(cp_addr.unaligned) && binsof(cp_pslverr.ok);
      ignore_bins rw_err = (binsof(cp_addr.ctrl) || binsof(cp_addr.clk_div) ||
                 binsof(cp_addr.int_en) || binsof(cp_addr.int_stat) ||
                 binsof(cp_addr.fifo_thresh) || binsof(cp_addr.cmd)) &&
                binsof(cp_pslverr.err);
      ignore_bins ro_rd_err = (binsof(cp_addr.status) || binsof(cp_addr.ip_id)) &&
                  binsof(cp_dir.rd) && binsof(cp_pslverr.err);
      ignore_bins ro_wr_ok  = (binsof(cp_addr.status) || binsof(cp_addr.ip_id) ||
                  binsof(cp_addr.rx_data)) &&
                  binsof(cp_dir.wr) && binsof(cp_pslverr.ok);
      ignore_bins tx_rd_err = binsof(cp_addr.tx_data) && binsof(cp_dir.rd) && binsof(cp_pslverr.err);
    }
  endgroup

  covergroup cg_spi_xfer;
    option.per_instance = 1;

    cp_mode: coverpoint s_spi_mode {
      bins mode0 = {2'b00};
      bins mode1 = {2'b01};
      bins mode2 = {2'b10};
      bins mode3 = {2'b11};
    }

    cp_mode_trans: coverpoint s_spi_mode {
      bins mode_seq = (2'b00 => 2'b01 => 2'b10 => 2'b11);
    }

    cp_frame_size: coverpoint s_spi_fsize {
      bins bits_8        = {2'b00};
      bins bits_16       = {2'b01};
      bins bits_32       = {2'b10};
      bins bits_fallback = {2'b11};
    }

    cp_lsb_first: coverpoint s_spi_lsb {
      bins msb_first = {1'b0};
      bins lsb_first = {1'b1};
    }

    cp_cs_sel: coverpoint s_spi_cs {
      bins cs0 = {2'd0};
      bins cs1 = {2'd1};
      bins cs2 = {2'd2};
      bins cs3 = {2'd3};
    }

    cp_loopback: coverpoint s_spi_lb {
      bins external = {1'b0};
      bins loopback = {1'b1};
    }

    cp_clk_div: coverpoint s_clk_div {
      bins div_zero_clamp = {16'd0};
      bins div_fast       = {16'd1, 16'd2};
      bins div_med        = {[16'd3:16'd8]};
      bins div_slow       = {[16'd9:16'hFFFF]};
    }

    cx_spi_cfg: cross cp_mode, cp_frame_size, cp_lsb_first, cp_cs_sel;
  endgroup

  covergroup cg_fifo_irq;
    option.per_instance = 1;

    cp_tx_level: coverpoint s_tx_lvl {
      bins empty = {0};
      bins low   = {[1:4]};
      bins mid   = {[5:11]};
      bins high  = {[12:15]};
      bins full  = {16};
    }

    cp_rx_level: coverpoint s_rx_lvl {
      bins empty = {0};
      bins low   = {[1:4]};
      bins mid   = {[5:11]};
      bins high  = {[12:15]};
      bins full  = {16};
    }

    cp_irq_asserted: coverpoint s_irq {
      bins irq_0 = {1'b0};
      bins irq_1 = {1'b1};
    }

    cp_tx_ovf: coverpoint s_tx_ovf { bins hit = {1'b1}; }
    cp_rx_ovf: coverpoint s_rx_ovf { bins hit = {1'b1}; }
    cp_rx_udf: coverpoint s_rx_udf { bins hit = {1'b1}; }
    cp_reset_otf: coverpoint s_reset_otf_hit { bins hit = {1'b1}; }
  endgroup

  function new(string name = "apb_spi_coverage", uvm_component parent = null);
    super.new(name, parent);
    apb_imp     = new("apb_imp", this);
    spi_imp     = new("spi_imp", this);
    cg_apb_csr  = new();
    cg_spi_xfer = new();
    cg_fifo_irq = new();
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(apb_spi_env_cfg)::get(this, "", "env_cfg", cfg)) begin
      `uvm_fatal("NOCFG", "apb_spi_coverage could not find env_cfg in uvm_config_db")
    end
  endfunction

  virtual function void write_apb(apb_seq_item tr);
    s_apb_wr   = tr.write;
    s_apb_addr = tr.addr;
    s_apb_err  = tr.pslverr;
    s_apb_ws   = tr.wait_cycles;
    s_cmd_bits = tr.wdata[2:0];
    cg_apb_csr.sample();

    if (!tr.write && !tr.pslverr && tr.addr == ADDR_STATUS) begin
      s_tx_lvl = tr.rdata[12:8];
      s_rx_lvl = tr.rdata[20:16];
      s_irq    = tr.irq_snapshot;
      cg_fifo_irq.sample();
    end
    if (tr.write && tr.pslverr && tr.addr == ADDR_TX_DATA) begin
      s_tx_ovf = 1'b1;
      cg_fifo_irq.sample();
      s_tx_ovf = 1'b0;
    end
    if (!tr.write && tr.pslverr && tr.addr == ADDR_RX_DATA) begin
      s_rx_udf = 1'b1;
      cg_fifo_irq.sample();
      s_rx_udf = 1'b0;
    end
    if (!tr.write && !tr.pslverr && tr.addr == ADDR_INT_STAT) begin
      s_irq    = tr.irq_snapshot;
      s_rx_ovf = tr.rdata[IRQ_RX_OVF_BIT];
      cg_fifo_irq.sample();
      s_rx_ovf = 1'b0;
    end
  endfunction

  virtual function void write_spi(spi_seq_item tr);
    s_spi_mode  = {tr.cpol, tr.cpha};
    s_spi_fsize = tr.frame_size;
    s_spi_lsb   = tr.lsb_first;
    s_spi_cs    = tr.cs_sel;
    s_spi_lb    = tr.loopback;
    s_clk_div   = cfg.cur_clk_div;
    cg_spi_xfer.sample();
  endfunction

  virtual function void sample_reset_otf();
    s_reset_otf_hit = 1'b1;
    cg_fifo_irq.sample();
    s_reset_otf_hit = 1'b0;
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("COV_REPORT",
         $sformatf("Functional Coverage: cg_apb_csr=%.2f%%, cg_spi_xfer=%.2f%%, cg_fifo_irq=%.2f%%",
              cg_apb_csr.get_inst_coverage(),
              cg_spi_xfer.get_inst_coverage(),
              cg_fifo_irq.get_inst_coverage()),
         UVM_LOW)
  endfunction

endclass : apb_spi_coverage
class apb_spi_virtual_sequencer extends uvm_sequencer;
  `uvm_component_utils(apb_spi_virtual_sequencer)

  apb_sequencer      apb_sqr;
  spi_sequencer      spi_sqr;
  apb_spi_reg_block  reg_model;
  apb_spi_env_cfg    cfg;
  apb_spi_scoreboard scb;
  apb_spi_coverage   cov;

  function new(string name = "apb_spi_virtual_sequencer", uvm_component parent = null);
    super.new(name, parent);
  endfunction

endclass : apb_spi_virtual_sequencer
class apb_spi_env extends uvm_env;
  `uvm_component_utils(apb_spi_env)

  apb_spi_env_cfg           cfg;
  apb_agent                 apb_ag;
  spi_agent                 spi_ag;
  apb_spi_reg_block         reg_model;
  apb_reg_adapter           reg_adapter;
  uvm_reg_predictor #(apb_seq_item) reg_predictor;
  apb_spi_scoreboard        scb;
  apb_spi_coverage          cov;
  apb_spi_virtual_sequencer vsqr;

  function new(string name = "apb_spi_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(apb_spi_env_cfg)::get(this, "", "env_cfg", cfg)) begin
      cfg = apb_spi_env_cfg::type_id::create("cfg");
      uvm_config_db#(apb_spi_env_cfg)::set(this, "*", "env_cfg", cfg);
    end

    uvm_config_db#(uvm_active_passive_enum)::set(this, "apb_ag", "is_active", cfg.apb_is_active);
    uvm_config_db#(uvm_active_passive_enum)::set(this, "spi_ag", "is_active", cfg.spi_is_active);

    apb_ag = apb_agent::type_id::create("apb_ag", this);
    spi_ag = spi_agent::type_id::create("spi_ag", this);
    vsqr   = apb_spi_virtual_sequencer::type_id::create("vsqr", this);

    if (cfg.has_ral) begin
      reg_model     = apb_spi_reg_block::type_id::create("reg_model");
      reg_model.build();
      reg_adapter   = apb_reg_adapter::type_id::create("reg_adapter");
      reg_predictor = uvm_reg_predictor#(apb_seq_item)::type_id::create("reg_predictor", this);
    end

    if (cfg.has_scoreboard) scb = apb_spi_scoreboard::type_id::create("scb", this);
    if (cfg.has_coverage)   cov = apb_spi_coverage::type_id::create("cov", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);

    if (cfg.has_ral) begin
      reg_model.apb_map.set_sequencer(apb_ag.sqr, reg_adapter);
      reg_model.apb_map.set_auto_predict(0);
      reg_predictor.map     = reg_model.apb_map;
      reg_predictor.adapter = reg_adapter;
      apb_ag.apb_ap.connect(reg_predictor.bus_in);
    end

    if (cfg.has_scoreboard) begin
      apb_ag.apb_ap.connect(scb.apb_export);
      spi_ag.spi_ap.connect(scb.spi_export);
    end

    if (cfg.has_coverage) begin
      apb_ag.apb_ap.connect(cov.apb_imp);
      spi_ag.spi_ap.connect(cov.spi_imp);
    end

    vsqr.apb_sqr   = apb_ag.sqr;
    vsqr.spi_sqr   = spi_ag.sqr;
    vsqr.reg_model = reg_model;
    vsqr.cfg       = cfg;
    vsqr.scb       = scb;
    vsqr.cov       = cov;
  endfunction

endclass : apb_spi_env

class apb_spi_base_vseq extends uvm_sequence;
  `uvm_object_utils(apb_spi_base_vseq)
  `uvm_declare_p_sequencer(apb_spi_virtual_sequencer)

  function new(string name = "apb_spi_base_vseq");
    super.new(name);
  endfunction

  virtual task ral_write(uvm_reg rg, logic [31:0] val);
    uvm_status_e st;
    rg.write(st, val, UVM_FRONTDOOR, .parent(this));
    if (st != UVM_IS_OK) begin
      `uvm_error("RAL_WR", $sformatf("RAL write failed on %s", rg.get_name()))
    end
  endtask

  virtual task ral_read(uvm_reg rg, output logic [31:0] val);
    uvm_status_e st;
    uvm_reg_data_t rval;
    rg.read(st, rval, UVM_FRONTDOOR, .parent(this));
    val = rval[31:0];
    if (st != UVM_IS_OK) begin
      `uvm_error("RAL_RD", $sformatf("RAL read failed on %s", rg.get_name()))
    end
  endtask

  virtual task apb_raw_xfer(
    input  bit          wr,
    input  logic [7:0]  addr,
    input  logic [31:0] wdata,
    output logic [31:0] rdata,
    output bit          err
  );
    apb_seq_item tr = apb_seq_item::type_id::create("tr");
    start_item(tr, -1, p_sequencer.apb_sqr);
    tr.c_valid_addr.constraint_mode(0);
    tr.write = wr;
    tr.addr  = addr;
    tr.wdata = wdata;
    finish_item(tr);
    rdata = tr.rdata;
    err   = tr.pslverr;
  endtask

  virtual task wait_spi_idle(int unsigned max_polls = 2000);
    logic [31:0] st;
    for (int unsigned i = 0; i < max_polls; i++) begin
      ral_read(p_sequencer.reg_model.STATUS, st);
      if ((st[0] == 1'b0) && (st[1] == 1'b1)) return;
    end
    `uvm_error("SPI_TIMEOUT", "SPI controller stayed busy past max_polls")
  endtask

  virtual task run_spi_frame(
    input bit          cpol_v,
    input bit          cpha_v,
    input bit          lsb_v,
    input bit          lb_v,
    input logic [1:0]  cs_v,
    input logic [1:0]  fsize_v,
    input logic [15:0] div_v,
    input logic [31:0] tx_word,
    input logic [31:0] slv_miso_word
  );
    logic [31:0] ctrl_val;
    logic [31:0] rx_unused;

    ctrl_val = {22'h0, fsize_v, cs_v, 1'b1 /*AUTO_CS*/, lb_v, lsb_v, cpha_v, cpol_v, 1'b1 /*ENABLE*/};

    p_sequencer.cfg.cur_clk_div = div_v;
    p_sequencer.cfg.update_from_ctrl(ctrl_val);

    ral_write(p_sequencer.reg_model.CLK_DIV, {16'h0, div_v});
    ral_write(p_sequencer.reg_model.CTRL, ctrl_val);

    fork
      begin : apb_push
        ral_write(p_sequencer.reg_model.TX_DATA, tx_word);
      end
      begin : spi_rsp
        if (!lb_v) begin
          spi_seq_item str = spi_seq_item::type_id::create("str");
          start_item(str, -1, p_sequencer.spi_sqr);
          str.cpol       = cpol_v;
          str.cpha       = cpha_v;
          str.lsb_first  = lsb_v;
          str.frame_size = fsize_v;
          str.cs_sel     = cs_v;
          str.miso_data  = slv_miso_word;
          finish_item(str);
        end
      end
    join

    wait_spi_idle(3000);
    ral_read(p_sequencer.reg_model.RX_DATA, rx_unused);
  endtask

endclass : apb_spi_base_vseq
class apb_spi_ral_vseq extends apb_spi_base_vseq;
  `uvm_object_utils(apb_spi_ral_vseq)

  function new(string name = "apb_spi_ral_vseq");
    super.new(name);
  endfunction

  virtual task body();
    uvm_reg_hw_reset_seq  hw_rst_seq;
    uvm_reg_bit_bash_seq  bit_bash_seq;
    uvm_status_e          st;
    uvm_reg_data_t        rdata;
    logic [31:0]          rd32;

    `uvm_info("RAL_VSEQ", "Running uvm_reg_hw_reset_seq...", UVM_LOW)
    hw_rst_seq = uvm_reg_hw_reset_seq::type_id::create("hw_rst_seq");
    hw_rst_seq.model = p_sequencer.reg_model;
    hw_rst_seq.start(null);

    `uvm_info("RAL_VSEQ", "Running uvm_reg_bit_bash_seq...", UVM_LOW)
    bit_bash_seq = uvm_reg_bit_bash_seq::type_id::create("bit_bash_seq");
    bit_bash_seq.model = p_sequencer.reg_model;
    bit_bash_seq.start(null);

    ral_write(p_sequencer.reg_model.CMD, 32'h0000_0004);

    p_sequencer.reg_model.IP_ID.write(st, 32'hDEAD_BEEF, UVM_FRONTDOOR, .parent(this));
    if (st != UVM_NOT_OK) begin
      `uvm_error("RAL_RO", "Expected UVM_NOT_OK when writing RO IP_ID")
    end
    p_sequencer.reg_model.IP_ID.read(st, rdata, UVM_FRONTDOOR, .parent(this));
    if (rdata !== 32'h5350_4901) begin
      `uvm_error("RAL_RO", $sformatf("IP_ID corrupted: 0x%08X", rdata))
    end

    run_spi_frame(1'b0, 1'b0, 1'b0, 1'b1, 2'd0, 2'b00, 16'd1, 32'h0000_00A5, 32'h0);
    ral_read(p_sequencer.reg_model.INT_STAT, rd32);
    if (!rd32[IRQ_XFER_DONE_BIT]) begin
      `uvm_error("RAL_W1C", "Expected XFER_DONE_IS to be set after SPI frame")
    end
    ral_write(p_sequencer.reg_model.INT_STAT, (32'h1 << IRQ_XFER_DONE_BIT));
    ral_read(p_sequencer.reg_model.INT_STAT, rd32);
    if (rd32[IRQ_XFER_DONE_BIT]) begin
      `uvm_error("RAL_W1C", "W1C failed to clear INT_STAT[5] (XFER_DONE_IS)")
    end
    ral_write(p_sequencer.reg_model.INT_STAT, 32'h0000_003F);
  endtask

endclass : apb_spi_ral_vseq
class apb_spi_rand_vseq extends apb_spi_base_vseq;
  `uvm_object_utils(apb_spi_rand_vseq)

  rand int unsigned num_xfers;
  constraint c_num { soft num_xfers == 80; }

  function new(string name = "apb_spi_rand_vseq");
    super.new(name);
  endfunction

  virtual task body();
    for (int unsigned i = 0; i < num_xfers; i++) begin
      bit          cpol_v;
      bit          cpha_v;
      bit          lsb_v;
      bit          lb_v;
      logic [1:0]  cs_v;
      logic [1:0]  fsize_v;
      logic [15:0] div_v;
      logic [31:0] tx_w;
      logic [31:0] slv_w;

      if (!std::randomize(cpol_v, cpha_v, lsb_v, lb_v, cs_v, fsize_v, div_v, tx_w, slv_w) with {
        div_v inside {16'd0, 16'd1, 16'd2, 16'd3, 16'd5, 16'd9};
        lb_v dist {1'b0 := 75, 1'b1 := 25};
      }) begin
        `uvm_fatal("RANDFAIL", "std::randomize failed in apb_spi_rand_vseq")
      end

      run_spi_frame(cpol_v, cpha_v, lsb_v, lb_v, cs_v, fsize_v, div_v, tx_w, slv_w);
    end
  endtask

endclass : apb_spi_rand_vseq
class apb_spi_fifo_stress_vseq extends apb_spi_base_vseq;
  `uvm_object_utils(apb_spi_fifo_stress_vseq)

  function new(string name = "apb_spi_fifo_stress_vseq");
    super.new(name);
  endfunction

  virtual task body();
    logic [31:0] rd;
    bit          err;

    ral_write(p_sequencer.reg_model.CMD, 32'h0000_0004);
    p_sequencer.cfg.reset_ctrl();

    ral_write(p_sequencer.reg_model.CLK_DIV, 32'd1);
    ral_write(p_sequencer.reg_model.CTRL, 32'h0000_0030);
    p_sequencer.cfg.update_from_ctrl(32'h0000_0030);

    for (int i = 0; i < 16; i++) begin
      ral_write(p_sequencer.reg_model.TX_DATA, 32'h0000_00A0 + i);
      ral_read(p_sequencer.reg_model.STATUS, rd);
      if (rd[12:8] != (i + 1)) begin
        `uvm_error("FIFO_STRESS", $sformatf("TX_LEVEL mismatch: got=%0d exp=%0d", rd[12:8], i + 1))
      end
      if (rd[2] != (i == 15)) begin
        `uvm_error("FIFO_STRESS", $sformatf("TX_FULL mismatch at entry %0d: got=%0b", i + 1, rd[2]))
      end
    end

    apb_raw_xfer(1'b1, ADDR_TX_DATA, 32'h0000_00EE, rd, err);
    if (!err) `uvm_error("FIFO_STRESS", "Expected PSLVERR on TX FIFO overflow")

    apb_raw_xfer(1'b0, ADDR_RX_DATA, 32'h0, rd, err);
    if (!err) `uvm_error("FIFO_STRESS", "Expected PSLVERR on RX FIFO underflow")

    ral_write(p_sequencer.reg_model.CTRL, 32'h0000_0031);
    p_sequencer.cfg.update_from_ctrl(32'h0000_0031);

    do begin
      ral_read(p_sequencer.reg_model.STATUS, rd);
    end while (rd[2] == 1'b1);
    ral_write(p_sequencer.reg_model.TX_DATA, 32'h0000_00DD);

    wait_spi_idle(4000);

    ral_read(p_sequencer.reg_model.INT_STAT, rd);
    if (!rd[IRQ_RX_FULL_BIT] || !rd[IRQ_RX_OVF_BIT]) begin
      `uvm_error("FIFO_STRESS", $sformatf("Expected RX_FULL_IS & RX_OVF_IS, got INT_STAT=0x%02X", rd[5:0]))
    end

    for (int i = 0; i < 16; i++) begin
      ral_read(p_sequencer.reg_model.RX_DATA, rd);
      if (i inside {1, 7, 12}) begin
        ral_read(p_sequencer.reg_model.STATUS, rd);
      end
    end

    ral_write(p_sequencer.reg_model.INT_STAT, 32'h0000_003F);
    ral_write(p_sequencer.reg_model.CMD, 32'h0000_0001); // TX_FIFO_CLR
    ral_write(p_sequencer.reg_model.CMD, 32'h0000_0002); // RX_FIFO_CLR
  endtask

endclass : apb_spi_fifo_stress_vseq
class apb_spi_err_vseq extends apb_spi_base_vseq;
  `uvm_object_utils(apb_spi_err_vseq)

  function new(string name = "apb_spi_err_vseq");
    super.new(name);
  endfunction

  virtual task body();
    logic [31:0] rd;
    bit          err;
    logic [7:0]  bad_addrs[6] = '{8'h28, 8'h40, 8'hFC, 8'h01, 8'h02, 8'h16};

    foreach (bad_addrs[i]) begin
      apb_raw_xfer(1'b1, bad_addrs[i], 32'hDEAD_BEEF, rd, err);
      if (!err) `uvm_error("ERR_VSEQ", $sformatf("Missing PSLVERR on bad write 0x%02X", bad_addrs[i]))
      apb_raw_xfer(1'b0, bad_addrs[i], 32'h0, rd, err);
      if (!err) `uvm_error("ERR_VSEQ", $sformatf("Missing PSLVERR on bad read 0x%02X", bad_addrs[i]))
    end

    apb_raw_xfer(1'b1, ADDR_STATUS,  32'hFFFF_FFFF, rd, err);
    if (!err) `uvm_error("ERR_VSEQ", "Missing PSLVERR on STATUS write")
    apb_raw_xfer(1'b1, ADDR_RX_DATA, 32'hFFFF_FFFF, rd, err);
    if (!err) `uvm_error("ERR_VSEQ", "Missing PSLVERR on RX_DATA write")
    apb_raw_xfer(1'b1, ADDR_IP_ID,   32'hFFFF_FFFF, rd, err);
    if (!err) `uvm_error("ERR_VSEQ", "Missing PSLVERR on IP_ID write")

    ral_write(p_sequencer.reg_model.CMD, 32'h0000_0002);
    apb_raw_xfer(1'b0, ADDR_RX_DATA, 32'h0, rd, err);
    if (!err) `uvm_error("ERR_VSEQ", "Missing PSLVERR on empty RX_DATA read")
    ral_write(p_sequencer.reg_model.INT_STAT, 32'h0000_003F);
  endtask

endclass : apb_spi_err_vseq
class apb_spi_reset_otf_vseq extends apb_spi_base_vseq;
  `uvm_object_utils(apb_spi_reset_otf_vseq)

  virtual reset_if rst_vif;

  function new(string name = "apb_spi_reset_otf_vseq");
    super.new(name);
  endfunction

  virtual task body();
    logic [31:0] rd;

    if (!uvm_config_db#(virtual reset_if)::get(null, "", "reset_vif", rst_vif)) begin
      `uvm_fatal("NORSTVIF", "apb_spi_reset_otf_vseq could not get reset_vif")
    end

    ral_write(p_sequencer.reg_model.CLK_DIV, 32'd4);
    ral_write(p_sequencer.reg_model.CTRL, 32'h0000_0231); // 32b loopback enable
    p_sequencer.cfg.cur_clk_div = 16'd4;
    p_sequencer.cfg.update_from_ctrl(32'h0000_0231);
    ral_write(p_sequencer.reg_model.TX_DATA, 32'hDEAD_BEEF);
    #200ns;
    p_sequencer.cfg.soft_rst_active = 1'b1;
    ral_write(p_sequencer.reg_model.CMD, 32'h0000_0004); // SOFT_RST mid-frame
    #20ns;
    p_sequencer.cfg.soft_rst_active = 1'b0;
    p_sequencer.reg_model.reset();
    ral_read(p_sequencer.reg_model.CLK_DIV, rd);
    if (rd !== RST_CLK_DIV) begin
      `uvm_error("RST_OTF", $sformatf("Post-SOFT_RST CLK_DIV mismatch: 0x%08X", rd))
    end

    ral_write(p_sequencer.reg_model.CLK_DIV, 32'd4);
    ral_write(p_sequencer.reg_model.CTRL, 32'h0000_0231);
    p_sequencer.cfg.cur_clk_div = 16'd4;
    p_sequencer.cfg.update_from_ctrl(32'h0000_0231);
    ral_write(p_sequencer.reg_model.TX_DATA, 32'hCAFE_1234);
    #250ns;

    rst_vif.pulse_reset(6);
    p_sequencer.reg_model.reset();
    if (p_sequencer.scb != null) p_sequencer.scb.reset_golden_model();
    if (p_sequencer.cov != null) p_sequencer.cov.sample_reset_otf();

    run_spi_frame(1'b0, 1'b0, 1'b0, 1'b0, 2'd0, 2'b01, 16'd1, 32'h0000_4321, 32'h0000_8765);
  endtask

endclass : apb_spi_reset_otf_vseq
class apb_spi_cov_closure_vseq extends apb_spi_base_vseq;
  `uvm_object_utils(apb_spi_cov_closure_vseq)

  function new(string name = "apb_spi_cov_closure_vseq");
    super.new(name);
  endfunction

  virtual task body();
    apb_spi_ral_vseq         ral_seq;
    apb_spi_fifo_stress_vseq fifo_seq;
    apb_spi_err_vseq         err_seq;
    apb_spi_reset_otf_vseq   rst_seq;
    logic [15:0]             divs[4] = '{16'd0, 16'd1, 16'd4, 16'd10};

    ral_seq  = apb_spi_ral_vseq::type_id::create("ral_seq");
    fifo_seq = apb_spi_fifo_stress_vseq::type_id::create("fifo_seq");
    err_seq  = apb_spi_err_vseq::type_id::create("err_seq");
    rst_seq  = apb_spi_reset_otf_vseq::type_id::create("rst_seq");

    ral_seq.start(p_sequencer);
    fifo_seq.start(p_sequencer);
    err_seq.start(p_sequencer);
    rst_seq.start(p_sequencer);

    for (int m = 0; m < 4; m++) begin
      for (int f = 0; f < 4; f++) begin
        for (int l = 0; l < 2; l++) begin
          for (int c = 0; c < 4; c++) begin
            bit          lb  = ((m + f + l + c) % 4 == 0);
            logic [15:0] dv  = divs[(m + f + c) % 4];
            logic [31:0] txw = 32'hA500_0000 ^ (m << 20) ^ (f << 12) ^ (l << 8) ^ (c << 4) ^ 32'h1357_2468;
            logic [31:0] slv = 32'h5A00_0000 ^ (m << 16) ^ (f << 8)  ^ (c << 2) ^ 32'h9BDF_0246;
            run_spi_frame(m[1], m[0], l[0], lb, c[1:0], f[1:0], dv, txw, slv);
          end
        end
      end
    end

    ral_write(p_sequencer.reg_model.INT_EN, 32'h0000_003F);
    for (int m = 0; m < 4; m++) begin
      run_spi_frame(m[1], m[0], 1'b0, 1'b1, 2'd0, 2'b00, 16'd1, 32'h0000_00A0 + m, 32'h0);
    end
    ral_write(p_sequencer.reg_model.INT_STAT, 32'h0000_003F);
    ral_write(p_sequencer.reg_model.INT_EN, 32'h0000_0000);

    begin
      logic [31:0] rd_unused;
      ral_read(p_sequencer.reg_model.TX_DATA, rd_unused);
      ral_read(p_sequencer.reg_model.CMD,     rd_unused);
      ral_read(p_sequencer.reg_model.CTRL,    rd_unused);
      ral_read(p_sequencer.reg_model.FIFO_THRESH, rd_unused);
    end
  endtask

endclass : apb_spi_cov_closure_vseq

class apb_spi_base_test extends uvm_test;
  `uvm_component_utils(apb_spi_base_test)

  apb_spi_env     env;
  apb_spi_env_cfg cfg;

  function new(string name = "apb_spi_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    cfg = apb_spi_env_cfg::type_id::create("cfg");
    cfg.apb_is_active  = UVM_ACTIVE;
    cfg.spi_is_active  = UVM_ACTIVE;
    cfg.has_scoreboard = 1'b1;
    cfg.has_coverage   = 1'b1;
    cfg.has_ral        = 1'b1;
    uvm_config_db#(apb_spi_env_cfg)::set(this, "*", "env_cfg", cfg);

    env = apb_spi_env::type_id::create("env", this);
  endfunction

  virtual function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    uvm_top.print_topology();
  endfunction

  virtual function void report_phase(uvm_phase phase);
    uvm_report_server srv = uvm_report_server::get_server();
    super.report_phase(phase);
    if (srv.get_severity_count(UVM_FATAL) == 0 &&
      srv.get_severity_count(UVM_ERROR) == 0) begin
      `uvm_info("TEST_PASS", $sformatf("*** %s PASSED ***", get_type_name()), UVM_NONE)
    end else begin
      `uvm_error("TEST_FAIL", $sformatf("*** %s FAILED (errors=%0d fatals=%0d) ***",
                       get_type_name(),
                       srv.get_severity_count(UVM_ERROR),
                       srv.get_severity_count(UVM_FATAL)))
    end
  endfunction

endclass : apb_spi_base_test
class apb_spi_smoke_test extends apb_spi_base_test;
  `uvm_component_utils(apb_spi_smoke_test)

  function new(string name = "apb_spi_smoke_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task run_phase(uvm_phase phase);
    apb_spi_rand_vseq rseq;
    phase.raise_objection(this);
    rseq = apb_spi_rand_vseq::type_id::create("rseq");
    if (!rseq.randomize() with { num_xfers == 8; }) begin
      `uvm_fatal("RANDFAIL", "Smoke randomize failed")
    end
    rseq.start(env.vsqr);
    #100ns;
    phase.drop_objection(this);
  endtask

endclass : apb_spi_smoke_test
class apb_spi_ral_test extends apb_spi_base_test;
  `uvm_component_utils(apb_spi_ral_test)

  function new(string name = "apb_spi_ral_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task run_phase(uvm_phase phase);
    apb_spi_ral_vseq vseq;
    phase.raise_objection(this);
    vseq = apb_spi_ral_vseq::type_id::create("vseq");
    vseq.start(env.vsqr);
    #100ns;
    phase.drop_objection(this);
  endtask

endclass : apb_spi_ral_test
class apb_spi_rand_test extends apb_spi_base_test;
  `uvm_component_utils(apb_spi_rand_test)

  function new(string name = "apb_spi_rand_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task run_phase(uvm_phase phase);
    apb_spi_rand_vseq vseq;
    phase.raise_objection(this);
    vseq = apb_spi_rand_vseq::type_id::create("vseq");
    if (!vseq.randomize() with { num_xfers == 80; }) begin
      `uvm_fatal("RANDFAIL", "apb_spi_rand_test randomize failed")
    end
    vseq.start(env.vsqr);
    #100ns;
    phase.drop_objection(this);
  endtask

endclass : apb_spi_rand_test
class apb_spi_fifo_stress_test extends apb_spi_base_test;
  `uvm_component_utils(apb_spi_fifo_stress_test)

  function new(string name = "apb_spi_fifo_stress_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task run_phase(uvm_phase phase);
    apb_spi_fifo_stress_vseq vseq;
    phase.raise_objection(this);
    vseq = apb_spi_fifo_stress_vseq::type_id::create("vseq");
    vseq.start(env.vsqr);
    #100ns;
    phase.drop_objection(this);
  endtask

endclass : apb_spi_fifo_stress_test
class apb_spi_err_test extends apb_spi_base_test;
  `uvm_component_utils(apb_spi_err_test)

  function new(string name = "apb_spi_err_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task run_phase(uvm_phase phase);
    apb_spi_err_vseq vseq;
    phase.raise_objection(this);
    vseq = apb_spi_err_vseq::type_id::create("vseq");
    vseq.start(env.vsqr);
    #100ns;
    phase.drop_objection(this);
  endtask

endclass : apb_spi_err_test
class apb_spi_reset_otf_test extends apb_spi_base_test;
  `uvm_component_utils(apb_spi_reset_otf_test)

  function new(string name = "apb_spi_reset_otf_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task run_phase(uvm_phase phase);
    apb_spi_reset_otf_vseq vseq;
    phase.raise_objection(this);
    vseq = apb_spi_reset_otf_vseq::type_id::create("vseq");
    vseq.start(env.vsqr);
    #100ns;
    phase.drop_objection(this);
  endtask

endclass : apb_spi_reset_otf_test
class apb_spi_cov_closure_test extends apb_spi_base_test;
  `uvm_component_utils(apb_spi_cov_closure_test)

  function new(string name = "apb_spi_cov_closure_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task run_phase(uvm_phase phase);
    apb_spi_cov_closure_vseq vseq;
    phase.raise_objection(this);
    vseq = apb_spi_cov_closure_vseq::type_id::create("vseq");
    vseq.start(env.vsqr);
    #100ns;
    phase.drop_objection(this);
  endtask

endclass : apb_spi_cov_closure_test
class apb_spi_full_reg_test extends apb_spi_base_test;
  `uvm_component_utils(apb_spi_full_reg_test)

  function new(string name = "apb_spi_full_reg_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task run_phase(uvm_phase phase);
    apb_spi_cov_closure_vseq cov_seq;
    apb_spi_rand_vseq        rand_seq;

    phase.raise_objection(this);
    cov_seq  = apb_spi_cov_closure_vseq::type_id::create("cov_seq");
    rand_seq = apb_spi_rand_vseq::type_id::create("rand_seq");
    if (!rand_seq.randomize() with { num_xfers == 80; }) begin
      `uvm_fatal("RANDFAIL", "apb_spi_full_reg_test randomize failed")
    end

    cov_seq.start(env.vsqr);
    rand_seq.start(env.vsqr);
    #200ns;
    phase.drop_objection(this);
  endtask

endclass : apb_spi_full_reg_test

endpackage : apb_spi_tb_pkg
module tb_uvm_top;
  import uvm_pkg::*;
    `include "uvm_macros.svh"
  import apb_spi_pkg::*;
  import apb_spi_agents_pkg::*;
  import apb_spi_reg_pkg::*;
  import apb_spi_tb_pkg::*;

  logic pclk;
  logic presetn;

  initial begin
    pclk = 1'b0;
    forever #5ns pclk = ~pclk;
  end

  reset_if                         u_rst_if (pclk, presetn);
  apb_if #(.ADDR_WIDTH(8))         u_apb_if (pclk, presetn);
  spi_if #(.NUM_CS(4))             u_spi_if (pclk, presetn);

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

  initial begin
    u_rst_if.pulse_reset(5);
  end

  initial begin
    uvm_config_db#(virtual apb_if.mst_mp)::set(null, "uvm_test_top.env.apb_ag.drv", "apb_mst_vif", u_apb_if.mst_mp);
    uvm_config_db#(virtual apb_if.mon_mp)::set(null, "uvm_test_top.env.apb_ag.mon", "apb_mon_vif", u_apb_if.mon_mp);
    uvm_config_db#(virtual spi_if.slv_mp)::set(null, "uvm_test_top.env.spi_ag.drv", "spi_slv_vif", u_spi_if.slv_mp);
    uvm_config_db#(virtual spi_if.mon_mp)::set(null, "uvm_test_top.env.spi_ag.mon", "spi_mon_vif", u_spi_if.mon_mp);
    uvm_config_db#(virtual reset_if)::set     (null, "*",                            "reset_vif",   u_rst_if);

    run_test("apb_spi_full_reg_test");
  end

bind apb_spi_master apb_spi_sva #(
  .FIFO_DEPTH (FIFO_DEPTH),
  .NUM_CS     (NUM_CS),
  .ADDR_WIDTH (ADDR_WIDTH)
) u_apb_spi_sva (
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
  .spi_busy       (spi_busy),
  .cpol           (ctrl_q[1]),
  .cpha           (ctrl_q[2]),
  .auto_cs        (ctrl_q[5]),
  .tx_count       (tx_count),
  .rx_count       (rx_count),
  .tx_empty       (tx_empty),
  .tx_full_eff    (tx_full_effective),
  .rx_empty       (rx_empty),
  .rx_full        (rx_full),
  .int_en         (int_en_q),
  .int_stat       (int_stat_q),
  .cmd_tx_clr     (cmd_tx_clr_q),
  .cmd_rx_clr     (cmd_rx_clr_q),
  .cmd_soft_rst   (cmd_soft_rst_q),
  .hw_irq_set     ({xfer_done_pulse,
           (apb_fire && rx_udf_access),
`ifdef BUG_8
           1'b0,
`else
           rx_ovf_pulse,
`endif
           (apb_fire && tx_ovf_access),
           rx_became_full,
           tx_became_empty}),
  .sva_eval_cnt_o (),
  .sva_err_cnt_o  ()
);

endmodule : tb_uvm_top
