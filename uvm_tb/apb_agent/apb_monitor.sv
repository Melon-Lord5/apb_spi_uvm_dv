// =============================================================================
// Class: apb_monitor
// Description: Passive APB3 Bus Monitor sampling completed ACCESS transfers
//              via mon_cb and broadcasting apb_seq_item on apb_ap.
// =============================================================================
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
