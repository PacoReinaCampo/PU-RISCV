# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../validation/types/library/core/decode/pu_riscv_id_unit_types_pkg.vhd ../../../../../../../validation/types/library/core/decode/pu_riscv_id_unit_verilog.vhd ../../../../../../../validation/types/application/core/decode/pu_riscv_id_unit_testbench.vhd
vlog -sv ../../../../../../../model/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../model/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../model/verilog/core/decode/pu_riscv_id.sv
