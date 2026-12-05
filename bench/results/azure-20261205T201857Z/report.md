# Benchmark report — azure-20261205T201857Z

## Load profile

| service | p95_ms | errors_pct | throughput | max_instances | scale_to_zero_s |
|---|---|---|---|---|---|
| elastic-triage-fixed | 58.1 | 0.00 | 159.8 | 1 | n/a (min replicas > 0) |
| elastic-triage-native | 74.2 | 0.00 | 160.2 | 4 | 454 |

![requests.png](requests.png)

![replicas.png](replicas.png)

![latency_avg.png](latency_avg.png)

## Cold start

| service | runs | median_ms | min_ms | max_ms |
|---|---|---|---|---|
| elastic-triage-native | 5 | 27012 | 16666 | 34032 |

![cold start](coldstart.png)
