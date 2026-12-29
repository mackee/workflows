# workflows

GitHub Actions shared by my repositories. They are composite actions rather than reusable workflows so that callers can lock them with [workflow lockfiles](https://docs.github.com/en/actions/concepts/security/workflow-dependency-lockfiles).

The actions check out the calling repository themselves. After adding one, run `gh actions-lock` in the calling repository.

## govulncheck

Scans the source, and optionally the binary in the latest release, and keeps a single issue in sync: opened or updated when a vulnerable symbol is reachable, closed when none is.

```yaml
name: govulncheck
on:
  schedule:
    - cron: '43 0 * * 1'
  workflow_dispatch:
permissions: {}
jobs:
  scan:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      issues: write
    steps:
      - uses: mackee/workflows/govulncheck@v0.1.1
        with:
          release-asset: '*_linux_amd64.tar.gz' # omit when there are no binaries
          binary: app
```

| Input | Default | Description |
|---|---|---|
| `directories` | `.` | Module directories, separated by whitespace |
| `release-asset` | | Glob matching exactly one `.tar.gz` or `.zip` in the latest release |
| `binary` | | Path of the binary inside the archive |
| `go-version` | `stable` | Go version used for the scan |

## aqua-update

Runs `aqua update` and opens or updates one pull request. Allow GitHub Actions to create pull requests in the repository settings first. aqua has no release cooldown, so do not merge these automatically.

```yaml
name: Update aqua packages
on:
  schedule:
    - cron: '17 0 1 * *'
  workflow_dispatch:
permissions: {}
concurrency:
  group: aqua-update
jobs:
  update:
    runs-on: ubuntu-latest
    permissions:
      contents: write
      pull-requests: write
    steps:
      - uses: mackee/workflows/aqua-update@v0.1.1
```

## dependabot-automerge

Enables auto-merge for minor and patch updates from Dependabot. It fails unless a ruleset requires a status check on the base branch, because the pull request would otherwise be merged before CI has run. Also allow auto-merge in the repository settings.

```yaml
name: Dependabot auto-merge
on:
  pull_request:
permissions: {}
jobs:
  automerge:
    if: github.event.pull_request.user.login == 'dependabot[bot]'
    runs-on: ubuntu-latest
    permissions:
      contents: write
      pull-requests: write
    steps:
      - uses: mackee/workflows/dependabot-automerge@v0.1.1
```

## Development

Run `test/run.sh`. It needs bash, git and jq, and does not access the network.
