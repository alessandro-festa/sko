#!/usr/bin/env bash
# Create the namespace and the litellm-credentials Secret the Blueprint needs
# BEFORE you install it. Run against the GPU (workload) cluster.
#
# Usage: scripts/secrets.sh                      # namespace private-assistant
#        NS=my-namespace scripts/secrets.sh      # if you changed targetNamespace
set -euo pipefail
NS="${NS:-private-assistant}"
UI_USER="${UI_USER:-admin}"
OUT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.credentials/litellm-credentials.env"

kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"
kubectl label ns "$NS" data-classification=confidential --overwrite >/dev/null

if kubectl -n "$NS" get secret litellm-credentials >/dev/null 2>&1; then
  echo "litellm-credentials already exists in $NS (delete it to rotate)"; exit 0
fi

MASTER="sk-$(openssl rand -hex 24)"
SALT="sk-$(openssl rand -hex 24)"
UI_PASS="$(openssl rand -base64 18 | tr -d '/+=')"
kubectl -n "$NS" create secret generic litellm-credentials \
  --from-literal=PROXY_MASTER_KEY="$MASTER" \
  --from-literal=LITELLM_SALT_KEY="$SALT" \
  --from-literal=UI_USERNAME="$UI_USER" \
  --from-literal=UI_PASSWORD="$UI_PASS"

mkdir -p "$(dirname "$OUT")"; umask 077
printf 'PROXY_MASTER_KEY=%s\nUI_USERNAME=%s\nUI_PASSWORD=%s\n' "$MASTER" "$UI_USER" "$UI_PASS" > "$OUT"
echo "created litellm-credentials in $NS (copy kept in $OUT, git-ignored)"
