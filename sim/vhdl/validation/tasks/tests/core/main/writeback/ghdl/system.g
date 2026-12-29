# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../../../rtl/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../../../rtl/vhdl/pkg/core/peripheral_biu_vhdl_pkg.vhd ../../../../../../../../../rtl/vhdl/pkg/core/pu_riscv_vhdl_pkg.vhd ../../../../../../../../../rtl/vhdl/core/main/pu_riscv_writeback.vhd
vlog -sv +incdir+../../../../../../../../../validation/tasks/library/core/main +define+PU_RISCV_VHDL +define+PU_RISCV_MSIM_VHDL ../../../../../../../../../validation/tasks/application/core/main/pu_riscv_writeback_unit_testbench.sv
