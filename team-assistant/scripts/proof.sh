#!/usr/bin/env bash
# Proof for "same app, new model" (paced, for a live demo):
#   1. the app calls the same alias, but the gateway routes it to another model
#   2. Open WebUI was not restarted (pod start time), only the gateway was
#   3. the app's own setting still says "assistant" (nothing to change in the app)
#
# Usage: scripts/proof.sh          # paced (Enter between steps)
#        AUTO=1 scripts/proof.sh   # no pauses
# KUBECONFIG / WL_CONTEXT = the workload cluster. Needs kubectl, jq and yq.
set -uo pipefail

NS="${NS:-team-assistant}"
AUTO="${AUTO:-0}"; TYPE_DELAY="${TYPE_DELAY:-0.025}"
WL=(kubectl ${WL_CONTEXT:+--context "$WL_CONTEXT"})
G=$'\e[32m'; Y=$'\e[33m'; B=$'\e[1m'; D=$'\e[2m'; N=$'\e[0m'

pause() { [[ "$AUTO" == 1 ]] && sleep 0.5 || read -rs; }
typed() { local shown="$1"; shift; printf '%s$ %s' "$B" "$N"
  for ((i=0; i<${#shown}; i++)); do printf '%s' "${shown:i:1}"; sleep "$TYPE_DELAY"; done; echo; "$@"; echo; }

KEY="$("${WL[@]}" -n "$NS" get secret litellm-credentials -o jsonpath='{.data.PROXY_MASTER_KEY}' | base64 -d)"
[[ -n "$KEY" ]] || { echo "litellm-credentials not found in $NS"; exit 1; }

who_answers() {
  local routed
  routed="$("${WL[@]}" -n "$NS" get cm litellm-config -o jsonpath='{.data.config\.yaml}' \
    | yq '.model_list[] | select(.model_name == "assistant") | .litellm_params.model')"
  echo "app asks for  : assistant"
  echo "gateway routes: ${Y}${B}${routed#openai/}${N}"
  "${WL[@]}" -n "$NS" exec deploy/litellm -- python3 -c '
import json, sys, urllib.request
req = urllib.request.Request("http://localhost:4000/v1/chat/completions",
    data=json.dumps({"model": "assistant", "max_tokens": 300,
      "messages": [{"role": "user", "content": "In one short sentence, greet the ACME team."}]}).encode(),
    headers={"Authorization": "Bearer " + sys.argv[1], "Content-Type": "application/json"})
body = json.loads(urllib.request.urlopen(req, timeout=180).read())
print("answer        :", (body["choices"][0]["message"].get("content") or "").strip()[:160])
' "$KEY"
}

ages() {
  "${WL[@]}" -n "$NS" get pods --no-headers \
    -o custom-columns='POD:.metadata.name,STARTED:.status.startTime' | grep -E '^(open-webui|litellm|milvus|models)' \
    | grep -vE 'migrat|postgresql|etcd|minio' | while read -r pod started; do
      secs=$(( $(date -u +%s) - $(date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$started" +%s 2>/dev/null || date -u -d "$started" +%s) ))
      if (( secs > 600 )); then age="$((secs/60)) min (untouched)"; col="$G"; else age="${secs}s (restarted by the swap)"; col="$Y"; fi
      printf '%-48s %s%s%s\n' "$pod" "$col" "$age" "$N"
    done
}

app_setting() {
  echo "DEFAULT_MODELS=$("${WL[@]}" -n "$NS" get sts open-webui -o json \
    | jq -r '.spec.template.spec.containers[0].env[] | select(.name=="DEFAULT_MODELS") | .value')"
}

[[ "$AUTO" == 1 ]] || clear
echo "${D}# team-assistant · after the swap${N}"; echo
pause; typed "who answers the app now ?" who_answers
pause; typed "what was restarted ?" ages
pause; typed "what does the app call ?" app_setting
echo "${G}${B}One change. Same app, same data, new model.${N}"
