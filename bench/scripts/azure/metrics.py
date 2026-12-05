"""Exports Container App metrics from Azure Monitor to CSV.

Usage: metrics.py <container app resource id> <start ISO> <end ISO> <output dir>
Calls `az monitor metrics list` with the signed-in Azure CLI account.
"""

import csv
import json
import subprocess
import sys
from pathlib import Path

# metric, aggregation, output file, value column, conversion of the per-minute value
SERIES = [
    ("Replicas", "Maximum", "replicas.csv", "replicas", lambda v: v),
    ("Requests", "Total", "requests.csv", "requests_per_s", lambda v: v / 60),
    ("ResponseTime", "Average", "latency_avg.csv", "avg_ms", lambda v: v),
]


def fetch(resource, metric, aggregation, start, end):
    result = subprocess.run(
        [
            "az", "monitor", "metrics", "list",
            "--resource", resource,
            "--metrics", metric,
            "--aggregation", aggregation,
            "--interval", "PT1M",
            "--start-time", start,
            "--end-time", end,
            "-o", "json",
        ],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        print(f"{metric}: {result.stderr.strip().splitlines()[-1:]}", file=sys.stderr)
        return None
    body = json.loads(result.stdout)
    key = aggregation.lower()
    points = {}
    for value in body.get("value", []):
        for series in value.get("timeseries", []):
            for point in series.get("data", []):
                if point.get(key) is not None:
                    # Several series (one per status code for Requests) are summed per minute.
                    points[point["timeStamp"]] = points.get(point["timeStamp"], 0.0) + float(point[key])
    return sorted(points.items())


def main(resource, start, end, output):
    out = Path(output)
    out.mkdir(parents=True, exist_ok=True)
    for metric, aggregation, file, column, convert in SERIES:
        rows = fetch(resource, metric, aggregation, start, end)
        if rows is None:
            continue
        with open(out / file, "w", newline="") as handle:
            writer = csv.writer(handle)
            writer.writerow(["time", column])
            writer.writerows((time, round(convert(value), 3)) for time, value in rows)
        print(f"{file}: {len(rows)} points")


if __name__ == "__main__":
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    main(*sys.argv[1:])
