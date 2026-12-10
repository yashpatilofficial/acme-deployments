#!/usr/bin/env bash
# Edits the release state of an environment. Every rollout step is a commit, so `git revert` is the rollback.
#   release.sh canary  <tag> [weight]   new acme-api build on the canary track (default 10%); acme-worker updated directly
#   release.sh weight  <percent>        shift traffic to the canary
#   release.sh promote                  canary becomes stable, canary scaled to zero
#   release.sh abort                    send all traffic back to stable, canary scaled to zero
set -euo pipefail
cd "$(dirname "$0")/.."
ENV=${ENV:-dev}
dir="services/overlays/$ENV"
kust="$dir/kustomization.yaml"
rel="$dir/release.yaml"

tag_of()    { yq ".images[] | select(.name == \"$1\") | .newTag" "$kust"; }
set_tag()   { yq -i "(.images[] | select(.name == \"$1\") | .newTag) = \"$2\"" "$kust"; }
set_ver()   { yq -i "(select(.kind == \"Deployment\" and .metadata.name == \"$1\") | .spec.template.spec.containers[0].env[] | select(.name == \"VERSION\") | .value) = \"$2\"" "$rel"; }
replicas()  { yq -i "(select(.kind == \"Deployment\" and .metadata.name == \"acme-api-canary\") | .spec.replicas) = $1" "$rel"; }
weights()   { # canary percent
  yq -i "(select(.kind == \"VirtualService\") | .spec.http[0].route[0].weight) = $((100 - $1))" "$rel"
  yq -i "(select(.kind == \"VirtualService\") | .spec.http[0].route[1].weight) = $1" "$rel"
}

case "${1:-}" in
  canary)
    tag=${2:?tag required}; w=${3:-10}
    [[ $tag =~ ^[0-9]{8}-[0-9a-f]{8}$ ]] || { echo "unexpected tag format: $tag" >&2; exit 1; }
    set_tag acme-api-canary "$tag"; set_ver acme-api-canary "$tag"; replicas 1; weights "$w"
    set_tag acme-worker-stable "$tag"; set_ver acme-worker "$tag" ;;
  weight)
    w=${2:?percent required}; weights "$w" ;;
  promote)
    tag=$(tag_of acme-api-canary)
    set_tag acme-api-stable "$tag"; set_ver acme-api "$tag"; replicas 0; weights 0 ;;
  abort)
    replicas 0; weights 0 ;;
  *) sed -n '2,7p' "$0"; exit 1 ;;
esac
./scripts/check-release.sh
