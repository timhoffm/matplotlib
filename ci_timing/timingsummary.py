"""
Temporary pytest plugin for CI timing experiments (not intended for merging).

Collects per-test phase timings in the xdist controller and prints a summary:
summed test time, test-execution wall time, per-worker finish times and
utilisation, plus the CPU model.  A machine-readable line starting with
``TIMING-SUMMARY`` is printed for later aggregation.
"""
import collections
import json
import os
import platform
import subprocess
import time

_records = []  # (worker, nodeid, start, stop, duration)


def pytest_runtest_logreport(report):
    if os.environ.get("PYTEST_XDIST_WORKER"):
        return  # only aggregate in the controller (or a non-xdist run)
    node = getattr(report, "node", None)
    worker = node.gateway.id if node is not None else "main"
    path = report.nodeid.split("::")[0] or report.location[0]
    stop = getattr(report, "stop", None)
    if stop is None:  # pytest < 7.x: approximate with time of receipt
        stop = time.time()
    start = getattr(report, "start", stop - report.duration)
    _records.append((worker, path, start, stop, report.duration))


def _cpu_model():
    try:
        if platform.system() == "Linux":
            with open("/proc/cpuinfo") as f:
                for line in f:
                    if line.startswith("model name"):
                        return line.split(":", 1)[1].strip()
        elif platform.system() == "Darwin":
            return subprocess.run(
                ["sysctl", "-n", "machdep.cpu.brand_string"],
                capture_output=True, text=True).stdout.strip()
    except Exception:
        pass
    return platform.processor() or "unknown"


def pytest_terminal_summary(terminalreporter):
    if os.environ.get("PYTEST_XDIST_WORKER") or not _records:
        return
    t0 = min(r[2] for r in _records)
    t1 = max(r[3] for r in _records)
    wall = t1 - t0
    summed = sum(r[4] for r in _records)
    busy = collections.Counter()
    finish = {}
    for w, _, start, stop, dur in _records:
        busy[w] += dur
        finish[w] = max(finish.get(w, 0), stop - t0)
    n = len(busy)
    util = summed / (n * wall) if wall else 0
    by_file = collections.Counter()
    for _, path, _, _, dur in _records:
        by_file[path.rsplit("/", 1)[-1]] += dur
    summary = {
        "cpu": _cpu_model(), "ncpu": os.cpu_count(), "workers": n,
        "wall": round(wall, 1), "summed": round(summed, 1),
        "utilisation": round(util, 3),
        "finish": sorted(round(v, 1) for v in finish.values()),
        "top_files": {k: round(v, 1) for k, v in by_file.most_common(8)},
    }
    tr = terminalreporter
    tr.section("timing summary")
    tr.write_line(f"CPU: {summary['cpu']} ({summary['ncpu']} logical CPUs)")
    tr.write_line(f"workers: {n}  wall: {wall:.0f}s  summed test time: "
                  f"{summed:.0f}s  utilisation: {util:.0%}")
    tr.write_line(f"worker finish times (s): {summary['finish']}")
    tr.write_line("TIMING-SUMMARY " + json.dumps(summary))
