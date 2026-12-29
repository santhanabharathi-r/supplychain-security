// Package ui serves the embedded single-page web interface. The assets are
// compiled into the binary, so the container needs no extra files and the SBOM
// and signature cover the UI too.
package ui

import (
	"embed"
	"io/fs"
	"net/http"
)

//go:embed web
var content embed.FS

// Register mounts the UI on mux: the page at "/" and its assets under /assets/.
func Register(mux *http.ServeMux) {
	sub, err := fs.Sub(content, "web")
	if err != nil {
		panic(err) // embedded path is fixed at compile time
	}
	index, err := fs.ReadFile(sub, "index.html")
	if err != nil {
		panic(err)
	}
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		_, _ = w.Write(index)
	})
	mux.Handle("GET /assets/", http.FileServerFS(sub))
}
