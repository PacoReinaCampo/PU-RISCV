# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../../model/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../../model/vhdl/memory/pu_riscv_ram_queue.vhd
vlog -sv +incdir+../../../../../../../../validation/tasks/library/memory +define+PU_RISCV_VHDL ../../../../../../../../validation/tasks/application/memory/pu_riscv_ram_queue_testbench.sv
