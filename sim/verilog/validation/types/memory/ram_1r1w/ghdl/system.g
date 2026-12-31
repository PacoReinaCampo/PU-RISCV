# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../validation/types/library/memory/pu_riscv_ram_1r1w_types_pkg.vhd ../../../../../../../validation/types/application/memory/pu_riscv_ram_1r1w_testbench.vhd
vlog -sv ../../../../../../../model/verilog/memory/pu_riscv_ram_1r1w_generic.sv ../../../../../../../model/verilog/memory/pu_riscv_ram_1r1w.sv
