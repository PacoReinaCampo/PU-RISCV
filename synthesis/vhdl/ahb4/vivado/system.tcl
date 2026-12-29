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
##              PU-RISCV CPU                                                     ##
##              Synthesis Test Makefile                                          ##
##                                                                               ##
###################################################################################

###################################################################################
##                                                                               ##
## Copyright (c) 2018-2019 by the author(s)                                      ##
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
##   Francisco Javier Reina Campo <pacoreinacampo@queenfield.tech>               ##
##                                                                               ##
###################################################################################

read_vhdl -vhdl2008 ../../../../rtl/vhdl/pkg/core/vhdl_pkg.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/pkg/core/peripheral_biu_vhdl_pkg.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/pkg/core/pu_riscv_vhdl_pkg.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/pkg/module/peripheral_ahb4_vhdl_pkg.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/memory/pu_riscv_ram_1r1w_generic.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/memory/pu_riscv_ram_1r1w.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/main/pu_riscv_bp.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/main/pu_riscv_du.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/execute/pu_riscv_alu.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/execute/pu_riscv_bu.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/execute/pu_riscv_divider.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/execute/pu_riscv_lsu.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/execute/pu_riscv_multiplier.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_rnd.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_rnd.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_cmp.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_cmp.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_f2i.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_f2i.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_i2f.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_i2f.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_addsub.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_addsub.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_muldiv.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_muldiv.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_top.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_top.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/execute/pu_riscv_execution.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/decode/pu_riscv_id.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/fetch/pu_riscv_if.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/main/pu_riscv_memory.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/main/pu_riscv_rf.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/main/pu_riscv_state.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/main/pu_riscv_writeback.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/main/pu_riscv_core.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/cache/pu_riscv_dext.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/memory/pu_riscv_ram_1rw_generic.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/memory/pu_riscv_ram_1rw.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/cache/pu_riscv_icache_core.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/memory/pu_riscv_ram_queue.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/memory/pu_riscv_membuf.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/memory/pu_riscv_memmisaligned.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/memory/pu_riscv_mmu.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/memory/pu_riscv_mux.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/memory/pu_riscv_pmachk.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/memory/pu_riscv_pmpchk.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/memory/pu_riscv_imem_ctrl.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/cache/pu_riscv_dcache_core.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/core/memory/pu_riscv_dmem_ctrl.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/module/ahb4/pu_riscv_biu2ahb4.vhd
read_vhdl -vhdl2008 ../../../../rtl/vhdl/module/ahb4/pu_riscv_ahb4.vhd

# Use the processor module directly. The board pin map does not apply to this top.
# Direct batch runs use the same RV32 settings as the Makefile.
if {![llength $argv]} {
  set argv {rtl 32 xc7z020clg484-1 200 0 0}
}
if {[llength $argv] != 6 || [lindex $argv 0] ne "rtl"} {
  error "Expected rtl XLEN PART PERIOD CACHE IMPLEMENT"
}
lassign $argv mode width part period cache implement
if {$implement ni {0 1}} {error "IMPLEMENT must be 0 or 1"}
if {$width ni {32 64}} {error "XLEN must be 32 or 64"}
if {![string is double -strict $period] || $period <= 0} {error "Invalid clock period"}
if {$cache ni {0 1 2 4 8 16 32 64}} {error "Invalid cache size in KiB"}
set_param general.maxThreads 3
set name pu_riscv_ahb4_rv$width
synth_design -mode out_of_context -part $part -top pu_riscv_ahb4 \
  -generic XLEN=$width -generic PLEN=$width -generic PARCEL_SIZE=32 \
  -generic ICACHE_SIZE=$cache -generic ICACHE_WAYS=1 -generic DCACHE_SIZE=$cache \
  -generic WRITEBUFFER_SIZE=0
set unresolved [get_cells -quiet -hier -filter {IS_BLACKBOX == 1}]
if {[llength $unresolved]} {error "Unresolved cells $unresolved"}
create_clock -period $period [get_ports hclk]
report_utilization -hierarchical -file ${name}_hier.rpt
report_utilization -file ${name}_area.rpt
report_timing_summary -file ${name}_synth.rpt
write_checkpoint -force ${name}_synth.dcp
if {$implement} {
  opt_design
  place_design
  route_design
  report_route_status -file ${name}_route.rpt
  report_timing_summary -file ${name}_timing.rpt
  report_drc -file ${name}_drc.rpt
  write_checkpoint -force ${name}_routed.dcp
}
puts "Completed standalone synthesis of $name"
