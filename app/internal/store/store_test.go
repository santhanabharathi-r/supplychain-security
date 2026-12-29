package store

import (
	"errors"
	"strings"
	"sync"
	"testing"
)

func TestCreateGetUpdateDelete(t *testing.T) {
	m := NewMemory()
	it, err := m.Create(Input{Name: "widget", Quantity: 3})
	if err != nil {
		t.Fatal(err)
	}
	got, err := m.Get(it.ID)
	if err != nil || got.Name != "widget" || got.Quantity != 3 {
		t.Fatalf("Get = %+v, %v", got, err)
	}
	up, err := m.Update(it.ID, Input{Name: "gadget", Quantity: 5})
	if err != nil || up.Name != "gadget" || up.ID != it.ID {
		t.Fatalf("Update = %+v, %v", up, err)
	}
	if err := m.Delete(it.ID); err != nil {
		t.Fatal(err)
	}
	if _, err := m.Get(it.ID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("expected ErrNotFound after delete, got %v", err)
	}
}

func TestValidation(t *testing.T) {
	m := NewMemory()
	cases := map[string]Input{
		"empty name":        {Name: "", Quantity: 1},
		"name too long":     {Name: strings.Repeat("x", 201), Quantity: 1},
		"negative quantity": {Name: "a", Quantity: -1},
		"quantity too big":  {Name: "a", Quantity: 1_000_001},
	}
	for name, in := range cases {
		t.Run(name, func(t *testing.T) {
			if _, err := m.Create(in); !errors.Is(err, ErrInvalid) {
				t.Fatalf("want ErrInvalid, got %v", err)
			}
		})
	}
}

func TestNotFound(t *testing.T) {
	m := NewMemory()
	if _, err := m.Update("nope", Input{Name: "a"}); !errors.Is(err, ErrNotFound) {
		t.Fatalf("Update: %v", err)
	}
	if err := m.Delete("nope"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("Delete: %v", err)
	}
}

func TestConcurrentAccess(t *testing.T) {
	m := NewMemory()
	var wg sync.WaitGroup
	for i := range 50 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			it, _ := m.Create(Input{Name: "n", Quantity: i})
			_, _ = m.Get(it.ID)
			_ = m.List()
			_ = m.Delete(it.ID)
		}()
	}
	wg.Wait()
	if n := len(m.List()); n != 0 {
		t.Fatalf("expected empty store, got %d items", n)
	}
}
