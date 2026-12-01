#!/usr/bin/env bash
# "One change": diff two Team Assistant blueprint versions, components only
# (name/version metadata excluded), and check that nothing else changed.
#
# Usage:
#   scripts/show-diff.sh                 # 1.0.0 vs 1.1.0 from the cluster (MGMT_CONTEXT), else from blueprint/
#   scripts/show-diff.sh 1.0.0 1.1.0
#   FROM_FILES=1 scripts/show-diff.sh
# Exit code: 0 if exactly one value changed, 1 otherwise.
set -euo pipefail

BP="${BP:-team-assistant}"
A="${1:-1.0.0}"; B="${2:-1.1.0}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MGMT=(kubectl ${MGMT_CONTEXT:+--context "$MGMT_CONTEXT"})
G=$'\e[32m'; R=$'\e[31m'; B0=$'\e[1m'; D=$'\e[2m'; N=$'\e[0m'

components() { # version -> normalised YAML of .spec.components
  local v="$1" src=""
  if [[ -z "${FROM_FILES:-}" ]] && src="$("${MGMT[@]}" get blueprints.ai-factory.suse.com \
        -l "ai-factory.suse.com/blueprint-name=$BP,ai-factory.suse.com/blueprint-version=$v" -o yaml 2>/dev/null)" \
        && [[ "$(yq '.items | length' <<<"$src")" -gt 0 ]]; then
    yq -P '.items[0].spec.components | sort_by(.chartName)' <<<"$src"
  else
    yq -P '.spec.components | sort_by(.chartName)' "$HERE/blueprint/$BP-$v.yaml"
  fi
}

a="$(mktemp)"; b="$(mktemp)"; trap 'rm -f "$a" "$b"' EXIT
components "$A" > "$a"; components "$B" > "$b"

echo "${D}Team Assistant ${A} → ${B}  (blueprint components)${N}"
d="$(diff -U3 "$a" "$b" | tail -n +3 || true)"
if [[ -z "$d" ]]; then echo "no differences"; exit 1; fi
while IFS= read -r line; do
  case "$line" in
    -*) echo "${R}${B0}${line}${N}" ;;
    +*) echo "${G}${B0}${line}${N}" ;;
    @@*) echo "${D}${line}${N}" ;;
    *) echo "${D}${line}${N}" ;;
  esac
done <<<"$d"
changed="$(grep -c '^+[^+]' <<<"$d" || true)"
echo
if [[ "$changed" -eq 1 ]]; then
  echo "${G}${B0}1 line changed. Apps, data and users untouched.${N}"
else
  echo "${R}${changed} lines changed: the demo promises one; check what else the edit saved.${N}"; exit 1
fi
