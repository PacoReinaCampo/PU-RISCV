# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../verification/types/library/core/decode/pu_riscv_id_unit_types_pkg.vhd ../../../../../../../verification/types/library/core/decode/pu_riscv_id_unit_verilog.vhd ../../../../../../../verification/types/application/core/decode/pu_riscv_id_unit_testbench.vhd
vlog -sv ../../../../../../../rtl/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../rtl/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../rtl/verilog/core/decode/pu_riscv_id.sv
