import http from 'k6/http';
import { check } from 'k6';
import { SharedArray } from 'k6/data';

// BASE_URL      service URL (required)
// PEAK_RPS      arrival rate at the peak        (default 200)
// PEAK          duration of the peak            (default 3m)
// SUMMARY_FILE  JSON summary written at the end (default summary.json)
const BASE_URL = (__ENV.BASE_URL || '').replace(/\/$/, '');
const PEAK_RPS = Number(__ENV.PEAK_RPS || 200);
const PEAK = __ENV.PEAK || '3m';
const SUMMARY_FILE = __ENV.SUMMARY_FILE || 'summary.json';

if (!BASE_URL) {
  throw new Error('BASE_URL is required');
}

const tickets = new SharedArray('tickets', () => JSON.parse(open('../data/tickets.json')));

export const options = {
  scenarios: {
    triage: {
      // Open model: requests keep arriving at the target rate even when the service slows down.
      executor: 'ramping-arrival-rate',
      startRate: 1,
      timeUnit: '1s',
      preAllocatedVUs: 50,
      maxVUs: 400,
      stages: [
        { duration: '1m', target: PEAK_RPS },
        { duration: PEAK, target: PEAK_RPS },
        { duration: '1m', target: 1 },
      ],
    },
  },
  thresholds: {
    http_req_duration: ['p(95)<300'],
    http_req_failed: ['rate<0.01'],
  },
};

export default function () {
  const ticket = tickets[Math.floor(Math.random() * tickets.length)];
  const response = http.post(`${BASE_URL}/api/v1/tickets/classify`, JSON.stringify(ticket), {
    headers: { 'Content-Type': 'application/json' },
  });
  check(response, { 'status is 200': (r) => r.status === 200 });
}

export function handleSummary(data) {
  const m = data.metrics;
  const line = (name, value) => `${name.padEnd(12)} ${value}\n`;
  const text =
    line('requests', m.http_reqs.values.count) +
    line('throughput', `${m.http_reqs.values.rate.toFixed(1)} req/s`) +
    line('p95', `${m.http_req_duration.values['p(95)'].toFixed(1)} ms`) +
    line('errors', `${(m.http_req_failed.values.rate * 100).toFixed(2)} %`) +
    line('dropped', m.dropped_iterations ? m.dropped_iterations.values.count : 0);
  return { stdout: text, [SUMMARY_FILE]: JSON.stringify(data, null, 2) };
}
