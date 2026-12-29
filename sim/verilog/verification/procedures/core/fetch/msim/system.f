# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../verification/procedures/library/core/fetch/pu_riscv_if_unit_procedures_pkg.vhd ../../../../../../../verification/procedures/library/core/fetch/pu_riscv_if_unit_verilog.vhd ../../../../../../../verification/procedures/application/core/fetch/pu_riscv_if_unit_testbench.vhd
vlog -sv ../../../../../../../rtl/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../rtl/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../rtl/verilog/core/fetch/pu_riscv_if.sv
