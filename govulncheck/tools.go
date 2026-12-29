//go:build tools

// Package tools records the govulncheck version so that Dependabot updates it.
package tools

import _ "golang.org/x/vuln/cmd/govulncheck"
