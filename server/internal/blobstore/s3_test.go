package blobstore

import (
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"

	"github.com/johannesboyne/gofakes3"
	"github.com/johannesboyne/gofakes3/backend/s3mem"
)

func TestS3Store(t *testing.T) {
	be := s3mem.New()
	if err := be.CreateBucket("media"); err != nil {
		t.Fatal(err)
	}
	// Serve under Supabase's path prefix to prove endpoints with a path work.
	srv := httptest.NewServer(http.StripPrefix("/storage/v1/s3", gofakes3.New(be).Server()))
	defer srv.Close()
	if _, err := NewS3(S3Config{Endpoint: srv.URL + "/storage/v1/s3", Region: "us-east-1", Bucket: "missing", AccessKey: "k", SecretKey: "s"}); err == nil {
		t.Fatal("missing bucket accepted")
	}
	s, err := NewS3(S3Config{Endpoint: srv.URL + "/storage/v1/s3", Region: "us-east-1", Bucket: "media", AccessKey: "k", SecretKey: "s"})
	if err != nil {
		t.Fatal(err)
	}
	key := NewKey()
	if err := s.Put(key, []byte("hello world")); err != nil {
		t.Fatal(err)
	}
	r, err := s.Open(key)
	if err != nil {
		t.Fatal(err)
	}
	r.Seek(6, io.SeekStart)
	b, _ := io.ReadAll(r)
	r.Close()
	if string(b) != "world" {
		t.Fatalf("range read: %q", b)
	}
	f := filepath.Join(t.TempDir(), "staged")
	os.WriteFile(f, []byte("video"), 0o600)
	k2 := NewKey() + ".low"
	if err := s.PutFile(k2, f); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(f); !os.IsNotExist(err) {
		t.Fatal("staged file not consumed")
	}
	if err := s.Delete(key); err != nil {
		t.Fatal(err)
	}
	if _, err := s.Open(key); err != ErrNotFound {
		t.Fatalf("deleted blob: %v", err)
	}
	if err := s.Put("../evil", []byte("x")); err == nil {
		t.Fatal("invalid key accepted")
	}
}
