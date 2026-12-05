// =============================================================================
// Class: apb_spi_env
// Description: Top-level UVM 1.2 Verification Environment instantiating APB/SPI
//              agents, RAL block, explicit predictor, scoreboard, coverage,
//              and virtual sequencer.
// =============================================================================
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
