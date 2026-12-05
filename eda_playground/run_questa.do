# =============================================================================
# Mentor QuestaSim / Riviera-PRO UVM 1.2 + Coverage Run Script
# =============================================================================
vlib work
vlog +acc -sv +cover=bcfst -f eda_playground/uvm_files.f
vsim -c -voptargs="+acc" -coverage tb_uvm_top +UVM_TESTNAME=apb_spi_full_reg_test +UVM_VERBOSITY=UVM_MEDIUM -do "onfinish stop; coverage save -onexit cov.ucdb; run -all; coverage report -detail -cvg -assert -codeAll -output cov_report.txt; quit -f"
