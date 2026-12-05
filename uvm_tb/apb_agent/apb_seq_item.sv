// =============================================================================
// Class: apb_seq_item
// Description: APB3 bus transaction sequence item used by apb_driver,
//              apb_monitor, apb_reg_adapter, scoreboard, and coverage.
// =============================================================================
class apb_seq_item extends uvm_sequence_item;

    rand bit          write;
    rand logic [7:0]  addr;
    rand logic [31:0] wdata;

    // Sampled response fields
    logic [31:0]      rdata;
    logic             pslverr;
    int unsigned      wait_cycles;
    logic             irq_snapshot;

    // Soft constraints for valid aligned CSR accesses (overridable in err_vseq)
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
