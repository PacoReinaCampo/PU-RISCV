# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../model/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../model/vhdl/memory/pu_riscv_ram_1rw_generic.vhd ../../../../../../../model/vhdl/memory/pu_riscv_ram_1rw.vhd
vlog -sv +define+PU_RISCV_VHDL ../../../../../../../validation/classes/library/memory/pu_riscv_ram_1rw_classes.sv ../../../../../../../validation/classes/application/memory/pu_riscv_ram_1rw_testbench.sv
