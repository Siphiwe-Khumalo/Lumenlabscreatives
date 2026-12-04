package config

import (
	"strings"
	"testing"
)

func env(m map[string]string) func(string) string { return func(k string) string { return m[k] } }

const pepper = "MDEyMzQ1Njc4OTAxMjM0NTY3ODkwMTIzNDU2Nzg5MDE=" // 32 bytes, test only

func TestLoadValid(t *testing.T) {
	c, err := Load(env(map[string]string{"PINGO_DATABASE_URL": "postgres://x", "PINGO_PASSWORD_PEPPER": pepper,
		"PINGO_ALLOWED_ORIGINS": "http://localhost:5000, http://127.0.0.1:5000"}))
	if err != nil {
		t.Fatal(err)
	}
	if c.Env != "local" || c.AccessTokenTTL.Minutes() != 15 || len(c.AllowedOrigins) != 2 {
		t.Fatalf("unexpected defaults: %+v", c)
	}
}

func TestLoadRejectsMissingSecretsAndUnsafeSettings(t *testing.T) {
	_, err := Load(env(map[string]string{}))
	if err == nil || !strings.Contains(err.Error(), "PINGO_DATABASE_URL") || !strings.Contains(err.Error(), "PINGO_PASSWORD_PEPPER") {
		t.Fatalf("expected missing-config errors, got %v", err)
	}
	_, err = Load(env(map[string]string{"PINGO_ENV": "production", "PINGO_DATABASE_URL": "x", "PINGO_PASSWORD_PEPPER": pepper,
		"PINGO_ALLOWED_ORIGINS": "*", "PINGO_ARGON2_MEMORY_KIB": "1024"}))
	if err == nil || !strings.Contains(err.Error(), "'*'") || !strings.Contains(err.Error(), "ARGON2") {
		t.Fatalf("production must reject wildcard origins and weak argon2: %v", err)
	}
	_, err = Load(env(map[string]string{"PINGO_DATABASE_URL": "x", "PINGO_PASSWORD_PEPPER": "c2hvcnQ="}))
	if err == nil {
		t.Fatal("short pepper must be rejected")
	}
}
