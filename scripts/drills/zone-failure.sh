#!/bin/bash
# Zone drill - run on the k3s server (Session Manager):  sudo ./zone-failure.sh <az> [hold-seconds]
# Cordons + drains every node in <az>; pods must reschedule to the other zone while the ALB keeps answering.
set -uo pipefail
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
AZ=${1:?az e.g. us-east-1a}; HOLD=${2:-120}
nodes=$(kubectl get nodes -l topology.kubernetes.io/zone="$AZ" -o name)
echo "== $(date -u +%T) before"; kubectl get nodes -L topology.kubernetes.io/zone; kubectl -n movienights get pods -o wide
for n in $nodes; do kubectl cordon "$n"; done
for n in $nodes; do kubectl drain "$n" --ignore-daemonsets --delete-emptydir-data --force --timeout=120s; done
echo "== $(date -u +%T) zone $AZ drained"; kubectl -n movienights get pods -o wide
sleep "$HOLD"
for n in $nodes; do kubectl uncordon "$n"; done
echo "== $(date -u +%T) restored"; kubectl -n movienights get pods -o wide
