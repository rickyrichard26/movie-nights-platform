#!/bin/bash
# Prints one line per second (HTTP code + latency) and a summary. Run from your laptop during any drill.
#   ./availability-probe.sh https://<alb-dns>/readyz 300
URL=${1:?alb url}; SECS=${2:-120}; ok=0; bad=0
for _ in $(seq 1 "$SECS"); do
  out=$(curl -ks -o /dev/null -m 3 -w '%{http_code} %{time_total}' "$URL" || echo "000 0")
  code=${out%% *}; echo "$(date -u +%T) $out"
  if [ "$code" = "200" ]; then ok=$((ok + 1)); else bad=$((bad + 1)); fi
  sleep 1
done
echo "SUMMARY ok=$ok failed=$bad total=$SECS"
