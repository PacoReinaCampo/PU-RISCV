# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../model/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../model/vhdl/memory/pu_riscv_ram_1r1w_generic.vhd ../../../../../../../model/vhdl/memory/pu_riscv_ram_1r1w.vhd
vlog -sv +define+PU_RISCV_VHDL ../../../../../../../validation/classes/library/memory/pu_riscv_ram_1r1w_classes.sv ../../../../../../../validation/classes/application/memory/pu_riscv_ram_1r1w_testbench.sv
