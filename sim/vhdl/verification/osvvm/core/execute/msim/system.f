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
../../../../../../../rtl/vhdl/core/execute/pu_riscv_alu.vhd
../../../../../../../verification/osvvm/library/core/execute/pu_riscv_alu_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/execute/pu_riscv_alu_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/execute/pu_riscv_alu_unit_testbench.vhd
../../../../../../../rtl/vhdl/core/execute/pu_riscv_bu.vhd
../../../../../../../verification/osvvm/library/core/execute/pu_riscv_bu_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/execute/pu_riscv_bu_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/execute/pu_riscv_bu_unit_testbench.vhd
../../../../../../../rtl/vhdl/core/execute/pu_riscv_divider.vhd
../../../../../../../verification/osvvm/library/core/execute/pu_riscv_divider_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/execute/pu_riscv_divider_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/execute/pu_riscv_divider_unit_testbench.vhd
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
../../../../../../../verification/osvvm/library/core/execute/pu_riscv_execution_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/execute/pu_riscv_execution_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/execute/pu_riscv_execution_unit_testbench.vhd
../../../../../../../verification/osvvm/library/core/execute/pu_riscv_lsu_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/execute/pu_riscv_lsu_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/execute/pu_riscv_lsu_unit_testbench.vhd
../../../../../../../verification/osvvm/library/core/execute/pu_riscv_multiplier_unit_osvvm_pkg.vhd
../../../../../../../verification/osvvm/library/core/execute/pu_riscv_multiplier_unit_vhdl.vhd
../../../../../../../verification/osvvm/application/core/execute/pu_riscv_multiplier_unit_testbench.vhd
