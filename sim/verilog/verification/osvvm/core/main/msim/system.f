###################################################################################
##                                            __ _      _     _                  ##
##                                           / _(_)    | |   | |                 ##
##                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |                 ##
##               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |                 ##
##              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |                 ##
##               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|                 ##
##                  | |                                                          ##
##                  |_|                                                          ##
##                                                                               ##
##                                                                               ##
##              Peripheral for MPSoC                                             ##
##              Multi-Processor System on Chip                                   ##
##                                                                               ##
###################################################################################

###################################################################################
##                                                                               ##
## Copyright (c) 2015-2016 by the author(s)                                      ##
##                                                                               ##
## Permission is hereby granted, free of charge, to any person obtaining a copy  ##
## of this software and associated documentation files (the "Software"), to deal ##
## in the Software without restriction, including without limitation the rights  ##
## to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     ##
## copies of the Software, and to permit persons to whom the Software is         ##
## furnished to do so, subject to the following conditions:                      ##
##                                                                               ##
## The above copyright notice and this permission notice shall be included in    ##
## all copies or substantial portions of the Software.                           ##
##                                                                               ##
## THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    ##
## IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      ##
## FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   ##
## AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        ##
## LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, ##
## OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     ##
## THE SOFTWARE.                                                                 ##
##                                                                               ##
## ============================================================================= ##
## Author(s):                                                                    ##
##   Paco Reina Campo <pacoreinacampo@queenfield.tech>                           ##
##                                                                               ##
###################################################################################

