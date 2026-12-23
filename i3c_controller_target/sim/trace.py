#!/usr/bin/env python3
################################################################################
# Project      : I3C Controller and Target
# File         : trace.py
# Author       : Mikail Demirtaş
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Created      : 2026-12-22
# Description  : Builds the requirement to test trace matrix from the
#                regression logs.
#                Usage: trace.py IP_ROOT
#                The exit code is 1 when a check fails, a requirement has no
#                passing check, or a check names an unknown requirement.
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

import collections
import csv
import glob
import os
import re
import sys

root = sys.argv[1]
reqs = list(csv.DictReader(open(f'{root}/docs/requirements.csv')))
ids = {r['id'] for r in reqs}
methods = ('Test', 'Analysis', 'Inspection', 'Test and Analysis', 'Test and Inspection')
for r in reqs:
    if None in r or r['verification_method'] not in methods:
        sys.exit(f"malformed row {r['id']}")
hits = collections.defaultdict(lambda: collections.defaultdict(lambda: [0, 0]))
runs = collections.defaultdict(set)
for log in sorted(glob.glob(f'{root}/sim/results/*.log')):
    for line in open(log):
        if line.startswith('CHK;'):
            _, req, res, tc, *_ = line.rstrip('\n').split(';')
            tc = re.sub(r'_seed_\d+$', '', tc)
            hits[req][tc][0 if res == 'PASS' else 1] += 1
            runs[req].add(os.path.basename(log)[:-4])
code = collections.defaultdict(set)
for f in sorted(glob.glob(f'{root}/rtl/*.vhd')):
    m = re.search(r'-- Requirements : (.*?)-- Description', open(f).read(), re.S)
    for a, b in re.findall(r'(\d{3})(?:-(\d{3}))?', m.group(1) if m else ''):
        for n in range(int(a), int(b or a) + 1):
            code[f'I3C-CT-REQ-{n:03d}'].add(os.path.basename(f))
bad = [f'unknown requirement {k}' for k in hits if k not in ids]
with open(f'{root}/sim/results/trace_matrix.csv', 'w', newline='') as f:
    w = csv.writer(f, lineterminator='\n')
    w.writerow(['requirement', 'title', 'method', 'design_units', 'test_cases', 'checks_passed', 'checks_failed', 'runs', 'status'])
    for r in reqs:
        h = hits.get(r['id'], {})
        ok, ko = sum(v[0] for v in h.values()), sum(v[1] for v in h.values())
        if 'Test' in r['verification_method']:
            status = 'PASS' if ok and not ko else 'FAIL' if ko else 'NO TEST'
        else:
            status = 'see verification report'
        if status in ('FAIL', 'NO TEST'):
            bad.append(f"{r['id']} {status}")
        if not code[r['id']]:
            bad.append(f"{r['id']} has no design unit")
        w.writerow([r['id'], r['title'], r['verification_method'], ' '.join(sorted(code[r['id']])),
                    ' '.join(sorted(h)), ok, ko, len(runs.get(r['id'], ())), status])
print('\n'.join(bad) if bad else f'trace complete: {len(reqs)} requirements')
sys.exit(1 if bad else 0)
