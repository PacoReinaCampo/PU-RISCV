# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../../../rtl/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../../../rtl/vhdl/pkg/core/peripheral_biu_vhdl_pkg.vhd ../../../../../../../../../rtl/vhdl/pkg/core/pu_riscv_vhdl_pkg.vhd ../../../../../../../../../rtl/vhdl/core/decode/pu_riscv_id.vhd
vlog -sv +incdir+../../../../../../../../../verification/tasks/library/core/decode +define+PU_RISCV_VHDL +define+PU_RISCV_MSIM_VHDL ../../../../../../../../../verification/tasks/application/core/decode/pu_riscv_id_unit_testbench.sv
