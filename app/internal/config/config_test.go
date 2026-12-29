package config

import "testing"

func TestDefaults(t *testing.T) {
	t.Setenv("API_ADDR", "")
	t.Setenv("LOG_LEVEL", "")
	c, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if c.APIAddr != ":8080" || c.AdminAddr != ":9090" {
		t.Fatalf("unexpected defaults: %+v", c)
	}
}

func TestRejectsBadValues(t *testing.T) {
	cases := map[string]map[string]string{
		"bad level":      {"LOG_LEVEL": "loud"},
		"bad duration":   {"SHUTDOWN_TIMEOUT": "soon"},
		"zero duration":  {"SHUTDOWN_TIMEOUT": "0s"},
		"same addresses": {"API_ADDR": ":9000", "ADMIN_ADDR": ":9000"},
	}
	for name, env := range cases {
		t.Run(name, func(t *testing.T) {
			for k, v := range env {
				t.Setenv(k, v)
			}
			if _, err := Load(); err == nil {
				t.Fatal("expected error")
			}
		})
	}
}
