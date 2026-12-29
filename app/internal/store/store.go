// Package store holds the inventory domain model and an in-memory implementation.
package store

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"sort"
	"sync"
	"time"
)

var (
	ErrNotFound = errors.New("item not found")
	ErrInvalid  = errors.New("invalid item")
)

// Item is a stock-keeping record.
type Item struct {
	ID        string    `json:"id"`
	Name      string    `json:"name"`
	Quantity  int       `json:"quantity"`
	UpdatedAt time.Time `json:"updatedAt"`
}

// Input is the writable part of an Item.
type Input struct {
	Name     string `json:"name"`
	Quantity int    `json:"quantity"`
}

// Validate enforces domain rules.
func (in Input) Validate() error {
	switch {
	case in.Name == "" || len(in.Name) > 200:
		return errors.Join(ErrInvalid, errors.New("name must be 1-200 characters"))
	case in.Quantity < 0 || in.Quantity > 1_000_000:
		return errors.Join(ErrInvalid, errors.New("quantity must be between 0 and 1000000"))
	}
	return nil
}

// Store is the persistence port used by the API layer.
type Store interface {
	List() []Item
	Get(id string) (Item, error)
	Create(Input) (Item, error)
	Update(id string, in Input) (Item, error)
	Delete(id string) error
}

// Memory is a concurrency-safe in-memory Store. Data is lost on restart,
// which is acceptable for this lab and keeps the pod stateless.
type Memory struct {
	mu    sync.RWMutex
	items map[string]Item
	now   func() time.Time
}

// NewMemory returns an empty Memory store.
func NewMemory() *Memory {
	return &Memory{items: make(map[string]Item), now: time.Now}
}

func (m *Memory) List() []Item {
	m.mu.RLock()
	defer m.mu.RUnlock()
	out := make([]Item, 0, len(m.items))
	for _, it := range m.items {
		out = append(out, it)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].ID < out[j].ID })
	return out
}

func (m *Memory) Get(id string) (Item, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	it, ok := m.items[id]
	if !ok {
		return Item{}, ErrNotFound
	}
	return it, nil
}

func (m *Memory) Create(in Input) (Item, error) {
	if err := in.Validate(); err != nil {
		return Item{}, err
	}
	it := Item{ID: newID(), Name: in.Name, Quantity: in.Quantity, UpdatedAt: m.now().UTC()}
	m.mu.Lock()
	m.items[it.ID] = it
	m.mu.Unlock()
	return it, nil
}

func (m *Memory) Update(id string, in Input) (Item, error) {
	if err := in.Validate(); err != nil {
		return Item{}, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if _, ok := m.items[id]; !ok {
		return Item{}, ErrNotFound
	}
	it := Item{ID: id, Name: in.Name, Quantity: in.Quantity, UpdatedAt: m.now().UTC()}
	m.items[id] = it
	return it, nil
}

func (m *Memory) Delete(id string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if _, ok := m.items[id]; !ok {
		return ErrNotFound
	}
	delete(m.items, id)
	return nil
}

func newID() string {
	b := make([]byte, 8)
	if _, err := rand.Read(b); err != nil {
		panic(err) // crypto/rand failure is unrecoverable
	}
	return hex.EncodeToString(b)
}
