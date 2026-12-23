#!/usr/bin/env bash
################################################################################
# Project      : I3C Controller and Target
# File         : regress.sh
# Author       : Mikail Demirtaş
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Created      : 2026-12-22
# Description  : Full regression in NVC (1.16 or later) with code coverage
#                and requirement trace.
#                Usage: sim/regress.sh
#                Results: sim/results/*.log, regression.txt, coverage.md,
#                trace_matrix.csv
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=${WORK:-$(mktemp -d)}
RES=$ROOT/sim/results
JOBS=${JOBS:-$(nproc)}
mkdir -p "$RES"
rm -f "$RES"/*.log "$RES"/*.md "$RES"/*.csv "$RES"/*.txt

run() {  # name top coverage generics...
  local name=$1 top=$2 cov=$3; shift 3
  local d=$WORK/$name
  mkdir -p "$d" && cd "$d" || return 1
  {
    nvc --std=2008 -a --relaxed $(sed "s#^#$ROOT/#" "$ROOT/rtl.f") \
        "$ROOT/tb/tb_pkg.vhd" "$ROOT/tb/tb_host.vhd" "$ROOT/tb/$top.vhd" &&
    nvc --std=2008 -e --jit $cov "$@" "$top" &&
    nvc --std=2008 -r --ieee-warnings=off --stop-time=300ms "$top"
  } > "$RES/$name.log" 2>&1
  local rc=$?
  [ -n "$cov" ] && nvc --cover-export --format=cobertura -o cov.xml "$top.ncdb" >/dev/null 2>&1
  local sum; sum=$(grep '^SUM;' "$RES/$name.log" | tail -1)
  if [ $rc -eq 0 ] && [ "${sum##*;}" = 0 ]; then echo "PASS $name $sum"; else echo "FAIL $name rc=$rc $sum"; fi
}
export -f run; export ROOT WORK RES
COV=--cover=statement,branch
{
cat <<EOF
target_axil_200 tb_target $COV
target_apb_100 tb_target $COV -gG_APB=true -gG_CLK_KHZ=100000
target_reduced_axil_125 tb_target $COV -gG_VARIANT=1 -gG_CLK_KHZ=125000
target_reduced_apb_160 tb_target $COV -gG_VARIANT=1 -gG_APB=true -gG_CLK_KHZ=160000
target_minimum_axil_100 tb_target $COV -gG_VARIANT=2 -gG_CLK_KHZ=100000
controller_axil_200 tb_controller $COV
controller_apb_100 tb_controller $COV -gG_APB=true -gG_CLK_KHZ=100000 -gG_SYNC=3
controller_axil_133 tb_controller $COV -gG_CLK_KHZ=133000
hostbus tb_hostbus $COV
random_1 tb_random - -gG_RUNS=300 -gG_SEED=1
random_2 tb_random - -gG_RUNS=300 -gG_SEED=2
random_3 tb_random - -gG_RUNS=300 -gG_SEED=3
EOF
} | xargs -P "$JOBS" -L 1 bash -c 'n=$0; t=$1; c=$2; shift 2; [ "$c" = - ] && c=; run "$n" "$t" "$c" "$@"' | sort | tee "$RES/regression.txt"
python3 "$ROOT/sim/cov_merge.py" "$ROOT/rtl" "$RES/coverage.md" "$WORK"/*/cov.xml > /dev/null
[ -f "$ROOT/docs/requirements.csv" ] && python3 "$ROOT/sim/trace.py" "$ROOT"
! grep -q FAIL "$RES/regression.txt"
