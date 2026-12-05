// =============================================================================
// Class: apb_spi_base_test
// Description: Base UVM 1.2 Test instantiating apb_spi_env and configuration,
//              printing topology, and checking zero UVM_ERROR/UVM_FATAL.
// =============================================================================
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
