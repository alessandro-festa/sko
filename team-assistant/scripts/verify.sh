#!/usr/bin/env bash
# Checks for the Team Assistant.
#
#   scripts/verify.sh files       # the two Blueprint versions differ by exactly one line
#   scripts/verify.sh cluster     # live checks on the GPU (workload) cluster
#   scripts/verify.sh rehearsal   # swap 1.0.0 → 1.1.0 and roll back, with assertions
#
# Contexts: MGMT_CONTEXT = management cluster (SUSE AI Factory), WL_CONTEXT =
# workload cluster. Defaults: current context. Needs kubectl, jq and yq.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NS="${NS:-team-assistant}"
WL=(kubectl ${WL_CONTEXT:+--context "$WL_CONTEXT"})
PASS=0; FAIL=0
ok()   { echo "  ✔ $*"; PASS=$((PASS+1)); }
bad()  { echo "  ✖ $*"; FAIL=$((FAIL+1)); }
check(){ local d="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }

gw_call() { # path json -> response body, from inside the gateway pod
  local key; key="$("${WL[@]}" -n "$NS" get secret litellm-credentials -o jsonpath='{.data.PROXY_MASTER_KEY}' | base64 -d)"
  "${WL[@]}" -n "$NS" exec deploy/litellm -- python3 -c "
import json, sys, urllib.request, urllib.error
req = urllib.request.Request('http://localhost:4000' + sys.argv[1], data=sys.argv[2].encode(),
    headers={'Authorization': 'Bearer ' + sys.argv[3], 'Content-Type': 'application/json'})
try:
    print(urllib.request.urlopen(req, timeout=180).read().decode())
except urllib.error.HTTPError as e:
    print(json.dumps({'http_error': e.code, 'body': e.read().decode()[:400]}))
" "$1" "$2" "$key"; }
answers() { # model -> ok if the gateway returns a chat answer for it
  gw_call /v1/chat/completions "{\"model\":\"$1\",\"max_tokens\":200,\"messages\":[{\"role\":\"user\",\"content\":\"Reply with one word: ready\"}]}" \
    | jq -e '.choices[0].message' >/dev/null 2>&1; }
active() { "$HERE/scripts/swap.sh" status 2>/dev/null | sed -n 's/^Active model: //p'; }
start_of() { "${WL[@]}" -n "$NS" get pods --no-headers -o custom-columns='POD:.metadata.name,STARTED:.status.startTime' | awk -v p="^$1" '$1 ~ p {print $2; exit}'; }

files() {
  echo "== files"
  for f in "$HERE"/blueprint/*.yaml; do check "$(basename "$f") parses" yq -e '.spec.components | length == 4' "$f"; done
  check "1.0.0 → 1.1.0 is one line" env FROM_FILES=1 "$HERE/scripts/show-diff.sh"
}

cluster() {
  echo "== cluster ($NS)"
  check "namespace" "${WL[@]}" get ns "$NS"
  check "litellm-credentials" "${WL[@]}" -n "$NS" get secret litellm-credentials
  for p in models-model-a models-model-b models-embed models-deployment-router open-webui litellm milvus; do
    check "$p running" bash -c "\"\$@\" -n $NS get pods --no-headers | grep -E '^$p' | grep -q Running" _ "${WL[@]}"
  done
  answers assistant && ok "alias 'assistant' answers (→ $(active))" || bad "alias 'assistant' failed"
  answers model-a && ok "side by side: model-a answers" || bad "model-a failed"
  answers model-b && ok "side by side: model-b answers" || bad "model-b failed"
  gw_call /v1/embeddings '{"model":"embedding-model","input":["hotel limit Munich"]}' | jq -e '.data[0].embedding | length > 0' >/dev/null 2>&1 \
    && ok "embeddings (knowledge base)" || bad "embeddings failed"
}

rehearsal() {
  echo "== rehearsal (swap and roll back)"
  "$HERE/scripts/swap.sh" to 1.0.0 >/dev/null 2>&1
  local before; before="$(start_of open-webui)"
  [[ "$(active)" == openai/model-a ]] && ok "start: model-a answers the app" || bad "start state is not model-a ($(active))"
  "$HERE/scripts/swap.sh" to 1.1.0 && sleep 10
  [[ "$(active)" == openai/model-b ]] && ok "after the swap: model-b answers the same alias" || bad "swap did not reroute ($(active))"
  answers assistant && ok "alias answers after the swap" || bad "alias failed after the swap"
  [[ "$(start_of open-webui)" == "$before" ]] && ok "Open WebUI not restarted by the swap" || bad "Open WebUI restarted"
  check "one change between versions (cluster)" "$HERE/scripts/show-diff.sh"
  "$HERE/scripts/swap.sh" rollback && sleep 10
  [[ "$(active)" == openai/model-a ]] && ok "rollback: model-a answers again" || bad "rollback failed ($(active))"
  [[ "$(start_of open-webui)" == "$before" ]] && ok "Open WebUI still untouched after rollback" || bad "Open WebUI restarted on rollback"
}

case "${1:-files}" in
  files) files ;;
  cluster) cluster ;;
  rehearsal) rehearsal ;;
  *) echo "usage: $0 {files|cluster|rehearsal}"; exit 2 ;;
esac
echo; echo "passed: $PASS  failed: $FAIL"
[[ $FAIL -eq 0 ]]
