package blobstore

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"strings"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/credentials"
	"github.com/aws/aws-sdk-go-v2/service/s3"
	"github.com/aws/aws-sdk-go-v2/service/s3/types"
)

// S3 stores blobs in an S3-compatible bucket (Supabase Storage, Cloudflare R2, AWS S3, MinIO).
// Used where the server's disk isn't persistent (e.g. Render). The bucket must be PRIVATE:
// every download is still authorised and proxied by the API; clients never get bucket URLs.
type S3 struct {
	c      *s3.Client
	bucket string
}

// S3Config describes the bucket. Endpoint may include a path, e.g.
// https://<project>.supabase.co/storage/v1/s3 (path-style addressing is used).
type S3Config struct {
	Endpoint, Region, Bucket, AccessKey, SecretKey string
}

func NewS3(cfg S3Config) (*S3, error) {
	if !strings.HasPrefix(cfg.Endpoint, "http") || cfg.Bucket == "" {
		return nil, errors.New("blobstore: S3 endpoint and bucket are required")
	}
	region := cfg.Region
	if region == "" {
		region = "us-east-1"
	}
	c := s3.New(s3.Options{
		BaseEndpoint: aws.String(strings.TrimRight(cfg.Endpoint, "/")),
		Region:       region,
		UsePathStyle: true,
		Credentials:  credentials.NewStaticCredentialsProvider(cfg.AccessKey, cfg.SecretKey, ""),
	})
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	if _, err := c.HeadBucket(ctx, &s3.HeadBucketInput{Bucket: aws.String(cfg.Bucket)}); err != nil {
		return nil, fmt.Errorf("blobstore: bucket %q not reachable (create it as a private bucket): %w", cfg.Bucket, err)
	}
	return &S3{c: c, bucket: cfg.Bucket}, nil
}

func opCtx() (context.Context, context.CancelFunc) {
	return context.WithTimeout(context.Background(), 10*time.Minute)
}

func (s *S3) Put(key string, data []byte) error {
	if !keyRe.MatchString(key) {
		return errors.New("blobstore: invalid key")
	}
	c, cancel := opCtx()
	defer cancel()
	_, err := s.c.PutObject(c, &s3.PutObjectInput{Bucket: &s.bucket, Key: &key, Body: bytes.NewReader(data),
		ContentLength: aws.Int64(int64(len(data))), ContentType: aws.String("application/octet-stream")})
	return err
}

func (s *S3) PutFile(key, srcPath string) error {
	if !keyRe.MatchString(key) {
		return errors.New("blobstore: invalid key")
	}
	f, err := os.Open(srcPath)
	if err != nil {
		return err
	}
	st, err := f.Stat()
	if err != nil {
		f.Close()
		return err
	}
	c, cancel := opCtx()
	defer cancel()
	_, err = s.c.PutObject(c, &s3.PutObjectInput{Bucket: &s.bucket, Key: &key, Body: f,
		ContentLength: aws.Int64(st.Size()), ContentType: aws.String("application/octet-stream")})
	f.Close()
	if err != nil {
		return err
	}
	return os.Remove(srcPath)
}

// Open returns a seekable reader: each Read after a Seek fetches the rest of the object with a
// ranged GET, so http.ServeContent can serve Range requests (video scrubbing) efficiently.
func (s *S3) Open(key string) (ReadSeekCloser, error) {
	if !keyRe.MatchString(key) {
		return nil, ErrNotFound
	}
	c, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	h, err := s.c.HeadObject(c, &s3.HeadObjectInput{Bucket: &s.bucket, Key: &key})
	if err != nil {
		var nf *types.NotFound
		var nk *types.NoSuchKey
		if errors.As(err, &nf) || errors.As(err, &nk) || strings.Contains(err.Error(), "StatusCode: 404") {
			return nil, ErrNotFound
		}
		return nil, err
	}
	return &s3Reader{s: s, key: key, size: aws.ToInt64(h.ContentLength)}, nil
}

type s3Reader struct {
	s    *S3
	key  string
	size int64
	off  int64
	body io.ReadCloser
}

func (r *s3Reader) Read(p []byte) (int, error) {
	if r.off >= r.size {
		return 0, io.EOF
	}
	if r.body == nil {
		rng := fmt.Sprintf("bytes=%d-", r.off)
		out, err := r.s.c.GetObject(context.Background(), &s3.GetObjectInput{Bucket: &r.s.bucket, Key: &r.key, Range: &rng})
		if err != nil {
			return 0, err
		}
		r.body = out.Body
	}
	n, err := r.body.Read(p)
	r.off += int64(n)
	return n, err
}

func (r *s3Reader) Seek(offset int64, whence int) (int64, error) {
	var abs int64
	switch whence {
	case io.SeekStart:
		abs = offset
	case io.SeekCurrent:
		abs = r.off + offset
	case io.SeekEnd:
		abs = r.size + offset
	}
	if abs < 0 {
		return 0, errors.New("blobstore: negative seek")
	}
	if abs != r.off && r.body != nil {
		r.body.Close()
		r.body = nil
	}
	r.off = abs
	return abs, nil
}

func (r *s3Reader) Close() error {
	if r.body != nil {
		return r.body.Close()
	}
	return nil
}

func (s *S3) Delete(key string) error {
	if !keyRe.MatchString(key) {
		return nil
	}
	c, cancel := opCtx()
	defer cancel()
	_, err := s.c.DeleteObject(c, &s3.DeleteObjectInput{Bucket: &s.bucket, Key: &key})
	return err
}
