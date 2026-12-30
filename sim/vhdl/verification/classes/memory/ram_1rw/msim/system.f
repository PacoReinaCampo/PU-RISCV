# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../rtl/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../rtl/vhdl/memory/pu_riscv_ram_1rw_generic.vhd ../../../../../../../rtl/vhdl/memory/pu_riscv_ram_1rw.vhd
vlog -sv +define+PU_RISCV_VHDL ../../../../../../../verification/classes/library/memory/pu_riscv_ram_1rw_classes.sv ../../../../../../../verification/classes/application/memory/pu_riscv_ram_1rw_testbench.sv
