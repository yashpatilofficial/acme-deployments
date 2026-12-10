#!/usr/bin/env bash
# Invariants of a release state; CI runs this on every PR.
set -euo pipefail
cd "$(dirname "$0")/.."
fail=0
for dir in services/overlays/*/; do
  kust="$dir/kustomization.yaml"; rel="$dir/release.yaml"
  tag() { yq ".images[] | select(.name == \"$1\") | .newTag" "$kust"; }
  ver() { yq "select(.kind == \"Deployment\" and .metadata.name == \"$1\") | .spec.template.spec.containers[0].env[] | select(.name == \"VERSION\") | .value" "$rel"; }
  for pair in acme-api-stable:acme-api acme-api-canary:acme-api-canary acme-worker-stable:acme-worker; do
    img=${pair%%:*}; dep=${pair##*:}
    [ "$(tag "$img")" = "$(ver "$dep")" ] || { echo "FAIL $dir: $dep VERSION $(ver "$dep") != image tag $(tag "$img")"; fail=1; }
  done
  s=$(yq 'select(.kind == "VirtualService") | .spec.http[0].route[0].weight' "$rel")
  c=$(yq 'select(.kind == "VirtualService") | .spec.http[0].route[1].weight' "$rel")
  r=$(yq 'select(.kind == "Deployment" and .metadata.name == "acme-api-canary") | .spec.replicas' "$rel")
  [ $((s + c)) -eq 100 ] || { echo "FAIL $dir: weights $s + $c != 100"; fail=1; }
  if [ "$c" -gt 0 ] && [ "$r" -lt 1 ]; then echo "FAIL $dir: canary gets $c% of traffic but has 0 replicas"; fail=1; fi
done
[ $fail -eq 0 ] && echo "release state ok"
exit $fail
