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

# Both widths use the same Artix-7 and the dedicated JTAG port.
if {![llength $argv]} {set argv {rtl 32 xc7a200tsbg484-1 20 0 1}}
if {[llength $argv] != ([lindex $argv 0] eq "integration" ? 10 : 6)} {error "Expected rtl|resume|timing|integration XLEN PART PERIOD CACHE IMPLEMENT [IN_MIN IN_MAX OUT_MIN OUT_MAX]"}
lassign $argv mode width part period cache implement
if {$mode ni {rtl resume timing integration}} {error "Use rtl, resume, timing or integration"}
if {$width ni {32 64}} {error "XLEN must be 32 or 64"}
if {$implement ni {0 1}} {error "IMPLEMENT must be 0 or 1"}
if {![string is double -strict $period] || $period <= 0} {error "Invalid clock period"}
if {$cache ni {0 1 2 4 8 16 32 64}} {error "Invalid cache size in KiB"}
if {$implement && $part ne "xc7a200tsbg484-1"} {error "The JTAG profile targets xc7a200tsbg484-1"}
set icache [expr {[info exists ::env(ICACHE)] ? $::env(ICACHE) : $cache}]
set dcache [expr {[info exists ::env(DCACHE)] ? $::env(DCACHE) : $cache}]
set parcel [expr {[info exists ::env(FETCH_BITS)] ? $::env(FETCH_BITS) : 32}]
if {$icache ni {0 1 2 4 8 16 32 64} || $dcache ni {0 1 2 4 8 16 32 64}} {error "Invalid I/D cache geometry"}
if {$parcel != 32} {error "Invalid parcel width"}
set_param general.maxThreads 3
# Keep RV32 standalone synthesis reproducible on memory-limited hosts.
if {$width == 32 && $mode eq "rtl"} {set icache [expr {[info exists ::env(ICACHE)] ? $::env(ICACHE) : $cache}]
set dcache [expr {[info exists ::env(DCACHE)] ? $::env(DCACHE) : $cache}]
set parcel [expr {[info exists ::env(FETCH_BITS)] ? $::env(FETCH_BITS) : 32}]
if {$icache ni {0 1 2 4 8 16 32 64} || $dcache ni {0 1 2 4 8 16 32 64}} {error "Invalid I/D cache geometry"}
if {$parcel != 32} {error "Invalid parcel width"}
set_param general.maxThreads 1}
set top pu_riscv_ahb4
set name ${top}_rv$width

# All changes are confined to the synthesized netlist. The processor remains the top.
proc scan_wire {net pins} {
  set endpoints [get_pins -quiet $pins]
  if {[llength $endpoints] != [llength $pins]} {error "Missing pin in $pins"}
  connect_net -net $net -objects $endpoints
}

proc scan_node {type id args} {
  set cell [create_cell -reference $type $id]
  foreach {pin net} $args {scan_wire $net $id/$pin}
  return $cell
}

proc scan_lut {id init output inputs} {
  set n [llength $inputs]
  set gate [scan_node LUT$n $id O $output]
  set_property INIT $init $gate
  set i 0
  foreach net $inputs {scan_wire $net $id/I$i; incr i}
}

proc scan_ff {id ce data result} {
  set ff [scan_node FDRE $id C scan_clk CE $ce D $data Q $result R scan_low]
  set_property INIT 1'b0 $ff
}

