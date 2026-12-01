#!/usr/bin/env bash
# Proof that nothing in the assistant's app pods can reach the outside world.
# Paced, typed commands for a live demo; every attempt is also a SUSE Security
# violation if you run scripts/neuvector.sh protect.
#
# Usage: scripts/proof.sh            # paced (press Enter between steps)
#        AUTO=1 scripts/proof.sh     # no pauses
# KUBECONFIG = the workload cluster.
set -uo pipefail

NS="${NS:-private-assistant}"
TYPE_DELAY="${TYPE_DELAY:-0.025}"
AUTO="${AUTO:-0}"
G=$'\e[32m'; R=$'\e[31m'; B=$'\e[1m'; D=$'\e[2m'; N=$'\e[0m'

pause() { [[ "$AUTO" == 1 ]] && sleep 0.5 || read -rs; }
typed() { # show a short alias of the command, typed; then run the real one
  local shown="$1"; shift
  printf '%s$ %s' "$B" "$N"
  for ((i=0; i<${#shown}; i++)); do printf '%s' "${shown:i:1}"; sleep "$TYPE_DELAY"; done
  echo; "$@"; echo
}
LEAK_FILE="$(mktemp)"; trap 'rm -f "$LEAK_FILE"' EXIT
colour() { # highlight results; remember any successful outbound call
  while IFS= read -r line; do
    case "$line" in
      BLOCKED*) echo "${R}✖ ${line}${N}" ;;
      REACHED*|SENT*) echo "${R}${B}!! ${line} (egress is NOT blocked)${N}"; echo leak >> "$LEAK_FILE" ;;
      *) echo "$line" ;;
    esac
  done
}
py_get() { # workload url -> try to reach url from inside the pod (python3 is in both images)
  kubectl -n "$NS" exec "$1" -- python3 -c "
import sys, urllib.request, urllib.error
try:
    urllib.request.urlopen(sys.argv[1], timeout=4); print('REACHED', sys.argv[1])
except urllib.error.HTTPError as e:   # an HTTP status means the server answered
    print('REACHED', sys.argv[1], '- HTTP', e.code)
except Exception as e:
    print('BLOCKED', sys.argv[1], '-', type(e).__name__)
" "$2" 2>&1 | colour
}
py_post() { # workload url body
  kubectl -n "$NS" exec "$1" -- python3 -c "
import sys, urllib.request, urllib.error
try:
    urllib.request.urlopen(urllib.request.Request(sys.argv[1], data=sys.argv[2].encode()), timeout=4); print('SENT')
except urllib.error.HTTPError as e:
    print('SENT - HTTP', e.code)
except Exception as e:
    print('BLOCKED exfiltration -', type(e).__name__)
" "$2" "$3" 2>&1 | colour
}

WEBUI="sts/open-webui"; GW="deploy/litellm"
kubectl -n "$NS" get "$WEBUI" "$GW" >/dev/null || { echo "Open WebUI / LiteLLM not found in $NS"; exit 1; }
[[ "$AUTO" == 1 ]] || clear
echo "${D}# private-assistant · customer-owned cluster${N}"; echo

pause
typed "kubectl get networkpolicy" kubectl -n "$NS" get networkpolicy
pause
typed "open-webui → api.openai.com ?" py_get "$WEBUI" "https://api.openai.com/v1/models"
pause
typed "gateway → huggingface.co ?" py_get "$GW" "https://huggingface.co"
pause
typed "gateway → POST contract IBAN to pastebin ?" py_post "$GW" "http://pastebin.com/api/api_post.php" "iban=DE89370400440532013000"
pause
where() {
  kubectl -n "$NS" get pods --no-headers -o custom-columns='NAMESPACE:.metadata.namespace,POD:.metadata.name,STATUS:.status.phase' \
    | grep -vE 'Succeeded|migration' | column -t
}
typed "where do the model and the data live ?" where
if [[ -s "$LEAK_FILE" ]]; then
  echo "${R}${B}Egress reached the internet: check that your CNI enforces NetworkPolicy.${N}"; exit 1
fi
echo "${G}${B}Nothing left the cluster.${N}"
