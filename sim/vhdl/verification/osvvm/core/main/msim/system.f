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

+define+PU_RISCV_VHDL
../../../../../../../rtl/vhdl/pkg/core/vhdl_pkg.vhd
../../../../../../../rtl/vhdl/pkg/core/peripheral_biu_vhdl_pkg.vhd
../../../../../../../rtl/vhdl/pkg/core/pu_riscv_vhdl_pkg.vhd
../../../../../../../rtl/vhdl/pkg/module/peripheral_ahb4_vhdl_pkg.vhd
../../../../../../../rtl/vhdl/module/ahb4/pu_riscv_biu2ahb4.vhd
../../../../../../../rtl/vhdl/memory/pu_riscv_ram_1r1w_generic.vhd
../../../../../../../rtl/vhdl/memory/pu_riscv_ram_1r1w.vhd
../../../../../../../rtl/vhdl/core/main/pu_riscv_bp.vhd
../../../../../../../rtl/vhdl/core/main/pu_riscv_du.vhd
../../../../../../../rtl/vhdl/core/execute/pu_riscv_alu.vhd
../../../../../../../rtl/vhdl/core/execute/pu_riscv_bu.vhd
../../../../../../../rtl/vhdl/core/execute/pu_riscv_divider.vhd
../../../../../../../rtl/vhdl/core/execute/pu_riscv_lsu.vhd
../../../../../../../rtl/vhdl/core/execute/pu_riscv_multiplier.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_rnd.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_rnd.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_cmp.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_cmp.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_f2i.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_f2i.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_i2f.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_i2f.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_addsub.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_addsub.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_muldiv.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_muldiv.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_top.vhd
../../../../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_top.vhd
../../../../../../../rtl/vhdl/core/execute/pu_riscv_execution.vhd
../../../../../../../rtl/vhdl/core/decode/pu_riscv_id.vhd
../../../../../../../rtl/vhdl/core/fetch/pu_riscv_if.vhd
../../../../../../../rtl/vhdl/core/main/pu_riscv_memory.vhd
../../../../../../../rtl/vhdl/core/main/pu_riscv_rf.vhd
../../../../../../../rtl/vhdl/core/main/pu_riscv_state.vhd
../../../../../../../rtl/vhdl/core/main/pu_riscv_writeback.vhd
../../../../../../../rtl/vhdl/core/main/pu_riscv_core.vhd
../../../../../../../rtl/vhdl/memory/pu_riscv_ram_1rw_generic.vhd
../../../../../../../rtl/vhdl/memory/pu_riscv_ram_1rw.vhd
../../../../../../../rtl/vhdl/core/cache/pu_riscv_dcache_core.vhd
../../../../../../../rtl/vhdl/core/cache/pu_riscv_dext.vhd
../../../../../../../rtl/vhdl/memory/pu_riscv_ram_queue.vhd
../../../../../../../rtl/vhdl/core/memory/pu_riscv_membuf.vhd
../../../../../../../rtl/vhdl/core/memory/pu_riscv_memmisaligned.vhd
../../../../../../../rtl/vhdl/core/memory/pu_riscv_mmu.vhd
../../../../../../../rtl/vhdl/core/memory/pu_riscv_mux.vhd
../../../../../../../rtl/vhdl/core/memory/pu_riscv_pmachk.vhd
../../../../../../../rtl/vhdl/core/memory/pu_riscv_pmpchk.vhd
../../../../../../../rtl/vhdl/core/memory/pu_riscv_dmem_ctrl.vhd
../../../../../../../rtl/vhdl/core/cache/pu_riscv_icache_core.vhd
../../../../../../../rtl/vhdl/core/memory/pu_riscv_imem_ctrl.vhd
../../../../../../../rtl/vhdl/core/main/pu_riscv_biu.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_biu_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_biu_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/main/pu_riscv_biu_unit_testbench.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_bp_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_bp_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/main/pu_riscv_bp_unit_testbench.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_core_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_core_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/main/pu_riscv_core_unit_testbench.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_du_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_du_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/main/pu_riscv_du_unit_testbench.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_memory_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_memory_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/main/pu_riscv_memory_unit_testbench.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_rf_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_rf_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/main/pu_riscv_rf_unit_testbench.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_state_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_state_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/main/pu_riscv_state_unit_testbench.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_writeback_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/main/pu_riscv_writeback_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/main/pu_riscv_writeback_unit_testbench.vhd
