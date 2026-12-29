# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../../../rtl/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../../../rtl/vhdl/pkg/core/peripheral_biu_vhdl_pkg.vhd ../../../../../../../../../rtl/vhdl/pkg/core/pu_riscv_vhdl_pkg.vhd ../../../../../../../../../rtl/vhdl/core/memory/pu_riscv_pmachk.vhd
vlog -sv +incdir+../../../../../../../../../validation/tasks/library/core/memory +define+PU_RISCV_VHDL +define+PU_RISCV_MSIM_VHDL ../../../../../../../../../validation/tasks/application/core/memory/pu_riscv_pmachk_unit_testbench.sv
