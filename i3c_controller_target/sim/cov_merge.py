#!/usr/bin/env python3
################################################################################
# Project      : I3C Controller and Target
# File         : cov_merge.py
# Author       : Mikail Demirtaş
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Created      : 2026-12-22
# Description  : Merges the coverage exports of several NVC runs per entity
#                and source line.
#                Usage: cov_merge.py RTL_DIR OUT.md run1.xml [run2.xml ...]
#                A line counts as covered when any instance in any run
#                executed it. A decision counts as covered when one instance
#                in one run took all of its outcomes.
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

import os
import re
import sys
import xml.etree.ElementTree as ET

rtl, out, runs = sys.argv[1], sys.argv[2], sys.argv[3:]
src = {}
for f in sorted(os.listdir(rtl)):
    text = open(os.path.join(rtl, f)).read()
    for m in re.finditer(r'^entity (\w+) is|^package (\w+) is', text, re.M):
        src[(m.group(1) or m.group(2)).upper()] = f
lines, branches, cache = {}, {}, {}


def text_of(k):
    if k[0] not in cache:
        cache[k[0]] = open(os.path.join(rtl, k[0])).read().split('\n')
    return cache[k[0]][k[1] - 1]


for r in runs:
    for c in ET.parse(r).iter('class'):
        f = src.get(c.get('name').split('(')[0].split('.')[-1])
        if not f:
            continue
        for l in c.iter('line'):
            k = (f, int(l.get('number')))
            if l.get('branch') == 'true':
                # NVC exports case choices with 0 %. A choice is covered when the
                # statements below it are, so it is judged by statement coverage.
                if re.match(r'\s*(when\b|\|)', text_of(k)):
                    continue
                pct = float(l.get('condition-coverage').split()[0])
                branches[k] = max(branches.get(k, 0.0), pct)
            else:
                lines[k] = max(lines.get(k, 0), int(l.get('hits')))
md = ['| File | Statement lines | Covered | Decision lines | Covered |', '|---|---|---|---|---|']
tot = [0, 0, 0, 0]
for f in sorted({k[0] for k in list(lines) + list(branches)}):
    a = [v for k, v in lines.items() if k[0] == f]
    b = [v for k, v in branches.items() if k[0] == f]
    n = [len(a), sum(v > 0 for v in a), len(b), sum(v >= 100 for v in b)]
    tot = [x + y for x, y in zip(tot, n)]
    md.append(f'| {f} | {n[0]} | {n[1]} | {n[2]} | {n[3]} |')
md.append(f'| **Total** | {tot[0]} | {tot[1]} | {tot[2]} | {tot[3]} |')
md += ['', '## Items not covered', '', '| Location | Kind | Source |', '|---|---|---|']
for k, kind in sorted([(k, 'statement') for k, v in lines.items() if v == 0] +
                      [(k, f'decision {v:.0f} %') for k, v in branches.items() if v < 100]):
    md.append(f'| {k[0]}:{k[1]} | {kind} | `{text_of(k).strip()}` |')
open(out, 'w').write('\n'.join(md) + '\n')
print('\n'.join(md))
