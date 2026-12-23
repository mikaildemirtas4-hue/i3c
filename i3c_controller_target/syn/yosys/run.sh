#!/usr/bin/env bash
################################################################################
# Project      : I3C Controller and Target
# File         : run.sh
# Author       : Mikail Demirtaş
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Created      : 2026-12-22
# Description  : Lint in VHDL-93 and VHDL-2008 mode and synthesis check with
#                GHDL and Yosys. Fails on latches, combinational loops and
#                multiple drivers.
#                Usage: syn/yosys/run.sh
#                Results: syn/yosys/out
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd); OUT=$ROOT/syn/yosys/out
rm -rf "$OUT"; mkdir -p "$OUT/w93" "$OUT/w08"; cd "$ROOT" || exit 1
ghdl -a --std=93 --mb-comments --workdir="$OUT/w93" -Wall $(cat rtl.f) > "$OUT/lint_93.log" 2>&1 || { echo "FAIL VHDL-93 analysis"; exit 1; }
ghdl -a --std=08 --workdir="$OUT/w08" -Wall $(cat rtl.f) > "$OUT/lint_08.log" 2>&1 || { echo "FAIL VHDL-2008 analysis"; exit 1; }
one() {
  local t=$1
  yosys -m ghdl -p "ghdl --std=08 --workdir=$OUT/w08 $t; hierarchy -top $t; proc; flatten; check -assert; select -assert-none t:\$dlatch t:\$adlatch t:\$dlatchsr; synth_xilinx -family xc7 -top $t -noiopad -noclkbuf; stat" > "$OUT/$t.log" 2>&1 || { echo "FAIL $t"; return 1; }
  awk -v t="$t" '/Number of cells/{l=0;f=0;c=0;m=0} $1~/^LUT[1-6]$/{l+=$2} $1~/^FD/{f+=$2} $1=="CARRY4"{c+=$2} $1~/^RAM/{m+=$2} /LCs/{lc=$NF} END{printf "%s LUT=%d FF=%d CARRY4=%d LUTRAM_primitives=%d estimated_LCs=%s\n",t,l,f,c,m,lc}' "$OUT/$t.log"
}
export -f one; export OUT
printf '%s\n' i3c_target_core i3c_controller_core i3c_target_axil i3c_target_apb i3c_controller_axil i3c_controller_apb | xargs -P "$(nproc)" -I{} bash -c 'one {}' | sort | tee "$OUT/summary.txt"
rm -rf "$OUT/w93" "$OUT/w08"
! grep -q FAIL "$OUT/summary.txt"
