# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../validation/procedures/library/core/fetch/pu_riscv_if_unit_procedures_pkg.vhd ../../../../../../../validation/procedures/library/core/fetch/pu_riscv_if_unit_verilog.vhd ../../../../../../../validation/procedures/application/core/fetch/pu_riscv_if_unit_testbench.vhd
vlog -sv ../../../../../../../model/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../model/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../model/verilog/core/fetch/pu_riscv_if.sv
