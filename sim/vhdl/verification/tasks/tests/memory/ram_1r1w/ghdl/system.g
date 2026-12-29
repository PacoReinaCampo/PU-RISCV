# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../../rtl/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../../rtl/vhdl/memory/pu_riscv_ram_1r1w_generic.vhd ../../../../../../../../rtl/vhdl/memory/pu_riscv_ram_1r1w.vhd
vlog -sv +incdir+../../../../../../../../verification/tasks/library/memory +define+PU_RISCV_VHDL ../../../../../../../../verification/tasks/application/memory/pu_riscv_ram_1r1w_testbench.sv
