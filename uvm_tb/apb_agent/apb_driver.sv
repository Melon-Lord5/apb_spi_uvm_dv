// =============================================================================
// Class: apb_driver
// Description: Active APB3 Master UVM Driver using clocking blocks with
//              mid-transaction reset-on-the-fly safety.
// =============================================================================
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
                // SETUP phase
                vif.mst_cb.psel    <= 1'b1;
                vif.mst_cb.penable <= 1'b0;
                vif.mst_cb.pwrite  <= req.write;
                vif.mst_cb.paddr   <= req.addr;
                vif.mst_cb.pwdata  <= req.write ? req.wdata : 32'h0;
                @(vif.mst_cb);

                // ACCESS phase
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

                // Return to IDLE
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
