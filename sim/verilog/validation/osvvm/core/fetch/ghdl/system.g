# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../validation/osvvm/library/core/fetch/pu_riscv_if_unit_osvvm_pkg.vhd ../../../../../../../validation/osvvm/library/core/fetch/pu_riscv_if_unit_verilog.vhd ../../../../../../../validation/osvvm/application/core/fetch/pu_riscv_if_unit_testbench.vhd
vlog -sv ../../../../../../../model/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../model/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../model/verilog/core/fetch/pu_riscv_if.sv
