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

# ModelSim library for pu_riscv_dmem_ctrl_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_dmem_ctrl_unit_testbench]} {vlib lib_pu_riscv_dmem_ctrl_unit_testbench}
vcom -2008 -work lib_pu_riscv_dmem_ctrl_unit_testbench ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_dmem_ctrl_unit_matrix.vhd ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_dmem_ctrl_unit_osvvm_pkg.vhd ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_dmem_ctrl_unit_verilog.vhd ../../../../../../../validation/osvvm/application/core/memory/pu_riscv_dmem_ctrl_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_dmem_ctrl_unit_testbench ../../../../../../../model/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../model/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../model/verilog/memory/pu_riscv_ram_1rw_generic.sv ../../../../../../../model/verilog/memory/pu_riscv_ram_1rw.sv ../../../../../../../model/verilog/core/cache/pu_riscv_dcache_core.sv ../../../../../../../model/verilog/core/cache/pu_riscv_dext.sv ../../../../../../../model/verilog/memory/pu_riscv_ram_queue.sv ../../../../../../../model/verilog/core/memory/pu_riscv_membuf.sv ../../../../../../../model/verilog/core/memory/pu_riscv_memmisaligned.sv ../../../../../../../model/verilog/core/memory/pu_riscv_mmu.sv ../../../../../../../model/verilog/core/memory/pu_riscv_mux.sv ../../../../../../../model/verilog/core/memory/pu_riscv_pmachk.sv ../../../../../../../model/verilog/core/memory/pu_riscv_pmpchk.sv ../../../../../../../model/verilog/core/memory/pu_riscv_dmem_ctrl.sv
# ModelSim library for pu_riscv_imem_ctrl_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_imem_ctrl_unit_testbench]} {vlib lib_pu_riscv_imem_ctrl_unit_testbench}
vcom -2008 -work lib_pu_riscv_imem_ctrl_unit_testbench ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_imem_ctrl_unit_matrix.vhd ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_imem_ctrl_unit_osvvm_pkg.vhd ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_imem_ctrl_unit_verilog.vhd ../../../../../../../validation/osvvm/application/core/memory/pu_riscv_imem_ctrl_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_imem_ctrl_unit_testbench ../../../../../../../model/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../model/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../model/verilog/core/cache/pu_riscv_dext.sv ../../../../../../../model/verilog/memory/pu_riscv_ram_1rw_generic.sv ../../../../../../../model/verilog/memory/pu_riscv_ram_1rw.sv ../../../../../../../model/verilog/core/cache/pu_riscv_icache_core.sv ../../../../../../../model/verilog/memory/pu_riscv_ram_queue.sv ../../../../../../../model/verilog/core/memory/pu_riscv_membuf.sv ../../../../../../../model/verilog/core/memory/pu_riscv_memmisaligned.sv ../../../../../../../model/verilog/core/memory/pu_riscv_mmu.sv ../../../../../../../model/verilog/core/memory/pu_riscv_mux.sv ../../../../../../../model/verilog/core/memory/pu_riscv_pmachk.sv ../../../../../../../model/verilog/core/memory/pu_riscv_pmpchk.sv ../../../../../../../model/verilog/core/memory/pu_riscv_imem_ctrl.sv
# ModelSim library for pu_riscv_membuf_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_membuf_unit_testbench]} {vlib lib_pu_riscv_membuf_unit_testbench}
vcom -2008 -work lib_pu_riscv_membuf_unit_testbench ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_membuf_unit_osvvm_pkg.vhd ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_membuf_unit_verilog.vhd ../../../../../../../validation/osvvm/application/core/memory/pu_riscv_membuf_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_membuf_unit_testbench ../../../../../../../model/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../model/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../model/verilog/memory/pu_riscv_ram_queue.sv ../../../../../../../model/verilog/core/memory/pu_riscv_membuf.sv
# ModelSim library for pu_riscv_memmisaligned_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_memmisaligned_unit_testbench]} {vlib lib_pu_riscv_memmisaligned_unit_testbench}
vcom -2008 -work lib_pu_riscv_memmisaligned_unit_testbench ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_memmisaligned_unit_osvvm_pkg.vhd ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_memmisaligned_unit_verilog.vhd ../../../../../../../validation/osvvm/application/core/memory/pu_riscv_memmisaligned_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_memmisaligned_unit_testbench ../../../../../../../model/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../model/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../model/verilog/core/memory/pu_riscv_memmisaligned.sv
# ModelSim library for pu_riscv_mmu_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_mmu_unit_testbench]} {vlib lib_pu_riscv_mmu_unit_testbench}
vcom -2008 -work lib_pu_riscv_mmu_unit_testbench ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_mmu_unit_osvvm_pkg.vhd ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_mmu_unit_verilog.vhd ../../../../../../../validation/osvvm/application/core/memory/pu_riscv_mmu_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_mmu_unit_testbench ../../../../../../../model/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../model/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../model/verilog/core/memory/pu_riscv_mmu.sv
# ModelSim library for pu_riscv_mux_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_mux_unit_testbench]} {vlib lib_pu_riscv_mux_unit_testbench}
vcom -2008 -work lib_pu_riscv_mux_unit_testbench ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_mux_unit_matrix.vhd ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_mux_unit_osvvm_pkg.vhd ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_mux_unit_verilog.vhd ../../../../../../../validation/osvvm/application/core/memory/pu_riscv_mux_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_mux_unit_testbench ../../../../../../../model/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../model/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../model/verilog/core/memory/pu_riscv_mux.sv
# ModelSim library for pu_riscv_pmachk_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_pmachk_unit_testbench]} {vlib lib_pu_riscv_pmachk_unit_testbench}
vcom -2008 -work lib_pu_riscv_pmachk_unit_testbench ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_pmachk_unit_matrix.vhd ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_pmachk_unit_osvvm_pkg.vhd ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_pmachk_unit_verilog.vhd ../../../../../../../validation/osvvm/application/core/memory/pu_riscv_pmachk_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_pmachk_unit_testbench ../../../../../../../model/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../model/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../model/verilog/core/memory/pu_riscv_pmachk.sv
# ModelSim library for pu_riscv_pmpchk_unit_testbench. Use make for frameworks and elaboration.
if {![file isdirectory lib_pu_riscv_pmpchk_unit_testbench]} {vlib lib_pu_riscv_pmpchk_unit_testbench}
vcom -2008 -work lib_pu_riscv_pmpchk_unit_testbench ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_pmpchk_unit_matrix.vhd ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_pmpchk_unit_osvvm_pkg.vhd ../../../../../../../validation/osvvm/library/core/memory/pu_riscv_pmpchk_unit_verilog.vhd ../../../../../../../validation/osvvm/application/core/memory/pu_riscv_pmpchk_unit_testbench.vhd
vlog -sv -work lib_pu_riscv_pmpchk_unit_testbench ../../../../../../../model/verilog/pkg/core/peripheral_biu_verilog_pkg.sv ../../../../../../../model/verilog/pkg/core/pu_riscv_verilog_pkg.sv ../../../../../../../model/verilog/core/memory/pu_riscv_pmpchk.sv
