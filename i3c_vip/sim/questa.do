################################################################################
# Project      : I3C VIP
# File         : questa.do
# Author       : Mikail Demirtaş
# Created      : 2026-12-22
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Description  : Self-test in Questa: all tests on the bus model, and a
#                selection on inout pads. Writes the logs and summary.csv to
#                results_questa.
#                Usage, from sim/: vsim -c -do questa.do
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

if {![info exists TESTS]} {
  set TESTS {}
  foreach f [lsort [glob ../tests/*.svh]] {
    set h [open $f r]
    foreach {all name} [regexp -all -inline -line {^class (i3c_\w+_test) extends} [read $h]] {
      if {$name ne "i3c_base_test"} { lappend TESTS $name }
    }
    close $h
  }
}
# Tests to leave out, for example because of the license. i3c_constraint_test
# calls randomize() and needs the constraint solver.
if {![info exists SKIP]} { set SKIP {} }
# Tests that also run with the inout pads of i3c_pad
if {![info exists PAD_TESTS]} {
  set PAD_TESTS {i3c_smoke_test i3c_private_test i3c_i2c_test i3c_daa_test i3c_ccc_test i3c_ibi_test
                 i3c_hotjoin_test}
}
if {![info exists SEEDS]} { set SEEDS {1 2 3} }
# Extra compile options. A license without covergroups needs +define+I3C_NO_COVERGROUPS.
if {![info exists VLOG_ARGS]} { set VLOG_ARGS {} }
if {![info exists OUT]} { set OUT results_questa }

file mkdir $OUT
onerror {quit -f -code 2}
if {![file isdirectory work]} { vlib work }
vlog -sv {*}$VLOG_ARGS -timescale 1ns/1ps -L mtiUvm -l $OUT/compile.log +incdir+../src +incdir+../seq \
  +incdir+../tests ../src/i3c_if.sv ../src/i3c_bus.sv ../src/i3c_pad.sv ../src/i3c_vip_pkg.sv \
  ../tests/i3c_test_pkg.sv ../tb/i3c_selftest_top.sv ../tb/i3c_pad_top.sv

set runs {}
foreach t $TESTS {
  if {$t in $SKIP} { continue }
  foreach s [expr {$t eq "i3c_random_test" ? $SEEDS : 1}] { lappend runs [list i3c_selftest_top $t $s] }
}
foreach t $PAD_TESTS { lappend runs [list i3c_pad_top $t 1] }

onerror {resume}
# A design that does not load counts as a failed run, the next run still starts
onElabError {resume}
set good 0
set sum [open $OUT/summary.csv w]
puts $sum "bench,test,seed,result,uvm_errors,uvm_fatals"
foreach r $runs {
  lassign $r top test seed
  set log $OUT/${top}.${test}.$seed.log
  file delete $log
  # An uncaught error would leave the loop
  catch {
    vsim -quiet -onfinish stop -L mtiUvm -sv_seed $seed -l $log +UVM_TESTNAME=$test \
      +UVM_NO_RELNOTES work.$top
    run -all
  }
  catch {quit -sim}
  set txt ""
  if {[file exists $log]} {
    set h [open $log r]
    set txt [read $h]
    close $h
  }
  # A run passes only with a complete UVM summary and no simulator error
  set e none
  set f none
  regexp {UVM_ERROR :\s+(\d+)} $txt - e
  regexp {UVM_FATAL :\s+(\d+)} $txt - f
  set ok [expr {$e eq "0" && $f eq "0" && ![regexp {\*\* (Error|Fatal)} $txt]}]
  if {$ok} { incr good }
  puts $sum "$top,$test,$seed,[expr {$ok ? {PASS} : {FAIL}}],$e,$f"
  flush $sum
}
close $sum
echo "$good of [llength $runs] runs passed, see $OUT/summary.csv"
quit -f -code [expr {$good == [llength $runs] ? 0 : 1}]
