package api

import (
	"bytes"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/prometheus/client_golang/prometheus"

	"lab.local/inventory/internal/store"
)

func newTestServer(t *testing.T) *httptest.Server {
	t.Helper()
	log := slog.New(slog.NewTextHandler(io.Discard, nil))
	h := Chain(New(store.NewMemory(), log, 256).Routes(), log, NewMetrics(prometheus.NewRegistry()))
	srv := httptest.NewServer(h)
	t.Cleanup(srv.Close)
	return srv
}

func do(t *testing.T, method, url, body string) (*http.Response, []byte) {
	t.Helper()
	req, err := http.NewRequest(method, url, strings.NewReader(body))
	if err != nil {
		t.Fatal(err)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	b, _ := io.ReadAll(resp.Body)
	return resp, b
}

func TestCRUDFlow(t *testing.T) {
	srv := newTestServer(t)

	resp, body := do(t, "POST", srv.URL+"/v1/items", `{"name":"widget","quantity":2}`)
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create: %d %s", resp.StatusCode, body)
	}
	var it store.Item
	if err := json.Unmarshal(body, &it); err != nil {
		t.Fatal(err)
	}
	if resp.Header.Get("Location") != "/v1/items/"+it.ID {
		t.Fatalf("bad Location header %q", resp.Header.Get("Location"))
	}

	if resp, _ = do(t, "GET", srv.URL+"/v1/items/"+it.ID, ""); resp.StatusCode != 200 {
		t.Fatalf("get: %d", resp.StatusCode)
	}
	if resp, _ = do(t, "PUT", srv.URL+"/v1/items/"+it.ID, `{"name":"gadget","quantity":9}`); resp.StatusCode != 200 {
		t.Fatalf("update: %d", resp.StatusCode)
	}
	if resp, _ = do(t, "DELETE", srv.URL+"/v1/items/"+it.ID, ""); resp.StatusCode != http.StatusNoContent {
		t.Fatalf("delete: %d", resp.StatusCode)
	}
	if resp, _ = do(t, "GET", srv.URL+"/v1/items/"+it.ID, ""); resp.StatusCode != http.StatusNotFound {
		t.Fatalf("get after delete: %d", resp.StatusCode)
	}
}

func TestBadInput(t *testing.T) {
	srv := newTestServer(t)
	cases := []struct {
		name, body string
		want       int
	}{
		{"malformed", `{"name":`, http.StatusBadRequest},
		{"unknown field", `{"name":"a","quantity":1,"admin":true}`, http.StatusBadRequest},
		{"trailing data", `{"name":"a","quantity":1}{"x":1}`, http.StatusBadRequest},
		{"domain invalid", `{"name":"","quantity":1}`, http.StatusUnprocessableEntity},
		{"too large", `{"name":"` + strings.Repeat("a", 1000) + `","quantity":1}`, http.StatusRequestEntityTooLarge},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if resp, body := do(t, "POST", srv.URL+"/v1/items", c.body); resp.StatusCode != c.want {
				t.Fatalf("got %d (%s), want %d", resp.StatusCode, body, c.want)
			}
		})
	}
}

func TestHeadersAndRequestID(t *testing.T) {
	srv := newTestServer(t)
	resp, _ := do(t, "GET", srv.URL+"/v1/items", "")
	if resp.Header.Get("X-Content-Type-Options") != "nosniff" {
		t.Error("missing nosniff header")
	}
	if resp.Header.Get("X-Request-ID") == "" {
		t.Error("missing request id")
	}
}

func TestUIServedWithStrictCSP(t *testing.T) {
	srv := newTestServer(t)

	resp, body := do(t, "GET", srv.URL+"/", "")
	if resp.StatusCode != 200 || !strings.Contains(resp.Header.Get("Content-Type"), "text/html") {
		t.Fatalf("index: %d %q", resp.StatusCode, resp.Header.Get("Content-Type"))
	}
	if !strings.Contains(string(body), "/assets/app.js") {
		t.Error("index does not reference the app script")
	}
	csp := resp.Header.Get("Content-Security-Policy")
	if !strings.Contains(csp, "script-src 'self'") || strings.Contains(csp, "unsafe-inline") {
		t.Errorf("unexpected UI CSP: %q", csp)
	}

	for _, p := range []string{"/assets/app.js", "/assets/style.css"} {
		if resp, _ := do(t, "GET", srv.URL+p, ""); resp.StatusCode != 200 {
			t.Errorf("%s: %d", p, resp.StatusCode)
		}
	}

	// The API keeps the locked-down policy.
	resp, _ = do(t, "GET", srv.URL+"/v1/items", "")
	if got := resp.Header.Get("Content-Security-Policy"); !strings.HasPrefix(got, "default-src 'none'; frame-ancestors") {
		t.Errorf("API CSP too loose: %q", got)
	}
}

func TestBuildEndpointAndUnknownRoutes(t *testing.T) {
	srv := newTestServer(t)
	resp, body := do(t, "GET", srv.URL+"/v1/build", "")
	if resp.StatusCode != 200 || !strings.Contains(string(body), `"version"`) {
		t.Fatalf("build: %d %s", resp.StatusCode, body)
	}
	for _, p := range []string{"/nope", "/index.html", "/v1/nope"} {
		if resp, _ := do(t, "GET", srv.URL+p, ""); resp.StatusCode != http.StatusNotFound {
			t.Errorf("%s: want 404, got %d", p, resp.StatusCode)
		}
	}
}

func TestRecovererReturns500(t *testing.T) {
	log := slog.New(slog.NewTextHandler(io.Discard, nil))
	boom := http.HandlerFunc(func(http.ResponseWriter, *http.Request) { panic("boom") })
	h := Chain(boom, log, NewMetrics(prometheus.NewRegistry()))
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest("GET", "/", bytes.NewReader(nil)))
	if rec.Code != http.StatusInternalServerError {
		t.Fatalf("got %d", rec.Code)
	}
}
