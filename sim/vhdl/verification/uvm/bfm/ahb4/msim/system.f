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

# Mixed HDL source order for ModelSim. Use make for libraries, generics and elaboration.
vcom -2008 ../../../../../../../rtl/vhdl/pkg/core/vhdl_pkg.vhd ../../../../../../../rtl/vhdl/pkg/core/peripheral_biu_vhdl_pkg.vhd ../../../../../../../rtl/vhdl/pkg/core/pu_riscv_vhdl_pkg.vhd ../../../../../../../rtl/vhdl/pkg/module/peripheral_ahb4_vhdl_pkg.vhd ../../../../../../../rtl/vhdl/module/ahb4/pu_riscv_biu2ahb4.vhd
vlog -sv +define+PU_RISCV_BFM +define+PU_RISCV_OBSERVER +define+PU_RISCV_VHDL +define+UVM_NO_DPI +incdir+../../../../../../../verification/uvm/library/bfm/ahb4 +incdir+../../../../../../../verification/uvm/src ../../../../../../../verification/uvm/library/bfm/ahb4/pu_riscv_ahb4_constants.sv ../../../../../../../verification/uvm/library/bfm/ahb4/pu_riscv_memory_model_ahb4.sv ../../../../../../../verification/uvm/library/bfm/ahb4/peripheral_bfm_testbench_ahb4.sv ../../../../../../../verification/uvm/application/bfm/ahb4/peripheral_testbench.sv
