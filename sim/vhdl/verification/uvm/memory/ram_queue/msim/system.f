# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../rtl/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../rtl/vhdl/memory/pu_riscv_ram_queue.vhd
vlog -sv +define+PU_RISCV_VHDL +define+UVM_NO_DPI +incdir+../../../../../../../verification/uvm/src ../../../../../../../verification/uvm/library/memory/pu_riscv_ram_queue_uvm.sv ../../../../../../../verification/uvm/application/memory/pu_riscv_ram_queue_testbench.sv