# ModelSim library for pu_riscv_biu_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_biu_unit_testbench]} {vlib lib_pu_riscv_biu_unit_testbench}
vcom -2008 -work lib_pu_riscv_biu_unit_testbench ../../../../../../../verification/osvvm/library/core/main/pu_riscv_biu_unit_matrix.vhd ../../../../../../../verification/osvvm/library/core/main/pu_riscv_biu_unit_osvvm_pkg.vhd ../../../../../../../verification/osvvm/library/core/main/pu_riscv_biu_unit_verilog.vhd ../../../../../../../verification/osvvm/application/core/main/pu_riscv_biu_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_biu_unit_testbench ../../../../../../../rtl/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../rtl/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../rtl/verilog/memory/pu_riscv_ram_1r1w_generic.sv ../../../../../../../rtl/verilog/memory/pu_riscv_ram_1r1w.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_bp.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_du.sv ../../../../../../../rtl/verilog/core/execute/pu_riscv_alu.sv ../../../../../../../rtl/verilog/core/execute/pu_riscv_bu.sv ../../../../../../../rtl/verilog/core/execute/pu_riscv_divider.sv ../../../../../../../rtl/verilog/core/execute/pu_riscv_lsu.sv ../../../../../../../rtl/verilog/core/execute/pu_riscv_multiplier.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_rnd.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_cmp.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_f2i.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_i2f.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_addsub.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_muldiv.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_top.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_rnd.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_cmp.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_f2i.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_i2f.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_addsub.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_muldiv.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_top.sv ../../../../../../../rtl/verilog/core/execute/pu_riscv_execution.sv ../../../../../../../rtl/verilog/core/decode/pu_riscv_id.sv ../../../../../../../rtl/verilog/core/fetch/pu_riscv_if.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_memory.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_rf.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_state.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_writeback.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_core.sv ../../../../../../../rtl/verilog/memory/pu_riscv_ram_1rw_generic.sv ../../../../../../../rtl/verilog/memory/pu_riscv_ram_1rw.sv ../../../../../../../rtl/verilog/core/cache/pu_riscv_dcache_core.sv ../../../../../../../rtl/verilog/core/cache/pu_riscv_dext.sv ../../../../../../../rtl/verilog/memory/pu_riscv_ram_queue.sv ../../../../../../../rtl/verilog/core/memory/pu_riscv_membuf.sv ../../../../../../../rtl/verilog/core/memory/pu_riscv_memmisaligned.sv ../../../../../../../rtl/verilog/core/memory/pu_riscv_mmu.sv ../../../../../../../rtl/verilog/core/memory/pu_riscv_mux.sv ../../../../../../../rtl/verilog/core/memory/pu_riscv_pmachk.sv ../../../../../../../rtl/verilog/core/memory/pu_riscv_pmpchk.sv ../../../../../../../rtl/verilog/core/memory/pu_riscv_dmem_ctrl.sv ../../../../../../../rtl/verilog/core/cache/pu_riscv_icache_core.sv ../../../../../../../rtl/verilog/core/memory/pu_riscv_imem_ctrl.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_biu.sv
# ModelSim library for pu_riscv_bp_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_bp_unit_testbench]} {vlib lib_pu_riscv_bp_unit_testbench}
vcom -2008 -work lib_pu_riscv_bp_unit_testbench ../../../../../../../verification/osvvm/library/core/main/pu_riscv_bp_unit_osvvm_pkg.vhd ../../../../../../../verification/osvvm/library/core/main/pu_riscv_bp_unit_verilog.vhd ../../../../../../../verification/osvvm/application/core/main/pu_riscv_bp_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_bp_unit_testbench ../../../../../../../rtl/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../rtl/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../rtl/verilog/memory/pu_riscv_ram_1r1w_generic.sv ../../../../../../../rtl/verilog/memory/pu_riscv_ram_1r1w.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_bp.sv
# ModelSim library for pu_riscv_core_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_core_unit_testbench]} {vlib lib_pu_riscv_core_unit_testbench}
vcom -2008 -work lib_pu_riscv_core_unit_testbench ../../../../../../../verification/osvvm/library/core/main/pu_riscv_core_unit_matrix.vhd ../../../../../../../verification/osvvm/library/core/main/pu_riscv_core_unit_osvvm_pkg.vhd ../../../../../../../verification/osvvm/library/core/main/pu_riscv_core_unit_verilog.vhd ../../../../../../../verification/osvvm/application/core/main/pu_riscv_core_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_core_unit_testbench ../../../../../../../rtl/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../rtl/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../rtl/verilog/memory/pu_riscv_ram_1r1w_generic.sv ../../../../../../../rtl/verilog/memory/pu_riscv_ram_1r1w.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_bp.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_du.sv ../../../../../../../rtl/verilog/core/execute/pu_riscv_alu.sv ../../../../../../../rtl/verilog/core/execute/pu_riscv_bu.sv ../../../../../../../rtl/verilog/core/execute/pu_riscv_divider.sv ../../../../../../../rtl/verilog/core/execute/pu_riscv_lsu.sv ../../../../../../../rtl/verilog/core/execute/pu_riscv_multiplier.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_rnd.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_cmp.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_f2i.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_i2f.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_addsub.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_muldiv.sv ../../../../../../../rtl/verilog/peripheral/pfpu32/pu_riscv_pfpu32_top.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_rnd.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_cmp.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_f2i.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_i2f.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_addsub.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_muldiv.sv ../../../../../../../rtl/verilog/peripheral/pfpu64/pu_riscv_pfpu64_top.sv ../../../../../../../rtl/verilog/core/execute/pu_riscv_execution.sv ../../../../../../../rtl/verilog/core/decode/pu_riscv_id.sv ../../../../../../../rtl/verilog/core/fetch/pu_riscv_if.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_memory.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_rf.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_state.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_writeback.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_core.sv
# ModelSim library for pu_riscv_du_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_du_unit_testbench]} {vlib lib_pu_riscv_du_unit_testbench}
vcom -2008 -work lib_pu_riscv_du_unit_testbench ../../../../../../../verification/osvvm/library/core/main/pu_riscv_du_unit_osvvm_pkg.vhd ../../../../../../../verification/osvvm/library/core/main/pu_riscv_du_unit_verilog.vhd ../../../../../../../verification/osvvm/application/core/main/pu_riscv_du_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_du_unit_testbench ../../../../../../../rtl/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../rtl/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_du.sv
# ModelSim library for pu_riscv_memory_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_memory_unit_testbench]} {vlib lib_pu_riscv_memory_unit_testbench}
vcom -2008 -work lib_pu_riscv_memory_unit_testbench ../../../../../../../verification/osvvm/library/core/main/pu_riscv_memory_unit_osvvm_pkg.vhd ../../../../../../../verification/osvvm/library/core/main/pu_riscv_memory_unit_verilog.vhd ../../../../../../../verification/osvvm/application/core/main/pu_riscv_memory_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_memory_unit_testbench ../../../../../../../rtl/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../rtl/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_memory.sv
# ModelSim library for pu_riscv_rf_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_rf_unit_testbench]} {vlib lib_pu_riscv_rf_unit_testbench}
vcom -2008 -work lib_pu_riscv_rf_unit_testbench ../../../../../../../verification/osvvm/library/core/main/pu_riscv_rf_unit_matrix.vhd ../../../../../../../verification/osvvm/library/core/main/pu_riscv_rf_unit_osvvm_pkg.vhd ../../../../../../../verification/osvvm/library/core/main/pu_riscv_rf_unit_verilog.vhd ../../../../../../../verification/osvvm/application/core/main/pu_riscv_rf_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_rf_unit_testbench ../../../../../../../rtl/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../rtl/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_rf.sv
# ModelSim library for pu_riscv_state_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_state_unit_testbench]} {vlib lib_pu_riscv_state_unit_testbench}
vcom -2008 -work lib_pu_riscv_state_unit_testbench ../../../../../../../verification/osvvm/library/core/main/pu_riscv_state_unit_matrix.vhd ../../../../../../../verification/osvvm/library/core/main/pu_riscv_state_unit_osvvm_pkg.vhd ../../../../../../../verification/osvvm/library/core/main/pu_riscv_state_unit_verilog.vhd ../../../../../../../verification/osvvm/application/core/main/pu_riscv_state_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_state_unit_testbench ../../../../../../../rtl/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../rtl/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_state.sv
# ModelSim library for pu_riscv_writeback_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_writeback_unit_testbench]} {vlib lib_pu_riscv_writeback_unit_testbench}
vcom -2008 -work lib_pu_riscv_writeback_unit_testbench ../../../../../../../verification/osvvm/library/core/main/pu_riscv_writeback_unit_osvvm_pkg.vhd ../../../../../../../verification/osvvm/library/core/main/pu_riscv_writeback_unit_verilog.vhd ../../../../../../../verification/osvvm/application/core/main/pu_riscv_writeback_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_writeback_unit_testbench ../../../../../../../rtl/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../rtl/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../rtl/verilog/core/main/pu_riscv_writeback.sv
