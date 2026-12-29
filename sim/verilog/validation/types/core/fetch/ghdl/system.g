# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../validation/types/library/core/fetch/pu_riscv_if_unit_types_pkg.vhd ../../../../../../../validation/types/library/core/fetch/pu_riscv_if_unit_verilog.vhd ../../../../../../../validation/types/application/core/fetch/pu_riscv_if_unit_testbench.vhd
vlog -sv ../../../../../../../rtl/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../rtl/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../rtl/verilog/core/fetch/pu_riscv_if.sv
