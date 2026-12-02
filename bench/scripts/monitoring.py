"""Exports Cloud Run time series from the Cloud Monitoring API to CSV.

Usage: monitoring.py <project> <service> <start ISO> <end ISO> <output dir>
Authenticates with the token of the active gcloud account.
"""

import csv
import json
import subprocess
import sys
import urllib.parse
import urllib.request
from pathlib import Path

API = "https://monitoring.googleapis.com/v3/projects/{project}/timeSeries"

# metric, aligner, reducer, output file, value column
SERIES = [
    ("run.googleapis.com/container/instance_count", "ALIGN_MAX", "REDUCE_SUM", "instances.csv", "instances"),
    ("run.googleapis.com/request_count", "ALIGN_RATE", "REDUCE_SUM", "requests.csv", "requests_per_s"),
    ("run.googleapis.com/request_latencies", "ALIGN_DELTA", "REDUCE_PERCENTILE_95", "latency_p95.csv", "p95_ms"),
]


def token() -> str:
    return subprocess.run(
        ["gcloud", "auth", "print-access-token"], check=True, capture_output=True, text=True
    ).stdout.strip()


def fetch(project, service, metric, aligner, reducer, start, end, bearer):
    params = {
        "filter": f'metric.type="{metric}" AND resource.labels.service_name="{service}"',
        "interval.startTime": start,
        "interval.endTime": end,
        "aggregation.alignmentPeriod": "60s",
        "aggregation.perSeriesAligner": aligner,
        "aggregation.crossSeriesReducer": reducer,
    }
    points, page = [], None
    while True:
        query = dict(params, **({"pageToken": page} if page else {}))
        request = urllib.request.Request(
            API.format(project=project) + "?" + urllib.parse.urlencode(query),
            headers={"Authorization": f"Bearer {bearer}"},
        )
        with urllib.request.urlopen(request) as response:
            body = json.load(response)
        for series in body.get("timeSeries", []):
            for point in series["points"]:
                value = point["value"]
                number = value.get("doubleValue", value.get("int64Value", 0))
                points.append((point["interval"]["endTime"], float(number)))
        page = body.get("nextPageToken")
        if not page:
            return sorted(points)


def main(project, service, start, end, output):
    out = Path(output)
    out.mkdir(parents=True, exist_ok=True)
    bearer = token()
    for metric, aligner, reducer, file, column in SERIES:
        rows = fetch(project, service, metric, aligner, reducer, start, end, bearer)
        with open(out / file, "w", newline="") as handle:
            writer = csv.writer(handle)
            writer.writerow(["time", column])
            writer.writerows(rows)
        print(f"{file}: {len(rows)} points")


if __name__ == "__main__":
    if len(sys.argv) != 6:
        sys.exit(__doc__)
    main(*sys.argv[1:])
