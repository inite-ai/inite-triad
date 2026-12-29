#!/usr/bin/env bash
# Run before Compose in CI. A local build is never published or labelled as a Hub image.
set -euo pipefail
cd "$(dirname "$0")"
revision() {
  case "$1:$2" in
    auth:v1.12.0) echo e8131a07e725243bac8f7d6f017878945bc50fbf ;;
    billing:v1.4.0) echo 385b511daf7f4cf429bcf3a70c49dee20ff7020a ;;
    brain:v2.4.0) echo b2731bc6287ff756ad95800fdef468c82f411bce ;;
    *) echo "No reviewed release commit for $1 $2" >&2; return 1 ;;
  esac
}

# Only the three application services can be rebuilt. Infrastructure pulls and
# the architecture, health, bootstrap and token checks must still succeed.
if docker compose pull auth brain billing; then
  echo "Testing registry images" >> "$GITHUB_STEP_SUMMARY"
  exit 0
fi
echo "::warning::Registry pull failed. Testing pinned release sources. Registry distribution remains unverified."
echo "Registry pull failed. Building release sources on $(uname -m)." >> "$GITHUB_STEP_SUMMARY"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for service in auth brain billing; do
  version=$(sed -n "s/^${service^^}_VERSION=//p" .env)
  expected=$(revision "$service" "$version")
  repo="inite-$service-service"
  tag="$repo-$version"
  if [[ $service == brain ]]; then tag="$version"; fi
  dir="$work/$service"
  git init -q "$dir"
  git -C "$dir" fetch --quiet --depth=1 "https://github.com/inite-ai/$repo.git" "refs/tags/$tag"
  git -C "$dir" checkout --quiet --detach FETCH_HEAD
  [[ $(git -C "$dir" rev-parse HEAD) == "$expected" ]] || { echo "Unexpected commit for $tag" >&2; exit 1; }
  docker build --tag "triad-local/$repo:$version" "$dir"
  echo "- $repo $tag ($expected)" >> "$GITHUB_STEP_SUMMARY"
done
echo 'INITE_REGISTRY=triad-local' >> "$GITHUB_ENV"