proc attach_scan {name clock_port reset_port} {
  # USER1 shifts least significant bit first. A read with TDI=0 never commits.
  set inputs [lsort -dictionary [get_property NAME [get_ports -filter {DIRECTION == IN}]]]
  set outputs [lsort -dictionary [get_property NAME [get_ports -filter {DIRECTION == OUT}]]]
  if {$clock_port ni $inputs || $reset_port ni $inputs} {error "Processor clock or reset missing"}
  if {[llength $inputs]+[llength $outputs] != [llength [get_ports]]} {error "Unexpected bidirectional port"}
  set inputs [lsearch -all -inline -not -exact $inputs $clock_port]
  set size [expr {17+max([llength $inputs],[llength $outputs])}]
  set nets [dict create]
  foreach port [get_ports] {
    set n [get_nets -quiet -of_objects $port]
    if {[llength $n]>1} {error "Ambiguous net at $port"}
    dict set nets [get_property NAME $port] $n
  }
  set clock_net [dict get $nets $clock_port]
  if {![llength $clock_net]} {error "Missing processor clock net"}
  reset_timing
  foreach port [get_ports] {
    set n [dict get $nets [get_property NAME $port]]
    if {[llength $n]} {disconnect_net -net $n -objects $port}
  }
  remove_port [get_ports]
  if {[llength [get_ports -quiet]]} {error "Unexpected external ports after scan insertion"}

  # Shared scan controls. Never gate the clock with a fabric LUT.
  foreach n {low high raw clk enable capture shift update selected tdi load pulse step} {create_net scan_$n}
  scan_node GND scan_gnd G scan_low
  scan_node VCC scan_vcc P scan_high
  set tap [scan_node BSCANE2 scan_tap TCK scan_raw CAPTURE scan_capture SHIFT scan_shift UPDATE scan_update SEL scan_selected TDI scan_tdi]
  set_property JTAG_CHAIN 1 $tap
  scan_node BUFG scan_buffer I scan_raw O scan_clk
  scan_node BUFGCE scan_gate I scan_raw CE scan_pulse O $clock_net
  scan_lut scan_enable_lut 8'hA8 scan_enable {scan_selected scan_capture scan_shift}
  for {set i 0} {$i<$size} {incr i} {
    create_net scan_q_$i
    create_net scan_d_$i
  }
  scan_wire scan_q_0 scan_tap/TDO

  # Check all sixteen tag bits before updating the shadow register or stepping.
  set tag 0x5256
  for {set i 0} {$i<4} {incr i} {
    create_net scan_match_$i
    set nibble [expr {($tag >> (4*$i)) & 15}]
    set data {}
    for {set k 0} {$k<4} {incr k} {lappend data scan_q_[expr {4*$i+$k}]}
    scan_lut scan_tag_$i [format "16'h%04X" [expr {1 << $nibble}]] scan_match_$i $data
  }
  scan_lut scan_commit 64'h8000000000000000 scan_load {scan_selected scan_update scan_match_0 scan_match_1 scan_match_2 scan_match_3}
  scan_lut scan_step_request 4'h8 scan_step {scan_load scan_q_16}
  scan_ff scan_pulse_reg scan_high scan_step scan_pulse

  set map [open ${name}_jtag.csv w]
  puts $map "bit,tdi,tdo"
  for {set i 0} {$i<$size} {incr i} {
    set next [expr {$i+1<$size ? "scan_q_[expr {$i+1}]" : "scan_tdi"}]
    set observed scan_low
    if {$i<16} {
      set tx [format {tag[%d]} $i]
      set rx $tx
      if {($tag >> $i) & 1} {set observed scan_high}
    } elseif {$i==16} {
      set tx STEP
      set rx RESERVED
    } else {
      set tx [lindex $inputs [expr {$i-17}]]
      set rx [lindex $outputs [expr {$i-17}]]
      if {$tx ne ""} {
        set driver [dict get $nets $tx]
        if {[llength $driver]} {scan_ff scan_input_$i scan_load scan_q_$i $driver}
      }
      if {$rx ne ""} {
        set data [dict get $nets $rx]
        if {![llength $data]} {error "Undriven output $rx"}
        set observed $data
      }
    }
    puts $map "$i,$tx,$rx"
    # I2 selects parallel capture or the next serial bit.
    scan_lut scan_mux_$i 8'hCA scan_d_$i [list $next $observed scan_capture]
    scan_ff scan_shift_$i scan_enable scan_d_$i scan_q_$i
  }
  close $map
  puts "USER1 chain: $size bits, [llength $inputs] inputs, [llength $outputs] outputs"
}

# Synchronous timing harness at the netlist boundary. Each external input
# drives a launch FF and each output is observed by a capture FF. This is
# a timing model of a registered peer, not an inline bus latency adapter.
proc attach_parent {period in_min in_max out_min out_max} {
  foreach v [list $in_min $in_max $out_min $out_max] {
    if {![string is double -strict $v] || abs($v) >= $period} {error "Invalid interface budget: $v"}
  }
  if {$in_min > $in_max || $out_min > $out_max} {error "Inverted I/O delay range"}
  set source [get_ports hclk]
  set clk [get_nets -of_objects $source]
  if {[llength $clk] != 1} {error "Expected a single functional clock net"}
  reset_timing
  disconnect_net -net $clk -objects $source
  foreach n {raw high low} {create_net parent_$n}
  connect_net -net parent_raw -objects $source
  scan_node BUFG parent_buf I parent_raw O $clk
  scan_node VCC parent_vcc P parent_high
  scan_node GND parent_gnd G parent_low
  set inputs [get_ports -filter {DIRECTION == IN && NAME != hclk}]
  set outputs [get_ports -filter {DIRECTION == OUT}]
  set count 0
  foreach p [concat $inputs $outputs] {
    set n [get_nets -quiet -of_objects $p]
    if {![llength $n] && [get_property DIRECTION $p] eq "IN"} {continue}
    if {[llength $n] != 1} {error "Invalid boundary connection at $p"}
    disconnect_net -net $n -objects $p
    set wire parent_io_$count
    create_net $wire
    connect_net -net $wire -objects $p
    if {[get_property DIRECTION $p] eq "IN"} {
      scan_node FDRE parent_launch_$count C $clk CE parent_high R parent_low D $wire Q $n
    } else {
      scan_node FDRE parent_capture_$count C $clk CE parent_high R parent_low D $n Q $wire
    }
    incr count
  }
  create_clock -name cpu_functional -period $period $source
  set_input_delay -clock cpu_functional -min $in_min $inputs
  set_input_delay -clock cpu_functional -max $in_max $inputs
  set_output_delay -clock cpu_functional -min $out_min $outputs
  set_output_delay -clock cpu_functional -max $out_max $outputs
  puts "Synchronous parent: $count FFs, input $in_min..$in_max ns, output $out_min..$out_max ns"
}

