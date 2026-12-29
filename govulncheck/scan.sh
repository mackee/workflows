#!/usr/bin/env bash
# Report vulnerabilities whose affected symbols are present in the call graph
# or in the released binary. See action.yml for the inputs.
set -euo pipefail

repo=$GITHUB_REPOSITORY
title='govulncheck: known vulnerabilities found'
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
found=

# One row per module: name, version in use, number of vulnerabilities, IDs.
rows() {
  jq -rs '
    [.[] | .finding // empty | select(.trace[0].function)
      | {id: .osv, module: .trace[0].module, version: .trace[0].version}]
    | unique | group_by(.module)[]
    | "| \(.[0].module) | \(.[0].version) | \(length) | \(map("[\(.id)](https://pkg.go.dev/vuln/\(.id))") | join(", ")) |"
  ' "$1"
}

# section <heading> <govulncheck JSON> <what to do about findings>
section() {
  local table
  table=$(rows "$2")
  printf '## %s\n\n' "$1" >>"$work/body.md"
  if [[ -z $table ]]; then
    printf 'No reachable vulnerabilities.\n\n' >>"$work/body.md"
    return
  fi
  found=1
  printf '%s\n\n| Module | Version | Count | IDs |\n|---|---|---|---|\n%s\n\n' "$3" "$table" >>"$work/body.md"
}

# With -format json govulncheck exits 0 even when it finds something, so a
# non-zero status is a real failure and stops the script.
# shellcheck disable=SC2153 # DIRECTORIES comes from action.yml
read -r -d '' -a directories <<<"$DIRECTORIES" || true
[[ ${#directories[@]} -gt 0 ]] || { echo 'directories is empty' >&2; exit 1; }
for dir in "${directories[@]}"; do
  (cd "$dir" && govulncheck -format json ./...) >"$work/source.json"
  # shellcheck disable=SC2016 # Markdown code span
  section "Source (\`$dir\`)" "$work/source.json" 'Update the modules below. For `stdlib`, update Go.'
done

if [[ -n $RELEASE_ASSET ]]; then
  [[ -n $BINARY ]] || { echo 'binary is required with release-asset' >&2; exit 1; }
  tag=$(gh api "repos/$repo/releases/latest" --jq .tag_name)
  mkdir "$work/assets" "$work/release"
  gh release download "$tag" --repo "$repo" --pattern "$RELEASE_ASSET" --dir "$work/assets"
  assets=("$work/assets"/*)
  [[ ${#assets[@]} -eq 1 ]] || { echo "release-asset matches ${#assets[@]} files, expected 1" >&2; exit 1; }
  case ${assets[0]} in
  *.tar.gz) tar -xzf "${assets[0]}" -C "$work/release" ;;
  *.zip) unzip -q "${assets[0]}" -d "$work/release" ;;
  *) echo "unsupported archive: ${assets[0]##*/}" >&2; exit 1 ;;
  esac
  govulncheck -mode=binary -format json "$work/release/$BINARY" >"$work/binary.json"
  section "Released binary ($tag)" "$work/binary.json" 'Publish a new release once the source is clean.'
fi

[[ -z ${GITHUB_STEP_SUMMARY:-} ]] || cat "$work/body.md" >>"$GITHUB_STEP_SUMMARY"

# Filter by author here: "gh issue list --author" does not match app authors.
issue=$(gh issue list --repo "$repo" --state open --limit 1000 --json number,title,author |
  jq -r --arg t "$title" 'map(select(.title == $t and .author.login == "app/github-actions"))[0].number // empty')

if [[ -z $found ]]; then
  [[ -z $issue ]] || gh issue close "$issue" --repo "$repo" --comment 'The latest scan found no reachable vulnerabilities.'
elif [[ -n $issue ]]; then
  gh issue edit "$issue" --repo "$repo" --body-file "$work/body.md"
else
  gh issue create --repo "$repo" --title "$title" --body-file "$work/body.md"
fi
