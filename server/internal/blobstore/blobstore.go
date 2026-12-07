// Package blobstore stores attachment bytes outside PostgreSQL.
//
// The filesystem implementation is for local development and single-server deployments.
// Production with more than one API instance needs an S3-compatible implementation of
// Store (see docs/DEPLOYMENT_STRATEGY.md); no storage credentials are ever sent to clients,
// because every download is proxied through an authorised API endpoint.
package blobstore

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
)

// Store is the blob storage abstraction.
type Store interface {
	Put(key string, data []byte) error
	// PutFile moves a finished local file (e.g. a staged upload) into the store.
	PutFile(key, srcPath string) error
	Open(key string) (ReadSeekCloser, error)
	Delete(key string) error
}

// ReadSeekCloser is what http.ServeContent needs.
type ReadSeekCloser interface {
	io.ReadSeeker
	io.Closer
}

// ErrNotFound is returned for missing blobs.
var ErrNotFound = errors.New("blob not found")

var keyRe = regexp.MustCompile(`^[0-9a-f]{2}/[0-9a-f]{2}/[0-9a-f]{32}(\.preview|\.orig|\.low)?$`)

// NewKey returns a random, unguessable storage key.
func NewKey() string {
	b := make([]byte, 16)
	_, _ = rand.Read(b)
	h := hex.EncodeToString(b)
	return h[:2] + "/" + h[2:4] + "/" + h
}

// FS stores blobs as files under Root (created with 0700, files 0600).
type FS struct{ Root string }

// NewFS creates the root directory if needed.
func NewFS(root string) (*FS, error) {
	if root == "" {
		return nil, errors.New("blobstore: empty root")
	}
	if err := os.MkdirAll(root, 0o700); err != nil {
		return nil, fmt.Errorf("blobstore: %w", err)
	}
	return &FS{Root: root}, nil
}

func (f *FS) path(key string) (string, error) {
	if !keyRe.MatchString(key) {
		return "", fmt.Errorf("blobstore: invalid key")
	}
	return filepath.Join(f.Root, filepath.FromSlash(key)), nil
}

// Put writes atomically (temp file + rename).
func (f *FS) Put(key string, data []byte) error {
	p, err := f.path(key)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(p), 0o700); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(p), ".upload-*")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	if _, err := tmp.Write(data); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Chmod(0o600); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), p)
}

// PutFile moves srcPath into the store (rename on the same filesystem, copy otherwise).
func (f *FS) PutFile(key, srcPath string) error {
	p, err := f.path(key)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(p), 0o700); err != nil {
		return err
	}
	if err := os.Chmod(srcPath, 0o600); err != nil {
		return err
	}
	if err := os.Rename(srcPath, p); err == nil {
		return nil
	}
	in, err := os.Open(srcPath)
	if err != nil {
		return err
	}
	defer in.Close()
	tmp, err := os.CreateTemp(filepath.Dir(p), ".upload-*")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	if _, err := io.Copy(tmp, in); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	if err := os.Rename(tmp.Name(), p); err != nil {
		return err
	}
	return os.Remove(srcPath)
}

// StagingDir is a private directory for uploads in progress (same filesystem as the store,
// so finished uploads are moved into place without copying).
func (f *FS) StagingDir() (string, error) {
	d := filepath.Join(f.Root, "staging")
	return d, os.MkdirAll(d, 0o700)
}

// Open opens a blob for reading.
func (f *FS) Open(key string) (ReadSeekCloser, error) {
	p, err := f.path(key)
	if err != nil {
		return nil, err
	}
	fh, err := os.Open(p)
	if errors.Is(err, os.ErrNotExist) {
		return nil, ErrNotFound
	}
	return fh, err
}

// Delete removes a blob; deleting a missing blob is not an error.
func (f *FS) Delete(key string) error {
	p, err := f.path(key)
	if err != nil {
		return err
	}
	if err := os.Remove(p); err != nil && !errors.Is(err, os.ErrNotExist) {
		return err
	}
	return nil
}
