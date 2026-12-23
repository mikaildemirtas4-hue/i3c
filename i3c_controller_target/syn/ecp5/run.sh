#!/usr/bin/env bash
################################################################################
# Project      : I3C Controller and Target
# File         : run.sh
# Author       : Mikail Demirtaş
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Created      : 2026-12-22
# Description  : Trial placement and routing for Lattice ECP5 (LFE5U-85F,
#                speed grade 6) with Yosys and nextpnr.
#                Usage: syn/ecp5/run.sh [top ...]
#                Results: syn/ecp5/out/summary.txt
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd); OUT=$ROOT/syn/ecp5/out
PNR=$(command -v nextpnr-ecp5 || command -v yowasp-nextpnr-ecp5) || { echo "nextpnr-ecp5 not found"; exit 1; }
[ $# -eq 0 ] && set -- i3c_target_axil i3c_target_apb i3c_controller_axil i3c_controller_apb
rm -rf "$OUT"; mkdir -p "$OUT/lib"; cd "$ROOT" || exit 1
ghdl -a --std=08 --workdir="$OUT/lib" $(cat rtl.f) || exit 1
cd "$OUT" || exit 1
one() {
  local t=$1
  yosys -m ghdl -p "ghdl --std=08 --workdir=$OUT/lib $t; synth_ecp5 -abc9 -top $t -json $t.json" > "$t.synth.log" 2>&1 || { echo "$t FAIL synthesis"; return 1; }
  "$PNR" --85k --speed 6 --package CABGA756 --json "$t.json" --freq 125 --seed 1 \
    --timing-allow-fail --lpf-allow-unconstrained > "$t.pnr.log" 2>&1 || { echo "$t FAIL place and route"; return 1; }
  rm -f "$t.json"
  awk -v t="$t" '/Max frequency for clock/{f=$(NF-5)} /TRELLIS_FF:/{ff=$3} /TRELLIS_COMB:/{c=$3} END{sub("/","",ff);sub("/","",c);printf "%s fmax_MHz=%s FF=%s COMB=%s\n",t,f,ff,c}' "$t.pnr.log"
}
export -f one; export OUT PNR
printf '%s\n' "$@" | xargs -P "$(nproc)" -I{} bash -c 'one {}' | sort | tee summary.txt
rm -rf lib
! grep -q FAIL summary.txt
