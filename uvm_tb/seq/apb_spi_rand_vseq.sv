// =============================================================================
// Class: apb_spi_rand_vseq
// Description: Constrained-random virtual sequence exercising all 4 SPI modes,
//              8/16/32-bit widths, MSB/LSB-first, loopback/external, CS 0..3,
//              and varied SCLK dividers.
// =============================================================================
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