set geometry [list $top $part $width $cache $period]
if {$parcel != 32 || $icache != $cache || $dcache != $cache} {
  lappend geometry $icache $dcache $parcel
}
if {$mode eq "rtl"} {
  read_vhdl -vhdl2008 ../../../../../model/vhdl/pkg/core/vhdl_pkg.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/pkg/core/peripheral_biu_vhdl_pkg.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/pkg/core/pu_riscv_vhdl_pkg.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/pkg/module/peripheral_ahb4_vhdl_pkg.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/memory/pu_riscv_ram_1r1w_generic.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/memory/pu_riscv_ram_1r1w.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/main/pu_riscv_bp.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/main/pu_riscv_du.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/execute/pu_riscv_alu.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/execute/pu_riscv_bu.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/execute/pu_riscv_divider.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/execute/pu_riscv_lsu.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/execute/pu_riscv_multiplier.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_rnd.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_rnd.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_cmp.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_cmp.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_f2i.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_f2i.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_i2f.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_i2f.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_addsub.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_addsub.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_muldiv.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_muldiv.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu32/pu_riscv_pfpu32_top.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/peripheral/pfpu64/pu_riscv_pfpu64_top.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/execute/pu_riscv_execution.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/decode/pu_riscv_id.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/fetch/pu_riscv_if.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/main/pu_riscv_memory.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/main/pu_riscv_rf.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/main/pu_riscv_state.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/main/pu_riscv_writeback.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/main/pu_riscv_core.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/cache/pu_riscv_dext.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/memory/pu_riscv_ram_1rw_generic.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/memory/pu_riscv_ram_1rw.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/cache/pu_riscv_icache_core.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/memory/pu_riscv_ram_queue.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/memory/pu_riscv_membuf.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/memory/pu_riscv_memmisaligned.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/memory/pu_riscv_mmu.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/memory/pu_riscv_mux.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/memory/pu_riscv_pmachk.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/memory/pu_riscv_pmpchk.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/memory/pu_riscv_imem_ctrl.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/cache/pu_riscv_dcache_core.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/core/memory/pu_riscv_dmem_ctrl.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/module/ahb4/pu_riscv_biu2ahb4.vhd
  read_vhdl -vhdl2008 ../../../../../model/vhdl/module/ahb4/pu_riscv_ahb4.vhd

  synth_design -mode out_of_context -part $part -top pu_riscv_ahb4 \
    -generic XLEN=$width -generic PLEN=$width -generic PARCEL_SIZE=$parcel \
    -generic ICACHE_SIZE=$icache -generic ICACHE_WAYS=1 -generic DCACHE_SIZE=$dcache \
    -generic WRITEBUFFER_SIZE=0
  set unresolved [get_cells -quiet -hier -filter {IS_BLACKBOX == 1}]
  if {[llength $unresolved]} {error "Unresolved cells $unresolved"}
  # The OOC clock is the functional target, independent of USER1 TCK.
  create_clock -name cpu_functional -period $period [get_ports hclk]
  report_utilization -hierarchical -file ${name}_hier.rpt
  report_utilization -file ${name}_area.rpt
  report_timing_summary -file ${name}_synth.rpt
  write_checkpoint -force ${name}_synth.dcp
  set profile [open ${name}_profile.rpt w]
  puts $profile $geometry
  close $profile
  puts "Completed standalone synthesis of $name"
} else {
  # Do not silently resume another cache geometry or timing target.
  set profile [open ${name}_profile.rpt r]
  set saved [gets $profile]
  close $profile
  if {$saved ne $geometry} {
    error "Checkpoint profile mismatch. Run the rtl target for this configuration."
  }
  open_checkpoint ${name}_synth.dcp
  if {[get_property TOP [current_design]] ne $top || [get_property PART [current_design]] ne $part} {
    error "Checkpoint top or target part mismatch"
  }
}
# Time the functional clock without replacing it with the USER1 scan clock.
# This is a block implementation. The parent design owns the external I/O.
if {$mode in {timing integration}} {
  set cpu_clock [get_clocks -quiet cpu_functional]
  if {[llength $cpu_clock] != 1 || abs([get_property PERIOD $cpu_clock] - $period) > 0.0005} {
    error "Functional clock missing or inconsistent with the synthesis profile"
  }
  if {$mode eq "integration"} {
    attach_parent $period {*}[lrange $argv 6 9]
    append name _parent
  } else {
    set_property HD.CLK_SRC BUFGCTRL_X0Y17 [get_ports hclk]
  }
  # Close the uncached RV64 functional clock with timing-driven placement.
  # Keep the optional spread strategy for comparison on the same device.
  if {$width == 64 && ($mode eq "integration" || ($icache == 0 && $dcache == 0)) && ![info exists ::env(RISCV_TIMING_EXPLORE)]} {
    # Place the complete RV64 netlist with routing delay and setup constraints active.
    opt_design
    place_design -directive Explore
    phys_opt_design -directive AggressiveExplore
    report_timing_summary -file ${name}_placed.rpt
    report_timing -max_paths 20 -file ${name}_placed_paths.rpt
    write_checkpoint -force ${name}_placed.dcp
    route_design
    if {[get_property SLACK [get_timing_paths -delay_type max -max_paths 1]] < 0} {
      phys_opt_design -directive AggressiveExplore
    }
    # Inspect the registered permission decision separately from bus arbitration.
    set memory_sources [get_cells -quiet -hier -filter {IS_SEQUENTIAL && (NAME =~ *u_mmu/* || NAME =~ *u_page_walk/* || NAME =~ *gen_pmp_entry*)}]
    set memory_controls [get_cells -quiet -hier -filter {IS_SEQUENTIAL && (NAME =~ *u_imem_ctrl/* || NAME =~ *u_dmem_ctrl/* || NAME =~ *u_ibiu/* || NAME =~ *u_dbiu/*)}]
    set bus_controls [get_cells -quiet -hier -filter {IS_SEQUENTIAL && (NAME =~ *u_ibiu/* || NAME =~ *u_dbiu/*)}]
    if {[llength $memory_sources] && [llength $memory_controls]} {
      report_timing -from $memory_sources -to $memory_controls -max_paths 10 -file ${name}_functional_mmu.rpt
    }
    if {[llength $memory_controls] && [llength $bus_controls]} {
      report_timing -from $memory_controls -to $bus_controls -max_paths 10 -file ${name}_functional_biu.rpt
    }
  } elseif {$width == 64 && ![info exists ::env(RISCV_TIMING_EXPLORE)]} {
    opt_design -directive RuntimeOptimized
    place_design -directive Quick
    route_design -directive RuntimeOptimized
  } else {
    opt_design
    if {$width == 64} {
      place_design -directive AltSpreadLogic_high
    } else {
      place_design
    }
    phys_opt_design -directive AggressiveExplore
    route_design
    if {[get_property SLACK [get_timing_paths -delay_type max -max_paths 1]] < 0} {
      phys_opt_design -directive Explore
    }
  }
  report_route_status -file ${name}_functional_route.rpt
  report_clocks -file ${name}_functional_clocks.rpt
  report_utilization -file ${name}_functional_area.rpt
  report_timing_summary -delay_type min_max -file ${name}_functional.rpt
  report_timing -delay_type max -max_paths 10 -file ${name}_functional_paths.rpt
  set fp_regs [get_cells -quiet -hier -filter {IS_SEQUENTIAL && NAME =~ *gen_floating*}]
  set protection_regs [get_cells -quiet -hier -filter {IS_SEQUENTIAL && (NAME =~ *gen_pmp_entry* || NAME =~ *u_dmem_ctrl/u_mmu/*)}]
  if {[llength $fp_regs] && [llength $protection_regs]} {
    report_timing -from $fp_regs -to $fp_regs -max_paths 5 -file ${name}_functional_fp.rpt
    report_timing -from $protection_regs -to $fp_regs -max_paths 5 -file ${name}_functional_protection.rpt
  }
  set setup [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
  set hold [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
  if {$mode eq "integration"} {
    set report [open ${name}_functional.rpt r]
    set summary [read $report]
    close $report
    foreach check {no_clock unconstrained_internal_endpoints no_input_delay no_output_delay partial_input_delay partial_output_delay loops} {
      if {[string first "checking $check (0)" $summary] < 0} {error "Check failed: $check"}
    }
    if {![regexp {WNS\(ns\)[^\n]*\n[^\n]*\n[^\n]*} $summary header] ||
        ![regexp {^\s*[-0-9.]+} [lindex [split $header "\n"] end]] ||
        [lindex [lindex [split $header "\n"] end] 8] < 0} {error "Pulse width check failed"}
    foreach side {input output} {
      if {$side eq "input"} {
        set selection [list -from [get_ports -filter {DIRECTION == IN && NAME != hclk}]]
      } else {
        set selection [list -to [get_ports -filter {DIRECTION == OUT}]]
      }
      foreach delay {min max} {
        if {![llength [get_timing_paths {*}$selection -delay_type $delay -max_paths 1]]} {error "Missing $side timing"}
        report_timing {*}$selection -delay_type $delay -max_paths 3 -file ${name}_functional_${side}_${delay}.rpt
      }
    }
  }
  puts "Functional timing $name period=$period setup=$setup hold=$hold"
  if {![string is double -strict $setup] || ![string is double -strict $hold] || $setup < 0 || $hold < 0} {
    error "Functional timing failed. See ${name}_functional.rpt"
  }
  return
}
if {!$implement} {return}
if {[llength [get_ports -quiet -regexp {dbg_dati\[[0-9]+\]}]] != $width} {
  error "Unexpected processor width"
}
attach_scan $name hclk hresetn

# Relink the edited netlist in full-device mode without changing the CPU top.
# Vivado requires the EDIF file name to match the design unit.
set scratch [file join [pwd] .Xil ${name}_scan_[pid]]
file mkdir $scratch
set edif [file join $scratch $top.edf]
write_edif -force $edif
close_project
read_edif $edif
link_design -mode default -top $top -part $part
file delete $edif
file delete $scratch
if {[get_property IS_BLOCK [current_design]] || [llength [get_ports -quiet]]} {
  error "Expected a full-device design with only dedicated JTAG pins"
}
read_xdc system.xdc
if {[llength [get_clocks -quiet jtag_tck]] != 1} {error "JTAG clock missing"}
opt_design -directive RuntimeOptimized
place_design -directive RuntimeOptimized
route_design -directive RuntimeOptimized
report_utilization -file ${name}_implemented.rpt
report_timing_summary -file ${name}_timing.rpt
report_drc -file ${name}_drc.rpt
report_route_status -file ${name}_route.rpt
report_clocks -file ${name}_clocks.rpt

# Report CPU register paths separately from the serial control interface.
# Translate the single-cycle setup budget without modifying the physical XDC.
# This estimate does not certify high-speed operation of the JTAG pins.
set cpu_regs [get_cells -hierarchical -filter {IS_SEQUENTIAL == 1 && NAME !~ scan_*}]
if {![llength $cpu_regs]} {error "No CPU sequential endpoints"}
set critical [get_timing_paths -delay_type max -from $cpu_regs -to $cpu_regs -max_paths 1]
if {![llength $critical]} {error "No routed CPU register paths"}
set budget [get_property REQUIREMENT $critical]
set margin [get_property SLACK $critical]
set tck_period [get_property PERIOD [get_clocks jtag_tck]]
if {abs($budget - $tck_period) > 0.001} {error "Expected a single-cycle CPU register path"}
set estimate [expr {$period - ($budget - $margin)}]
report_timing -delay_type max -from $cpu_regs -to $cpu_regs -max_paths 10 -file ${name}_cpu.rpt
set summary [open ${name}_budget.rpt w]
puts $summary "Target_ns $period"
puts $summary "TCK_ns $tck_period"
puts $summary "CPU_setup_slack_ns $margin"
puts $summary "CPU_estimated_margin_ns $estimate"
puts $summary "CPU_start [get_property STARTPOINT_PIN $critical]"
puts $summary "CPU_end [get_property ENDPOINT_PIN $critical]"
close $summary
puts "Routed CPU setup margin estimate at ${period} ns: $estimate ns"
write_checkpoint -force ${name}_routed.dcp
foreach delay {min max} {
  set worst [get_timing_paths -delay_type $delay -max_paths 1]
  if {![llength $worst] || [get_property SLACK $worst] < 0} {error "Failed $delay timing"}
}
if {[llength [get_cells -quiet -filter {REF_NAME == BSCANE2}]] != 1} {error "USER1 TAP missing"}
write_bitstream -force ${name}.bit
puts "Completed $name with JTAG USER1 on $part"
