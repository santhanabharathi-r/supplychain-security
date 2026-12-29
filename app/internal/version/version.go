// Package version exposes build metadata injected at link time via -ldflags.
package version

// These are set by the Dockerfile / CI with -ldflags "-X ...".
var (
	Version = "dev"
	Commit  = "unknown"
	Date    = "unknown"
)
