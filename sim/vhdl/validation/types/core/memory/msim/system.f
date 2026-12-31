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
../../../../../../../model/vhdl/pkg/core/vhdl_pkg.vhd
../../../../../../../model/vhdl/pkg/core/peripheral_biu_vhdl_pkg.vhd
../../../../../../../model/vhdl/pkg/core/pu_riscv_vhdl_pkg.vhd
../../../../../../../model/vhdl/memory/pu_riscv_ram_1rw_generic.vhd
../../../../../../../model/vhdl/memory/pu_riscv_ram_1rw.vhd
../../../../../../../model/vhdl/core/cache/pu_riscv_dcache_core.vhd
../../../../../../../model/vhdl/core/cache/pu_riscv_dext.vhd
../../../../../../../model/vhdl/memory/pu_riscv_ram_queue.vhd
../../../../../../../model/vhdl/core/memory/pu_riscv_membuf.vhd
../../../../../../../model/vhdl/core/memory/pu_riscv_memmisaligned.vhd
../../../../../../../model/vhdl/core/memory/pu_riscv_mmu.vhd
../../../../../../../model/vhdl/core/memory/pu_riscv_mux.vhd
../../../../../../../model/vhdl/core/memory/pu_riscv_pmachk.vhd
../../../../../../../model/vhdl/core/memory/pu_riscv_pmpchk.vhd
../../../../../../../model/vhdl/core/memory/pu_riscv_dmem_ctrl.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_dmem_ctrl_unit_types_pkg.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_dmem_ctrl_unit_vhdl.vhd
../../../../../../../validation/types/application/core/memory/pu_riscv_dmem_ctrl_unit_testbench.vhd
../../../../../../../model/vhdl/core/cache/pu_riscv_icache_core.vhd
../../../../../../../model/vhdl/core/memory/pu_riscv_imem_ctrl.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_imem_ctrl_unit_types_pkg.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_imem_ctrl_unit_vhdl.vhd
../../../../../../../validation/types/application/core/memory/pu_riscv_imem_ctrl_unit_testbench.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_membuf_unit_types_pkg.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_membuf_unit_vhdl.vhd
../../../../../../../validation/types/application/core/memory/pu_riscv_membuf_unit_testbench.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_memmisaligned_unit_types_pkg.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_memmisaligned_unit_vhdl.vhd
../../../../../../../validation/types/application/core/memory/pu_riscv_memmisaligned_unit_testbench.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_mmu_unit_types_pkg.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_mmu_unit_vhdl.vhd
../../../../../../../validation/types/application/core/memory/pu_riscv_mmu_unit_testbench.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_mux_unit_types_pkg.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_mux_unit_vhdl.vhd
../../../../../../../validation/types/application/core/memory/pu_riscv_mux_unit_testbench.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_pmachk_unit_types_pkg.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_pmachk_unit_vhdl.vhd
../../../../../../../validation/types/application/core/memory/pu_riscv_pmachk_unit_testbench.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_pmpchk_unit_types_pkg.vhd
../../../../../../../validation/types/library/core/memory/pu_riscv_pmpchk_unit_vhdl.vhd
../../../../../../../validation/types/application/core/memory/pu_riscv_pmpchk_unit_testbench.vhd
