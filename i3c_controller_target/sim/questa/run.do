################################################################################
# Project      : I3C Controller and Target
# File         : run.do
# Author       : Mikail Demirtaş
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Created      : 2026-12-22
# Description  : Regression in Questa with code coverage.
#                Usage, from the package root: vsim -c -do sim/questa/run.do
#                Results: sim/results_questa
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

onerror {quit -code 1 -f}
file mkdir sim/questa/work_q
file mkdir sim/results_questa
if {![file isdirectory sim/questa/work_q/work]} { vlib sim/questa/work_q/work }
vmap work sim/questa/work_q/work
set fp [open rtl.f]
foreach f [split [string trim [read $fp]] "\n"] { vcom -2008 -quiet +cover=sbcef [string trim $f] }
close $fp
foreach f {tb_pkg tb_host tb_target tb_controller tb_hostbus tb_random} { vcom -2008 -quiet tb/$f.vhd }
set runs {
  {target_axil_200         tb_target     {}}
  {target_apb_100          tb_target     {-gG_APB=true -gG_CLK_KHZ=100000}}
  {target_reduced_axil_125 tb_target     {-gG_VARIANT=1 -gG_CLK_KHZ=125000}}
  {target_reduced_apb_160  tb_target     {-gG_VARIANT=1 -gG_APB=true -gG_CLK_KHZ=160000}}
  {target_minimum_axil_100 tb_target     {-gG_VARIANT=2 -gG_CLK_KHZ=100000}}
  {controller_axil_200     tb_controller {}}
  {controller_apb_100      tb_controller {-gG_APB=true -gG_CLK_KHZ=100000 -gG_SYNC=3}}
  {controller_axil_133     tb_controller {-gG_CLK_KHZ=133000}}
  {hostbus                 tb_hostbus    {}}
  {random_1                tb_random     {-gG_RUNS=300 -gG_SEED=1}}
  {random_2                tb_random     {-gG_RUNS=300 -gG_SEED=2}}
}
foreach r $runs {
  lassign $r name top gen
  # Access is needed because the upset tests force internal state registers
  eval vsim -quiet -coverage -t 1ps -voptargs=+acc -l sim/results_questa/$name.log $gen work.$top
  set NumericStdNoWarnings 1
  set StdArithNoWarnings 1
  run 300 ms
  coverage save sim/results_questa/$name.ucdb
  quit -sim
}
file delete -force sim/results_questa/all.ucdb
vcover merge -out sim/results_questa/all.ucdb {*}[glob sim/results_questa/*.ucdb]
# By design unit: instances of the same entity are merged
vcover report -bydu -details -output sim/results_questa/coverage.txt sim/results_questa/all.ucdb
quit -f
