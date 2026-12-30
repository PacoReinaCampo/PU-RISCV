# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../verification/procedures/library/memory/pu_riscv_ram_1r1w_procedures_pkg.vhd ../../../../../../../verification/procedures/application/memory/pu_riscv_ram_1r1w_testbench.vhd
vlog -sv ../../../../../../../rtl/verilog/memory/pu_riscv_ram_1r1w_generic.sv ../../../../../../../rtl/verilog/memory/pu_riscv_ram_1r1w.sv
