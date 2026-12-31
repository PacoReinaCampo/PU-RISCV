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

+incdir+../../../../../../../validation/classes/library/core/main
../../../../../../../model/verilog/pkg/core/peripheral_biu_verilog_pkg.sv
../../../../../../../model/verilog/pkg/core/pu_riscv_verilog_pkg.sv
../../../../../../../model/verilog/memory/pu_riscv_ram_1r1w_generic.sv
../../../../../../../model/verilog/memory/pu_riscv_ram_1r1w.sv
../../../../../../../model/verilog/core/main/pu_riscv_bp.sv
../../../../../../../model/verilog/core/main/pu_riscv_du.sv
../../../../../../../model/verilog/core/execute/pu_riscv_alu.sv
../../../../../../../model/verilog/core/execute/pu_riscv_bu.sv
../../../../../../../model/verilog/core/execute/pu_riscv_divider.sv
../../../../../../../model/verilog/core/execute/pu_riscv_lsu.sv
../../../../../../../model/verilog/core/execute/pu_riscv_multiplier.sv
../../../../../../../model/verilog/peripheral/pfpu32/pu_riscv_pfpu32_rnd.sv
../../../../../../../model/verilog/peripheral/pfpu32/pu_riscv_pfpu32_cmp.sv
../../../../../../../model/verilog/peripheral/pfpu32/pu_riscv_pfpu32_f2i.sv
../../../../../../../model/verilog/peripheral/pfpu32/pu_riscv_pfpu32_i2f.sv
../../../../../../../model/verilog/peripheral/pfpu32/pu_riscv_pfpu32_addsub.sv
../../../../../../../model/verilog/peripheral/pfpu32/pu_riscv_pfpu32_muldiv.sv
../../../../../../../model/verilog/peripheral/pfpu32/pu_riscv_pfpu32_top.sv
../../../../../../../model/verilog/peripheral/pfpu64/pu_riscv_pfpu64_rnd.sv
../../../../../../../model/verilog/peripheral/pfpu64/pu_riscv_pfpu64_cmp.sv
../../../../../../../model/verilog/peripheral/pfpu64/pu_riscv_pfpu64_f2i.sv
../../../../../../../model/verilog/peripheral/pfpu64/pu_riscv_pfpu64_i2f.sv
../../../../../../../model/verilog/peripheral/pfpu64/pu_riscv_pfpu64_addsub.sv
../../../../../../../model/verilog/peripheral/pfpu64/pu_riscv_pfpu64_muldiv.sv
../../../../../../../model/verilog/peripheral/pfpu64/pu_riscv_pfpu64_top.sv
../../../../../../../model/verilog/core/execute/pu_riscv_execution.sv
../../../../../../../model/verilog/core/decode/pu_riscv_id.sv
../../../../../../../model/verilog/core/fetch/pu_riscv_if.sv
../../../../../../../model/verilog/core/main/pu_riscv_memory.sv
../../../../../../../model/verilog/core/main/pu_riscv_rf.sv
../../../../../../../model/verilog/core/main/pu_riscv_state.sv
../../../../../../../model/verilog/core/main/pu_riscv_writeback.sv
../../../../../../../model/verilog/core/main/pu_riscv_core.sv
../../../../../../../model/verilog/memory/pu_riscv_ram_1rw_generic.sv
../../../../../../../model/verilog/memory/pu_riscv_ram_1rw.sv
../../../../../../../model/verilog/core/cache/pu_riscv_dcache_core.sv
../../../../../../../model/verilog/core/cache/pu_riscv_dext.sv
../../../../../../../model/verilog/memory/pu_riscv_ram_queue.sv
../../../../../../../model/verilog/core/memory/pu_riscv_membuf.sv
../../../../../../../model/verilog/core/memory/pu_riscv_memmisaligned.sv
../../../../../../../model/verilog/core/memory/pu_riscv_mmu.sv
../../../../../../../model/verilog/core/memory/pu_riscv_mux.sv
../../../../../../../model/verilog/core/memory/pu_riscv_pmachk.sv
../../../../../../../model/verilog/core/memory/pu_riscv_pmpchk.sv
../../../../../../../model/verilog/core/memory/pu_riscv_dmem_ctrl.sv
../../../../../../../model/verilog/core/cache/pu_riscv_icache_core.sv
../../../../../../../model/verilog/core/memory/pu_riscv_imem_ctrl.sv
../../../../../../../model/verilog/core/main/pu_riscv_biu.sv
../../../../../../../validation/classes/library/core/main/pu_riscv_biu_unit_classes.sv
../../../../../../../validation/classes/application/core/main/pu_riscv_biu_unit_testbench.sv
../../../../../../../validation/classes/library/core/main/pu_riscv_bp_unit_classes.sv
../../../../../../../validation/classes/application/core/main/pu_riscv_bp_unit_testbench.sv
../../../../../../../validation/classes/library/core/main/pu_riscv_core_unit_classes.sv
../../../../../../../validation/classes/application/core/main/pu_riscv_core_unit_testbench.sv
../../../../../../../validation/classes/library/core/main/pu_riscv_du_unit_classes.sv
../../../../../../../validation/classes/application/core/main/pu_riscv_du_unit_testbench.sv
../../../../../../../validation/classes/library/core/main/pu_riscv_memory_unit_classes.sv
../../../../../../../validation/classes/application/core/main/pu_riscv_memory_unit_testbench.sv
../../../../../../../validation/classes/library/core/main/pu_riscv_rf_unit_classes.sv
../../../../../../../validation/classes/application/core/main/pu_riscv_rf_unit_testbench.sv
../../../../../../../validation/classes/library/core/main/pu_riscv_state_unit_classes.sv
../../../../../../../validation/classes/application/core/main/pu_riscv_state_unit_testbench.sv
../../../../../../../validation/classes/library/core/main/pu_riscv_writeback_unit_classes.sv
../../../../../../../validation/classes/application/core/main/pu_riscv_writeback_unit_testbench.sv
