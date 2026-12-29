// Package config loads runtime configuration from environment variables.
package config

import (
	"fmt"
	"log/slog"
	"os"
	"strings"
	"time"
)

// Config holds all runtime settings. Every field has a safe default.
type Config struct {
	APIAddr           string
	AdminAddr         string
	LogLevel          slog.Level
	ReadHeaderTimeout time.Duration
	ReadTimeout       time.Duration
	WriteTimeout      time.Duration
	IdleTimeout       time.Duration
	ShutdownTimeout   time.Duration
	MaxBodyBytes      int64
}

// Load reads configuration from the environment and validates it.
func Load() (Config, error) {
	c := Config{
		APIAddr:           env("API_ADDR", ":8080"),
		AdminAddr:         env("ADMIN_ADDR", ":9090"),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       10 * time.Second,
		WriteTimeout:      15 * time.Second,
		IdleTimeout:       60 * time.Second,
		ShutdownTimeout:   20 * time.Second,
		MaxBodyBytes:      1 << 20, // 1 MiB
	}

	lvl := strings.ToLower(env("LOG_LEVEL", "info"))
	if err := c.LogLevel.UnmarshalText([]byte(lvl)); err != nil {
		return Config{}, fmt.Errorf("invalid LOG_LEVEL %q: %w", lvl, err)
	}

	var err error
	if c.ShutdownTimeout, err = duration("SHUTDOWN_TIMEOUT", c.ShutdownTimeout); err != nil {
		return Config{}, err
	}
	if c.APIAddr == c.AdminAddr {
		return Config{}, fmt.Errorf("API_ADDR and ADMIN_ADDR must differ (both %q)", c.APIAddr)
	}
	return c, nil
}

func env(key, def string) string {
	if v, ok := os.LookupEnv(key); ok && v != "" {
		return v
	}
	return def
}

func duration(key string, def time.Duration) (time.Duration, error) {
	v, ok := os.LookupEnv(key)
	if !ok || v == "" {
		return def, nil
	}
	d, err := time.ParseDuration(v)
	if err != nil || d <= 0 {
		return 0, fmt.Errorf("invalid %s %q: must be a positive duration", key, v)
	}
	return d, nil
}
