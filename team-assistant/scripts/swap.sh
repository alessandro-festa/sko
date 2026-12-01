#!/usr/bin/env bash
# The swap from the command line. In the UI it is: Blueprints → Team Assistant
# → Edit → LiteLLM values → change the model behind "assistant" → Save as New
# Version 1.1.0, then Workloads → Upgrade. This script does the same through the
# Kubernetes API (it applies blueprint/team-assistant-<version>.yaml if needed).
#
# Usage:
#   scripts/swap.sh status              # workload version/phase, active model, pod ages
#   scripts/swap.sh to 1.1.0            # upgrade the Team Assistant to a blueprint version
#   scripts/swap.sh rollback            # back to the last certified version (or: to 1.0.0)
#   scripts/swap.sh reset               # back to 1.0.0 (model-a) and delete blueprint 1.1.0
#
# Contexts: MGMT_CONTEXT = the management cluster running SUSE AI Factory;
# WL_CONTEXT = the GPU (workload) cluster. Defaults: current context for both.
# Needs kubectl, jq and yq.
set -euo pipefail

BP="${BP:-team-assistant}"
NS="${NS:-team-assistant}"
MGMT=(kubectl ${MGMT_CONTEXT:+--context "$MGMT_CONTEXT"})
WL=(kubectl ${WL_CONTEXT:+--context "$WL_CONTEXT"})
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# All AIWorkloads (one per target cluster) created from the Team Assistant blueprint.
workloads() {
  "${MGMT[@]}" get aiworkloads.ai-factory.suse.com -A -o json | jq -r --arg bp "$BP" \
    '.items[] | select(.spec.source.sourceType=="Blueprint" and .spec.source.blueprint.name==$bp) | "\(.metadata.namespace) \(.metadata.name)"'
}

# The model the gateway routes the alias "assistant" to, read from its live config.
active_model() {
  "${WL[@]}" -n "$NS" get cm litellm-config -o jsonpath='{.data.config\.yaml}' 2>/dev/null \
    | yq '.model_list[] | select(.model_name == "assistant") | .litellm_params.model' 2>/dev/null || echo "?"
}

status() {
  echo "Blueprint versions:"
  "${MGMT[@]}" get blueprints.ai-factory.suse.com -l "ai-factory.suse.com/blueprint-name=$BP" \
    -o custom-columns='NAME:.metadata.name,VERSION:.spec.version' --no-headers | sed 's/^/  /'
  echo "Workloads:"
  while read -r ns name; do
    [[ -n "$name" ]] || continue
    "${MGMT[@]}" -n "$ns" get aiworkloads.ai-factory.suse.com "$name" -o json | jq -r \
      '"  \(.metadata.name): wants \(.spec.source.blueprint.version), phase \(.status.phase // "?"), certified \(.status.deployedSource.version // "-")"'
  done < <(workloads)
  echo "Active model: $(active_model)"
  echo "Pods ($NS):"
  "${WL[@]}" -n "$NS" get pods --no-headers \
    -o custom-columns='POD:.metadata.name,STARTED:.status.startTime,PHASE:.status.phase' | grep -v Succeeded | sed 's/^/  /'
}

to_version() {
  local v="$1" n=0
  "${MGMT[@]}" get blueprints.ai-factory.suse.com -l "ai-factory.suse.com/blueprint-name=$BP,ai-factory.suse.com/blueprint-version=$v" -o name | grep -q . || {
    local f="$HERE/blueprint/$BP-$v.yaml"
    [[ -f "$f" ]] || { echo "blueprint $BP $v not found (and no $f)" >&2; exit 1; }
    echo "applying $f"; "${MGMT[@]}" apply -f "$f" >/dev/null
  }
  while read -r ns name; do
    [[ -n "$name" ]] || continue
    "${MGMT[@]}" -n "$ns" patch aiworkloads.ai-factory.suse.com "$name" --type=merge \
      -p "{\"spec\":{\"source\":{\"blueprint\":{\"version\":\"$v\"}}}}" >/dev/null
    echo "$name → $v"; n=$((n+1))
  done < <(workloads)
  [[ $n -gt 0 ]] || { echo "no AIWorkload from blueprint $BP (install 1.0.0 first)" >&2; exit 1; }
  echo "waiting for the gateway to serve the new model…"
  for _ in $(seq 1 60); do
    sleep 5
    if "${WL[@]}" -n "$NS" rollout status deploy/litellm --timeout=5s >/dev/null 2>&1; then break; fi
  done
  echo "Active model: $(active_model)"
}

case "${1:-status}" in
  status) status ;;
  to) to_version "${2:?version, e.g. 1.1.0}" ;;
  rollback)
    prev="$(while read -r ns name; do "${MGMT[@]}" -n "$ns" get aiworkloads.ai-factory.suse.com "$name" -o jsonpath='{.status.deployedSource.version}'; break; done < <(workloads))"
    cur="$(while read -r ns name; do "${MGMT[@]}" -n "$ns" get aiworkloads.ai-factory.suse.com "$name" -o jsonpath='{.spec.source.blueprint.version}'; break; done < <(workloads))"
    [[ -n "$prev" && "$prev" != "$cur" ]] || prev="1.0.0"
    to_version "$prev" ;;
  reset)
    to_version 1.0.0
    "${MGMT[@]}" delete blueprints.ai-factory.suse.com -l "ai-factory.suse.com/blueprint-name=$BP,ai-factory.suse.com/blueprint-version=1.1.0" --ignore-not-found
    echo "reset: 1.0.0 running, blueprint 1.1.0 deleted" ;;
  *) echo "usage: $0 {status|to <version>|rollback|reset}" >&2; exit 2 ;;
esac
