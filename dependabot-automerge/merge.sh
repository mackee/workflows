#!/usr/bin/env bash
# Without a required check "gh pr merge --auto" merges at once, before CI has
# run, so refuse to continue unless a ruleset requires one on the base branch.
set -euo pipefail

required=$(gh api "repos/$GITHUB_REPOSITORY/rules/branches/$BASE" \
  --jq '[.[] | select(.type == "required_status_checks") | .parameters.required_status_checks[]] | length')
if [[ $required -eq 0 ]]; then
  echo "::error::No ruleset requires a status check on $BASE; not enabling auto-merge"
  exit 1
fi
gh pr merge --auto --merge "$PR_URL"
