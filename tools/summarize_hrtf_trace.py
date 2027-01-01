"""Check and summarize Godot --hrtf-pressure --hrtf-trace output, one run per log."""
import argparse
import csv
import math
from pathlib import Path
import sys


def p95(rows):
    return sorted(row[2] for row in rows)[math.ceil(len(rows) * 0.95) - 1]


def summarize(path):
    stages = {"move": [], "recover": [], "resume": []}
    summaries = {}
    target = None
    listeners = None
    passed = False
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith(("ERROR:", "SCRIPT ERROR:", "[panic ")):
            raise ValueError("Godot reported an error")
        if not line.startswith("[HRTF] "):
            continue
        value = line[len("[HRTF] "):]
        if value.startswith("target="):
            if target is not None:
                raise ValueError("expected a single run")
            target = int(value.split("=")[1])
        elif value.startswith("listeners="):
            if listeners is not None:
                raise ValueError("duplicate listener count")
            listeners = int(value.split("=")[1])
            if listeners not in (1, 4):
                raise ValueError("unexpected listener count")
        elif value.startswith("trace,"):
            _, name, elapsed, limit, cost = value.split(",")
            rows = stages[name]
            ms, quota, percent = int(elapsed), int(limit), float(cost)
            if ms < 0 or (rows and ms <= rows[-1][0]) or not math.isfinite(percent) or percent < 0:
                raise ValueError(f"invalid sample: {line}")
            rows.append((ms, quota, percent))
        elif value == "RESULT: PASS":
            passed = True
        elif value.startswith(("failed ", "RESULT: FAIL")):
            raise ValueError(value)
        elif value.split(" ")[0] in stages:
            name, *pairs = value.split()
            if name in summaries:
                raise ValueError(f"{name}: duplicate phase")
            summaries[name] = dict(pair.split("=") for pair in pairs)
    if target is None or not passed:
        raise ValueError("missing target or PASS result")
    for name, rows in stages.items():
        expected = summaries[name]
        if not rows or len(rows) != int(expected["poses"]):
            raise ValueError(f"{name}: missing samples, enable --hrtf-trace")
        above = sum(r[2] > target for r in rows)
        if above != int(expected["above_target"]) or p95(rows) != float(expected["sampled_render_p95_pct"]):
            raise ValueError(f"{name}: samples disagree with summary")
        profiles = [None] * 5
        retries = None
        if listeners is not None:
            profiles = [int(expected[k]) for k in ("parametric", "low", "medium", "high", "changes")]
            if min(profiles) < 0 or sum(profiles[:-1]) != len(rows) or profiles[-1] > len(rows):
                raise ValueError(f"{name}: inconsistent HRTF profile counts")
            if "retries" in expected:
                retries = int(expected["retries"])
                if not 0 <= retries <= 2 * len(rows):
                    raise ValueError(f"{name}: unexpected motion probe retry count")
        # Include every sample in the full-phase result, including initial adaptation.
        for window, selected in [("all", rows), ("<500ms", [r for r in rows if r[0] < 500]),
                                 (">=500ms", [r for r in rows if r[0] >= 500]),
                                 ("<1000ms", [r for r in rows if r[0] < 1000]),
                                 (">=1000ms", [r for r in rows if r[0] >= 1000])]:
            if selected:
                yield [path.name, target, name, window, len(selected),
                       sum(r[2] > target for r in selected), p95(selected),
                       min(r[1] for r in selected), max(r[1] for r in selected),
                       max(r[2] for r in selected),
                       sum(a[1] != b[1] for a, b in zip(selected, selected[1:])),
                       round(sum(min(r[1], int(expected["playing"])) for r in selected) / len(selected), 1),
                       listeners, *(profiles if window == "all" else [None] * len(profiles)),
                       retries if window == "all" else None]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", nargs="+", type=Path)
    args = parser.parse_args()
    results = []
    for path in args.logs:
        try:
            results.extend(summarize(path))
        except (OSError, ValueError, KeyError) as error:
            parser.error(f"{path}: {error}")
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["log", "target_pct", "phase", "window", "samples", "above_target",
                     "p95_pct", "min_limit", "max_limit", "peak_pct", "limit_changes", "mean_eligible_slots",
                     "listeners", "parametric", "low", "medium", "high", "profile_changes", "probe_retries"])
    writer.writerows(results)


if __name__ == "__main__":
    main()
