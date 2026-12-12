#!/usr/bin/env bash
# One-shot bootstrap: sync .github/workflows/* from staging copies using the
# Actions-provided GITHUB_TOKEN, which is allowed to write workflow files.
set -euo pipefail
repo="${GH_REPO:-${GITHUB_REPOSITORY:-}}"
[[ -n "$repo" ]] || { echo "bootstrap: no repo" >&2; exit 1; }
staging="wrt_core/ci/workflow_staging"
for f in release_wrt.yml ci_maintenance.yml; do
  src="$staging/$f"
  dst=".github/workflows/$f"
  [[ -f "$src" ]] || continue
  local_sha=$(git hash-object "$src")
  remote_sha=$(gh api "repos/$repo/contents/$dst?ref=main" --jq '.sha' 2>/dev/null || true)
  if [[ "$local_sha" == "$remote_sha" ]]; then
    echo "bootstrap: $dst already in sync ($local_sha)"
    continue
  fi
  b64=$(base64 -w0 "$src")
  args=(--method PUT "repos/$repo/contents/$dst" -f message="ci: sync daily-aggregate release workflows" -f content="$b64" -f branch=main)
  [[ -n "$remote_sha" ]] && args+=(-f sha="$remote_sha")
  gh api "${args[@]}" --jq '.commit.sha // "no-commit"'
  echo "bootstrap: updated $dst"
done
