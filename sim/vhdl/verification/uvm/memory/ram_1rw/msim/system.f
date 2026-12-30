# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../rtl/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../rtl/vhdl/memory/pu_riscv_ram_1rw_generic.vhd ../../../../../../../rtl/vhdl/memory/pu_riscv_ram_1rw.vhd
vlog -sv +define+PU_RISCV_VHDL +define+UVM_NO_DPI +incdir+../../../../../../../verification/uvm/src ../../../../../../../verification/uvm/library/memory/pu_riscv_ram_1rw_uvm.sv ../../../../../../../verification/uvm/application/memory/pu_riscv_ram_1rw_testbench.sv
