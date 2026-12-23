#!/usr/bin/env python3
################################################################################
# Project      : I3C VIP
# File         : run.py
# Author       : Mikail Demirtaş
# Created      : 2026-12-22
# Copyright    : (c) 2026 Mikail Demirtaş. All rights reserved.
# License      : Evaluation license, see LICENSE.md
# Description  : Runs the self-test and writes results, coverage and
#                traceability. A test passes only if the simulator returns 0
#                and the UVM summary shows 0 errors and 0 fatals.
#                Usage: run.py --sim build/obj/sim --out build/results
#                [--jobs 4] [--seeds 5] [--items 300] [--only smoke,daa]
################################################################################
# Version  Date        Author               Change
# 1.0.0    2026-12-22  Mikail Demirtaş      First release
################################################################################

import argparse, concurrent.futures as cf, csv, os, re, subprocess, sys, time
import xml.etree.ElementTree as ET
from pathlib import Path

HOME = Path(__file__).resolve().parent.parent
RANDOM_TEST = "i3c_random_test"
# Verilator is a two-state simulator. questa.do runs this test.
FOUR_STATE_TESTS = ["i3c_unknown_test"]


def find_tests():
    found = []
    for f in sorted((HOME / "tests").glob("*.svh")):
        found += re.findall(r"^class (i3c_\w+_test) extends", f.read_text(), re.M)
    return [t for t in found if t != "i3c_base_test" and t not in FOUR_STATE_TESTS]


def run_one(sim, out, name, test, seed, items, timeout):
    d = out / name
    d.mkdir(parents=True, exist_ok=True)
    cov = d / "coverage.dat"
    if cov.exists():
        cov.unlink()
    cmd = [str(sim), f"+UVM_TESTNAME={test}", "+UVM_NO_RELNOTES",
           f"+verilator+seed+{seed}", f"+I3C_ITEMS={items}"]
    t0 = time.time()
    try:
        p = subprocess.run(cmd, cwd=d, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           timeout=timeout)
        log, rc = p.stdout.decode(errors="replace"), p.returncode
    except subprocess.TimeoutExpired as e:
        log, rc = (e.stdout or b"").decode(errors="replace") + "\nTIMEOUT\n", "timeout"
    (d / "run.log").write_text(log)

    def count(sev):
        m = re.search(rf"^UVM_{sev} :\s+(\d+)", log, re.M)
        return int(m.group(1)) if m else None
    err, fat = count("ERROR"), count("FATAL")
    first = re.search(r"^(?:UVM_(?:ERROR|FATAL) [^:\n].*|%Error.*|TIMEOUT)$", log, re.M)
    rules = {m[0]: tuple(map(int, m[1:])) for m in
             re.findall(r"^ (I3C_\w+)\s+(\d+)\s+(\d+)\s+(\d+)\s*$", log, re.M)}
    return dict(name=name, test=test, seed=seed, rc=rc, errors=err, fatals=fat,
                passed=(rc == 0 and err == 0 and fat == 0), seconds=round(time.time() - t0, 2),
                reqs=sorted(set(re.findall(r"\[REQ\] (I3C-VIP-REQ-\d+)", log))),
                rules=rules, first=first.group(0) if first else "", cov=cov)


def merge_coverage(results):
    """Adds the covergroup bin counts of all passing tests."""
    bins = {}
    for r in results:
        if not r["passed"] or not r["cov"].exists():
            continue
        for line in r["cov"].read_text(errors="replace").splitlines():
            m = re.match(r"C '(.*)' (\d+)$", line)
            if not m:
                continue
            keys = dict(re.findall(r"\x01([^\x02]+)\x02([^\x01]*)", m.group(1)))
            if keys.get("t") != "covergroup":
                continue
            h = keys.get("h", "").split("::")[-1]
            bins[h] = bins.get(h, 0) + int(m.group(2))
    return bins


def table(rows, head):
    return "\n".join(["| " + " | ".join(head) + " |", "|" + "---|" * len(head)] +
                     ["| " + " | ".join(str(c) for c in r) + " |" for r in rows]) + "\n"


