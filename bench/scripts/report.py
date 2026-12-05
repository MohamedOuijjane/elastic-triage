"""Builds report.md and charts from a results directory.

Usage: report.py <results dir>
Reads, when present: <service>/k6-summary.json, <service>/*.csv, <service>/scale-to-zero.txt,
coldstart.csv. Cloud Run runs write instances.csv and latency_p95.csv; Azure Container Apps runs
write replicas.csv and latency_avg.csv.
"""

import csv
import json
import statistics
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402


def read_csv(path):
    with open(path, newline="") as handle:
        return list(csv.DictReader(handle))


def k6_row(service_dir):
    summary = json.loads((service_dir / "k6-summary.json").read_text())
    m = summary["metrics"]
    peak = None
    for file, column in (("instances.csv", "instances"), ("replicas.csv", "replicas")):
        if (service_dir / file).exists():
            peak = max((float(r[column]) for r in read_csv(service_dir / file)), default=0)
    zero = None
    zero_file = service_dir / "scale-to-zero.txt"
    if zero_file.exists():
        for line in zero_file.read_text().splitlines():
            if line.startswith("scale_to_zero_seconds="):
                zero = line.split("=", 1)[1]
    return {
        "service": service_dir.name,
        "p95_ms": f"{m['http_req_duration']['values']['p(95)']:.1f}",
        "errors_pct": f"{m['http_req_failed']['values']['rate'] * 100:.2f}",
        "throughput": f"{m['http_reqs']['values']['rate']:.1f}",
        "max_instances": "n/a" if peak is None else f"{peak:.0f}",
        "scale_to_zero_s": zero or "n/a",
    }


def chart(results, file, column, title, ylabel):
    figure, axis = plt.subplots(figsize=(8, 3.5))
    plotted = False
    for service_dir in sorted(p for p in results.iterdir() if (p / file).exists()):
        rows = read_csv(service_dir / file)
        if rows:
            axis.plot(range(len(rows)), [float(r[column]) for r in rows], label=service_dir.name)
            plotted = True
    if not plotted:
        plt.close(figure)
        return None
    axis.set_title(title)
    axis.set_xlabel("minutes since start")
    axis.set_ylabel(ylabel)
    axis.legend()
    axis.grid(alpha=0.3)
    name = file.replace(".csv", ".png")
    figure.tight_layout()
    figure.savefig(results / name, dpi=120)
    plt.close(figure)
    return name


def coldstart(results):
    path = results / "coldstart.csv"
    if not path.exists():
        return [], None
    rows = [r for r in read_csv(path) if r["status"] == "200"]
    by_service = {}
    for row in rows:
        by_service.setdefault(row["service"], []).append(int(row["time_to_first_response_ms"]))
    table = [
        {
            "service": service,
            "runs": len(values),
            "median_ms": int(statistics.median(values)),
            "min_ms": min(values),
            "max_ms": max(values),
        }
        for service, values in sorted(by_service.items())
    ]
    figure, axis = plt.subplots(figsize=(6, 3.5))
    axis.boxplot(list(by_service.values()), tick_labels=list(by_service))
    axis.set_title("Time to first response from zero instances")
    axis.set_ylabel("ms")
    axis.grid(alpha=0.3)
    figure.tight_layout()
    figure.savefig(results / "coldstart.png", dpi=120)
    plt.close(figure)
    return table, "coldstart.png"


def markdown_table(rows):
    if not rows:
        return "_No data._\n"
    header = list(rows[0])
    lines = ["| " + " | ".join(header) + " |", "|" + "---|" * len(header)]
    lines += ["| " + " | ".join(str(r[h]) for h in header) + " |" for r in rows]
    return "\n".join(lines) + "\n"


def main(results_dir):
    results = Path(results_dir)
    load = [k6_row(p) for p in sorted(results.iterdir()) if (p / "k6-summary.json").exists()]
    charts = [
        chart(results, "instances.csv", "instances", "Instances", "instances"),
        chart(results, "latency_p95.csv", "p95_ms", "Latency p95 (Cloud Run)", "ms"),
        chart(results, "requests.csv", "requests_per_s", "Requests", "req/s"),
        chart(results, "replicas.csv", "replicas", "Replicas (Azure Monitor)", "replicas"),
        chart(results, "latency_avg.csv", "avg_ms", "Average response time (Azure Monitor)", "ms"),
    ]
    cold, cold_chart = coldstart(results)
    parts = [f"# Benchmark report — {results.name}\n", "## Load profile\n", markdown_table(load)]
    parts += [f"![{c}]({c})\n" for c in charts if c]
    parts += ["## Cold start\n", markdown_table(cold)]
    if cold_chart:
        parts.append(f"![cold start]({cold_chart})\n")
    (results / "report.md").write_text("\n".join(parts))
    print(results / "report.md")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
