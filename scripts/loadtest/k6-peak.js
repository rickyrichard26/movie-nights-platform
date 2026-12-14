// Simulates a Friday-evening movie-night peak: ramp up, hold, ramp down.  k6 run -e BASE=https://<alb-dns> k6-peak.js
import http from "k6/http";
import { check, sleep } from "k6";
export const options = {
  insecureSkipTLSVerify: true, // self-signed cert on the ALB (ADR 0004)
  stages: [
    { duration: "2m", target: 60 },
    { duration: "6m", target: 150 },
    { duration: "3m", target: 0 },
  ],
  thresholds: { http_req_failed: ["rate<0.01"], http_req_duration: ["p(95)<1000"] },
};
export default function () {
  const base = __ENV.BASE;
  const r = http.post(`${base}/api/items`, JSON.stringify({ title: `Movie night ${__VU}-${__ITER}`, description: "popcorn" }), { headers: { "content-type": "application/json" } });
  check(r, { "created": (x) => x.status === 201 });
  check(http.get(`${base}/api/items?limit=20`), { "listed": (x) => x.status === 200 });
  sleep(0.3);
}
