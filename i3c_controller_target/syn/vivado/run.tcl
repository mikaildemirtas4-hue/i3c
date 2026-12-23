################################################################################
# Project      : I3C Controller and Target
# File         : run.tcl
# Author       : Mikail Demirtaş
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Created      : 2026-12-22
# Description  : Out-of-context synthesis, placement and routing of one top
#                level in Vivado.
#                Usage: vivado -mode batch -source syn/vivado/run.tcl
#                -tclargs <top> <part>
#                Results: syn/vivado/out_<top>
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

set top  [expr {[llength $argv] > 0 ? [lindex $argv 0] : "i3c_target_axil"}]
set part [expr {[llength $argv] > 1 ? [lindex $argv 1] : "xc7a35tcsg324-1"}]
set root [file normalize [file join [file dirname [info script]] .. ..]]
set out  [file join $root syn vivado out_$top]
file mkdir $out
set fp [open [file join $root rtl.f]]
foreach f [split [string trim [read $fp]] "\n"] { read_vhdl [file join $root [string trim $f]] }
close $fp
synth_design -top $top -part $part -mode out_of_context -assert
create_clock -name clk_i -period 5.000 [get_ports clk_i]
set_false_path -from [get_ports {scl_i sda_i rst_n_i}]
report_utilization -file $out/utilization_synth.rpt
opt_design
place_design
route_design
report_utilization    -file $out/utilization.rpt
report_timing_summary -file $out/timing.rpt
report_drc            -file $out/drc.rpt
report_cdc            -file $out/cdc.rpt
report_methodology    -file $out/methodology.rpt
set wns [get_property SLACK [get_timing_paths -setup]]
puts "RESULT top=$top part=$part period=5.000 wns=$wns fmax_mhz=[format %.1f [expr {1000.0/(5.000-$wns)}]]"
