# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../rtl/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../rtl/vhdl/memory/pu_riscv_ram_queue.vhd
vlog -sv +define+PU_RISCV_VHDL ../../../../../../../verification/classes/library/memory/pu_riscv_ram_queue_classes.sv ../../../../../../../verification/classes/application/memory/pu_riscv_ram_queue_testbench.sv
