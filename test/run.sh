#!/usr/bin/env bash
# Tests for the action scripts. gh, govulncheck and aqua are replaced by stubs,
# and calls that would change something are recorded in $LOG.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/src"
export LOG=$tmp/log GITHUB_REPOSITORY=owner/repo GITHUB_STEP_SUMMARY=''
export PATH=$tmp/bin:$PATH

cat >"$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
args="$*"
# Apply the caller's --jq filter to canned JSON, as gh does.
filter=.
for ((i = 1; i <= $#; i++)); do
  if [[ ${!i} == --jq ]]; then j=$((i + 1)); filter=${!j}; fi
done
case $args in
"api repos/owner/repo/releases/latest"*) echo '{"tag_name":"v1.0.0"}' | jq -r "$filter" ;;
"api repos/owner/repo/rules/branches/main"*) echo "$RULES" | jq -r "$filter" ;;
"release download"*)
  while [[ $1 != --dir ]]; do shift; done
  tar -czf "$2/app.tar.gz" -C "$FIXTURE" app
  ;;
"issue list"*) echo "$ISSUES" ;;
"pr list"*) echo "$PRS" | jq -r "$filter" ;;
"issue "* | "pr "*) echo "gh ${args%% --*}" >>"$LOG" ;;
*) echo "unexpected: gh $args" >&2; exit 1 ;;
esac
STUB
cat >"$tmp/bin/govulncheck" <<'STUB'
#!/usr/bin/env bash
finding='{"finding":{"osv":"GO-1","trace":[{"module":"example.com/m","version":"v1.0.0","function":"F"}]}}'
unreachable='{"finding":{"osv":"GO-2","trace":[{"module":"example.com/m","version":"v1.0.0"}]}}'
echo '{"config":{}}'
echo "$unreachable"
case $* in
*-mode=binary*) [[ -z ${VULN_BINARY:-} ]] || echo "$finding" ;;
*) [[ -z ${VULN_SOURCE:-} ]] || echo "$finding" ;;
esac
exit "${GOVULNCHECK_STATUS:-0}"
STUB
cat >"$tmp/bin/aqua" <<'STUB'
#!/usr/bin/env bash
[[ $1 != update || -z ${AQUA_CHANGES:-} ]] || echo updated >>aqua.yaml
STUB
chmod +x "$tmp/bin"/*
mkdir "$tmp/fixture" && touch "$tmp/fixture/app"
export FIXTURE=$tmp/fixture

fail() { echo "FAIL: $1" >&2; exit 1; }
# check <name> <expected log> <command...>
check() {
  local name=$1 want=$2
  shift 2
  : >"$LOG"
  env "$@" >"$tmp/out" 2>&1 || { cat "$tmp/out"; fail "$name: command failed"; }
  [[ $(cat "$LOG") == "$want" ]] || { cat "$tmp/out" "$LOG"; fail "$name: want '$want'"; }
  echo "ok: $name"
}
check_fails() {
  local name=$1
  shift
  : >"$LOG"
  ! env "$@" >"$tmp/out" 2>&1 || fail "$name: expected a failure"
  [[ ! -s $LOG ]] || fail "$name: changed something"
  echo "ok: $name"
}

cd "$tmp/src"
scan=$root/govulncheck/scan.sh
title='govulncheck: known vulnerabilities found'
mine='[{"number":7,"title":"'$title'","author":{"login":"app/github-actions"}}]'
other='[{"number":8,"title":"'$title'","author":{"login":"someone"}}]'
export DIRECTORIES=. RELEASE_ASSET='' BINARY=''
check 'clean, no issue' '' ISSUES='[]' "$scan"
check 'clean, closes issue' 'gh issue close 7' ISSUES="$mine" "$scan"
check 'finding, creates issue' 'gh issue create' ISSUES='[]' VULN_SOURCE=1 "$scan"
check 'finding, updates issue' 'gh issue edit 7' ISSUES="$mine" VULN_SOURCE=1 "$scan"
check "ignores another author's issue" 'gh issue create' ISSUES="$other" VULN_SOURCE=1 "$scan"
check 'finding in binary only' 'gh issue create' ISSUES='[]' VULN_BINARY=1 RELEASE_ASSET='*.tar.gz' BINARY=app "$scan"
check 'binary scan is optional' '' ISSUES='[]' VULN_BINARY=1 "$scan"
check_fails 'scan error is not a clean result' ISSUES="$mine" GOVULNCHECK_STATUS=1 "$scan"
check_fails 'missing directory' ISSUES="$mine" DIRECTORIES='. nope' "$scan"
check_fails 'binary is required' ISSUES="$mine" RELEASE_ASSET='*.tar.gz' "$scan"

merge=$root/dependabot-automerge/merge.sh
export BASE=main PR_URL=https://github.com/owner/repo/pull/1
rules='[{"type":"required_status_checks","parameters":{"required_status_checks":[{"context":"Test"}]}}]'
check 'auto-merge with a required check' "gh pr merge" RULES="$rules" "$merge"
check_fails 'no auto-merge without a required check' RULES='[{"type":"deletion"}]' "$merge"

git init -q --bare "$tmp/origin.git"
git init -q -b main "$tmp/repo" && cd "$tmp/repo"
echo packages: >aqua.yaml
git add . && git -c user.name=t -c user.email=t@example.invalid commit -qm init
git remote add origin "$tmp/origin.git"
update=$root/aqua-update/update.sh
export BRANCH=chore/aqua-update
check 'aqua up to date' '' PRS='[]' "$update"
check 'aqua update creates PR' 'gh pr create' PRS='[]' AQUA_CHANGES=1 "$update"
git switch -q main && git branch -qD "$BRANCH"
check 'aqua update reuses PR' '' PRS='[{"number":3,"isCrossRepository":false}]' AQUA_CHANGES=1 "$update"
git switch -q main && git branch -qD "$BRANCH"
check "aqua update ignores a fork's PR" 'gh pr create' PRS='[{"number":4,"isCrossRepository":true}]' AQUA_CHANGES=1 "$update"
check_fails 'aqua update refuses the default branch' BRANCH=main PRS='[]' AQUA_CHANGES=1 "$update"
echo 'all tests passed'
