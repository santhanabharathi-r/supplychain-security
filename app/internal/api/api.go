// Package api implements the HTTP layer: routing, validation and middleware.
package api

import (
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"

	"lab.local/inventory/internal/store"
	"lab.local/inventory/internal/ui"
	"lab.local/inventory/internal/version"
)

// Server wires the store to HTTP handlers.
type Server struct {
	store        store.Store
	log          *slog.Logger
	maxBodyBytes int64
}

// New builds a Server.
func New(s store.Store, log *slog.Logger, maxBodyBytes int64) *Server {
	return &Server{store: s, log: log, maxBodyBytes: maxBodyBytes}
}

// Routes returns the API mux (without middleware).
func (s *Server) Routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /v1/items", s.list)
	mux.HandleFunc("POST /v1/items", s.create)
	mux.HandleFunc("GET /v1/items/{id}", s.get)
	mux.HandleFunc("PUT /v1/items/{id}", s.update)
	mux.HandleFunc("DELETE /v1/items/{id}", s.delete)
	mux.HandleFunc("GET /v1/build", s.build)
	ui.Register(mux)
	return mux
}

// build reports which build is running, so the UI (and an operator) can tie a
// running pod back to a release and commit.
func (s *Server) build(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]string{
		"version": version.Version, "commit": version.Commit, "date": version.Date,
	})
}

type errorBody struct {
	Error string `json:"error"`
}

func (s *Server) list(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{"items": s.store.List()})
}

func (s *Server) get(w http.ResponseWriter, r *http.Request) {
	it, err := s.store.Get(r.PathValue("id"))
	if err != nil {
		s.fail(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, it)
}

func (s *Server) create(w http.ResponseWriter, r *http.Request) {
	in, ok := s.decode(w, r)
	if !ok {
		return
	}
	it, err := s.store.Create(in)
	if err != nil {
		s.fail(w, r, err)
		return
	}
	w.Header().Set("Location", "/v1/items/"+it.ID)
	writeJSON(w, http.StatusCreated, it)
}

func (s *Server) update(w http.ResponseWriter, r *http.Request) {
	in, ok := s.decode(w, r)
	if !ok {
		return
	}
	it, err := s.store.Update(r.PathValue("id"), in)
	if err != nil {
		s.fail(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, it)
}

func (s *Server) delete(w http.ResponseWriter, r *http.Request) {
	if err := s.store.Delete(r.PathValue("id")); err != nil {
		s.fail(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// decode parses a size-limited, strict JSON body.
func (s *Server) decode(w http.ResponseWriter, r *http.Request) (store.Input, bool) {
	var in store.Input
	r.Body = http.MaxBytesReader(w, r.Body, s.maxBodyBytes)
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	if err := dec.Decode(&in); err != nil {
		var tooBig *http.MaxBytesError
		if errors.As(err, &tooBig) {
			writeJSON(w, http.StatusRequestEntityTooLarge, errorBody{"request body too large"})
		} else {
			writeJSON(w, http.StatusBadRequest, errorBody{"malformed JSON body"})
		}
		return in, false
	}
	if dec.More() {
		writeJSON(w, http.StatusBadRequest, errorBody{"body must contain a single JSON object"})
		return in, false
	}
	return in, true
}

func (s *Server) fail(w http.ResponseWriter, r *http.Request, err error) {
	switch {
	case errors.Is(err, store.ErrNotFound):
		writeJSON(w, http.StatusNotFound, errorBody{"item not found"})
	case errors.Is(err, store.ErrInvalid):
		writeJSON(w, http.StatusUnprocessableEntity, errorBody{err.Error()})
	default:
		s.log.ErrorContext(r.Context(), "unhandled store error", "err", err)
		writeJSON(w, http.StatusInternalServerError, errorBody{"internal error"})
	}
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}
