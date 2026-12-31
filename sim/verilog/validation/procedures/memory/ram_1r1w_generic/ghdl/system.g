# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../validation/procedures/library/memory/pu_riscv_ram_1r1w_generic_procedures_pkg.vhd ../../../../../../../validation/procedures/application/memory/pu_riscv_ram_1r1w_generic_testbench.vhd
vlog -sv ../../../../../../../model/verilog/memory/pu_riscv_ram_1r1w_generic.sv
