################################################################################
# Project      : I3C Controller and Target
# File         : run.tcl
# Author       : Mikail Demirtaş
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Created      : 2026-12-22
# Description  : Full compilation of one top level in Quartus with virtual
#                pins.
#                Usage: quartus_sh -t syn/quartus/run.tcl <top> <family>
#                <device>
#                Results: syn/quartus/out_<top>
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

package require ::quartus::project
package require ::quartus::flow
set top    [expr {$argc > 0 ? [lindex $argv 0] : "i3c_target_axil"}]
set family [expr {$argc > 1 ? [lindex $argv 1] : "Cyclone V"}]
set device [expr {$argc > 2 ? [lindex $argv 2] : "AUTO"}]
set root [file normalize [file join [file dirname [info script]] .. ..]]
set out  [file join $root syn quartus out_$top]
file mkdir $out
cd $out
project_new $top -overwrite
set_global_assignment -name FAMILY $family
set_global_assignment -name DEVICE $device
set_global_assignment -name TOP_LEVEL_ENTITY $top
set_global_assignment -name VHDL_INPUT_VERSION VHDL_2008
set_global_assignment -name PROJECT_OUTPUT_DIRECTORY $out
set fp [open [file join $root rtl.f]]
foreach f [split [string trim [read $fp]] "\n"] {
  set_global_assignment -name VHDL_FILE [file join $root [string trim $f]]
}
close $fp
set sdc [open constraints.sdc w]
puts $sdc "create_clock -name clk_i -period 8.000 \[get_ports clk_i\]"
puts $sdc "set_false_path -from \[remove_from_collection \[all_inputs\] \[get_ports clk_i\]\]"
puts $sdc "set_false_path -to \[all_outputs\]"
close $sdc
set_global_assignment -name SDC_FILE constraints.sdc
set_instance_assignment -name VIRTUAL_PIN ON -to *
set_instance_assignment -name VIRTUAL_PIN OFF -to clk_i
execute_flow -compile
project_close