def write_csv(path, head, rows):
    with open(path, "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(head)
        w.writerows(rows)


def main():
    ap = argparse.ArgumentParser(description="Self-test regression of the I3C VIP")
    ap.add_argument("--sim", type=Path, required=True)
    ap.add_argument("--out", type=Path, default=Path("build/results"))
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 1)
    ap.add_argument("--seeds", type=int, default=1, help="number of seeds of the random test")
    ap.add_argument("--first-seed", type=int, default=1)
    ap.add_argument("--items", type=int, default=300, help="items per random run")
    ap.add_argument("--only", default="", help="comma list, i3c_ and _test may be left out")
    ap.add_argument("--timeout", type=int, default=300, help="seconds per test")
    a = ap.parse_args()
    sim, out = a.sim.resolve(), a.out.resolve()
    if not sim.is_file():
        sys.exit(f"Simulator not found: {sim}")
    out.mkdir(parents=True, exist_ok=True)

    tests = find_tests()
    if a.only:
        want = [n.strip() for n in a.only.split(",")]
        want = [n if n.startswith("i3c_") else f"i3c_{n}_test" for n in want]
        unknown = set(want) - set(tests)
        if unknown:
            sys.exit("Unknown test: " + ", ".join(sorted(unknown)))
        tests = want
    jobs = []
    for t in tests:
        if t == RANDOM_TEST:
            jobs += [(f"{t}_s{s}", t, s) for s in range(a.first_seed, a.first_seed + a.seeds)]
        else:
            jobs.append((t, t, a.first_seed))
    with cf.ThreadPoolExecutor(max(1, a.jobs)) as ex:
        res = list(ex.map(lambda j: run_one(sim, out, *j, a.items, a.timeout), jobs))

    for r in res:
        print(f"{'PASS' if r['passed'] else 'FAIL'}  {r['name']:<32} {r['seconds']:>7} s  {r['first'][:150]}")

    write_csv(out / "results.csv", ["name", "test", "seed", "result", "return_code", "uvm_errors", "uvm_fatals", "seconds"],
              [[r["name"], r["test"], r["seed"], "PASS" if r["passed"] else "FAIL", r["rc"],
                r["errors"], r["fatals"], r["seconds"]] for r in res])

    suite = ET.Element("testsuite", name="i3c_vip", tests=str(len(res)),
                       failures=str(sum(not r["passed"] for r in res)))
    for r in res:
        c = ET.SubElement(suite, "testcase", classname="i3c_vip", name=r["name"], time=str(r["seconds"]))
        if not r["passed"]:
            msg = r["first"] or f"return code {r['rc']}, UVM summary {r['errors']}/{r['fatals']}"
            ET.SubElement(c, "failure", message=re.sub(r"[^\x20-\x7e]", "?", msg))
    ET.ElementTree(suite).write(out / "junit.xml", encoding="utf-8", xml_declaration=True)

    # Checker rules: evaluated and provoked, over passing tests
    rules = {}
    for r in res:
        if r["passed"]:
            for k, v in r["rules"].items():
                o = rules.setdefault(k, [0, 0])
                o[0] += v[0]
                o[1] += v[1]
    write_csv(out / "rules.csv", ["rule", "evaluated", "violations_seen"], [[k, *v] for k, v in rules.items()])

    bins = merge_coverage(res)
    holes = [b for b, n in bins.items() if n == 0]
    write_csv(out / "coverage.csv", ["bin", "hits"], sorted(bins.items()))
    pct = 100.0 * (len(bins) - len(holes)) / len(bins) if bins else 0.0

    reqs = list(csv.DictReader(open(HOME / "docs/do254/requirements.csv", newline="")))
    known = {q["id"] for q in reqs}
    rows, open_reqs = [], []
    for q in reqs:
        by = [r for r in res if q["id"] in r["reqs"]]
        if not by:
            status = "NO TEST"
        else:
            status = "PASS" if all(r["passed"] for r in by) else "FAIL"
        if status != "PASS":
            open_reqs.append((q["id"], q["title"], status, q["verification_method"]))
        rows.append([q["id"], q["title"], q["verification_method"],
                     " ".join(sorted({r["test"] for r in by})), status])
    undefined = sorted({i for r in res for i in r["reqs"]} - known)
    head = ["requirement", "title", "verification_method", "tests", "result"]
    write_csv(out / "traceability.csv", head, rows)
    md = "# Traceability: requirement to test to result\n\n" + table(rows, head)
    md += "\n## Requirements without a passing test\n\n"
    md += table(open_reqs, ["requirement", "title", "state", "verification_method"]) if open_reqs else "None.\n"
    if undefined:
        md += "\nTests name requirements that are not defined: " + ", ".join(undefined) + "\n"
    (out / "traceability.md").write_text(md)

    bad = sum(not r["passed"] for r in res)
    silent = [k for k, v in rules.items() if v[1] == 0]
    print(f"\n{len(res) - bad} of {len(res)} runs passed")
    print(f"Requirements with passing tests: {len(reqs) - len(open_reqs)} of {len(reqs)}")
    print(f"Functional coverage bins hit: {len(bins) - len(holes)} of {len(bins)} ({pct:.1f} %)")
    if holes:
        print("  not hit: " + ", ".join(sorted(holes)))
    if silent:
        print("Checker rules never provoked: " + ", ".join(silent))
    if undefined:
        print("Undefined requirements: " + ", ".join(undefined))
    print(f"Reports in {out}")
    return 1 if bad or undefined else 0


if __name__ == "__main__":
    sys.exit(main())
