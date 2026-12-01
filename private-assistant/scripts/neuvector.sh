#!/usr/bin/env bash
# SUSE Security (NeuVector) helpers for the private-assistant namespace, using
# the controller REST API. Authenticate with a NeuVector API key ("<name>:<secret>",
# create one in SUSE Security → Settings → API Keys) in NV_APIKEY.
#
# Flow:
#   1. Install the blueprint; switch to Discover and exercise the app (upload,
#      chat, RAG) so SUSE Security learns every legitimate connection/process:
#        scripts/neuvector.sh discover
#   2. Lock it down. Unlearned connections (e.g. to the internet) are denied:
#        scripts/neuvector.sh protect
#   3. Run scripts/proof.sh; the violations show in the UI (Notifications →
#      Security Events / Network Activity), or here:
#        scripts/neuvector.sh violations
#   4. Keep the learned policy as code (CRDs) to re-apply later:
#        scripts/neuvector.sh export > learned-policy.yaml
#
# Usage: scripts/neuvector.sh {status|discover|monitor|protect|violations|export}
# Env:   NV_APIKEY (required unless NV_SECRET names a Secret holding it under
#        key agent-api-key), NS (default private-assistant), KUBECONFIG = the
#        workload cluster.
set -euo pipefail

NS="${NS:-private-assistant}"
NV_NS="${NV_NS:-cattle-neuvector-system}"
NV_SECRET="${NV_SECRET:-}"
LOCAL_PORT="${LOCAL_PORT:-10443}"
BASELINE="${BASELINE:-zero-drift}"   # process baseline in Protect: zero-drift | basic

need() { command -v "$1" >/dev/null || { echo "missing tool: $1" >&2; exit 1; }; }
need kubectl; need jq; need curl

APIKEY="${NV_APIKEY:-}"
if [[ -z "$APIKEY" && -n "$NV_SECRET" ]]; then
  APIKEY="$(kubectl -n "$NV_NS" get secret "$NV_SECRET" -o jsonpath='{.data.agent-api-key}' | base64 -d)"
fi
[[ -n "$APIKEY" ]] || { echo "no API key: set NV_APIKEY (SUSE Security → Settings → API Keys)" >&2; exit 1; }

kubectl -n "$NV_NS" port-forward svc/neuvector-svc-controller-api "$LOCAL_PORT:10443" >/dev/null 2>&1 &
PF=$!
trap 'kill $PF 2>/dev/null || true' EXIT
for _ in $(seq 1 30); do curl -sk -o /dev/null "https://127.0.0.1:$LOCAL_PORT" && break; sleep 0.3; done

api() { # method path [json]
  curl -sk -X "$1" "https://127.0.0.1:$LOCAL_PORT$2" \
    -H "X-Auth-Apikey: $APIKEY" -H 'Content-Type: application/json' ${3:+-d "$3"}
}

# Learned services of the namespace ("<workload>.<ns>"), from the nv.* groups.
services() {
  api GET "/v1/group?scope=local" | jq -r --arg ns "$NS" \
    '.groups[] | select(.domain==$ns and (.name|startswith("nv."))) | .name | sub("^nv\\.";"")'
}

set_mode() {
  local mode="$1"; local svcs
  svcs="$(services | jq -R . | jq -sc .)"
  [[ "$svcs" != "[]" ]] || { echo "no learned groups in $NS yet (exercise the app first)" >&2; exit 1; }
  local body
  if [[ "$mode" == "Protect" ]]; then
    body="$(jq -nc --argjson s "$svcs" --arg m "$mode" --arg b "$BASELINE" '{config:{services:$s, policy_mode:$m, baseline_profile:$b}}')"
  else
    body="$(jq -nc --argjson s "$svcs" --arg m "$mode" '{config:{services:$s, policy_mode:$m}}')"
  fi
  api PATCH /v1/service/config "$body" >/dev/null
  echo "$mode: $(echo "$svcs" | jq -r 'join(", ")')"
}

case "${1:-status}" in
  status)
    api GET "/v1/group?scope=local" | jq -r --arg ns "$NS" \
      '.groups[] | select(.domain==$ns and (.name|startswith("nv."))) | "\(.name)\t\(.policy_mode)\t\(.profile_mode // "")"' | column -t ;;
  discover) set_mode Discover ;;
  monitor)  set_mode Monitor ;;
  protect)  set_mode Protect ;;
  violations)
    api GET "/v1/log/violation?start=0&limit=200" | jq -r --arg ns "$NS" \
      '.violations[]? | select(.client_domain==$ns or .server_domain==$ns)
       | "\(.reported_at)  \(.client_name) → \(.server_name // .server_ip):\(.server_port)  \(.policy_action)"' | tail -20
    api GET "/v1/log/incident?start=0&limit=200" | jq -r --arg ns "$NS" \
      '.incidents[]? | select(.workload_domain==$ns) | "\(.reported_at)  \(.name)  \(.workload_name)  \(.action // "")"' | tail -10 ;;
  export)
    groups="$(services | sed 's/^/nv./' | jq -R . | jq -sc .)"
    api POST /v1/file/group "$(jq -nc --argjson g "$groups" '{groups:$g, policy_mode:"Protect"}')" ;;
  *) echo "usage: $0 {status|discover|monitor|protect|violations|export}" >&2; exit 2 ;;
esac
