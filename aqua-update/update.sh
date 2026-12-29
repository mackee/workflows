#!/usr/bin/env bash
# Update aqua packages and open or update a single pull request.
set -euo pipefail

title='chore(deps): update aqua packages'

[[ $BRANCH != "$BASE" ]] || { echo 'branch must not be the default branch' >&2; exit 1; }

aqua update
aqua update-checksum --prune

if [[ -z $(git status --porcelain -- aqua.yaml aqua-checksums.json) ]]; then
  echo 'Already up to date'
  exit 0
fi

git config user.name 'github-actions[bot]'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
git switch -c "$BRANCH"
git add aqua.yaml
[[ ! -e aqua-checksums.json ]] || git add aqua-checksums.json
git commit -m "$title"
git push --force origin "HEAD:refs/heads/$BRANCH"

open=$(gh pr list --repo "$GITHUB_REPOSITORY" --head "$BRANCH" --state open \
  --json number,isCrossRepository --jq '.[] | select(.isCrossRepository | not) | .number')
if [[ -z $open ]]; then
  gh pr create --repo "$GITHUB_REPOSITORY" --base "$BASE" --head "$BRANCH" --title "$title" \
    --body 'aqua has no release cooldown, so leave this open for a few days before merging. If CI has not started, close and reopen this pull request.'
fi
