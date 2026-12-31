# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../../../model/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../../../model/vhdl/pkg/core/peripheral_biu_vhdl_pkg.vhd ../../../../../../../../../model/vhdl/pkg/core/pu_riscv_vhdl_pkg.vhd ../../../../../../../../../model/vhdl/core/fetch/pu_riscv_if.vhd
vlog -sv +incdir+../../../../../../../../../validation/tasks/library/core/fetch +define+PU_RISCV_VHDL +define+PU_RISCV_MSIM_VHDL ../../../../../../../../../validation/tasks/application/core/fetch/pu_riscv_if_unit_testbench.sv
