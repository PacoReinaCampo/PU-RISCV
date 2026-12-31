# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../validation/procedures/library/memory/pu_riscv_ram_queue_procedures_pkg.vhd ../../../../../../../validation/procedures/application/memory/pu_riscv_ram_queue_testbench.vhd
vlog -sv ../../../../../../../model/verilog/memory/pu_riscv_ram_queue.sv
