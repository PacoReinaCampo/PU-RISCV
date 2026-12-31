# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../../../model/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../../../model/vhdl/pkg/core/peripheral_biu_vhdl_pkg.vhd ../../../../../../../../../model/vhdl/pkg/core/pu_riscv_vhdl_pkg.vhd ../../../../../../../../../model/vhdl/core/cache/pu_riscv_dext.vhd
vlog -sv +incdir+../../../../../../../../../validation/tasks/library/core/cache +define+PU_RISCV_VHDL +define+PU_RISCV_MSIM_VHDL ../../../../../../../../../validation/tasks/application/core/cache/pu_riscv_dext_unit_testbench.sv
