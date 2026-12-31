# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../model/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../model/vhdl/memory/pu_riscv_ram_queue.vhd
vlog -sv +define+PU_RISCV_VHDL ../../../../../../../validation/classes/library/memory/pu_riscv_ram_queue_classes.sv ../../../../../../../validation/classes/application/memory/pu_riscv_ram_queue_testbench.sv
