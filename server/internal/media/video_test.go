package media

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func mp4box(typ string, parts ...[]byte) []byte {
	body := bytes.Join(parts, nil)
	b := make([]byte, 8, 8+len(body))
	binary.BigEndian.PutUint32(b, uint32(8+len(body)))
	copy(b[4:], typ)
	return append(b, body...)
}

// syntheticMP4 builds a structurally valid MP4 with a rotated 1920x1080 avc1 track and a
// QuickTime location tag.
func syntheticMP4(brand string) []byte {
	mvhd := make([]byte, 100)
	binary.BigEndian.PutUint32(mvhd[12:], 1000) // timescale
	binary.BigEndian.PutUint32(mvhd[16:], 4500) // duration → 4.5 s
	tkhd := make([]byte, 84)
	m := tkhd[40:76] // matrix for 90° rotation
	binary.BigEndian.PutUint32(m[4:], 0x10000)
	binary.BigEndian.PutUint32(m[12:], uint32(0xFFFF0000))
	binary.BigEndian.PutUint32(m[32:], 0x40000000)
	binary.BigEndian.PutUint32(tkhd[76:], 1920<<16)
	binary.BigEndian.PutUint32(tkhd[80:], 1080<<16)
	hdlr := append(make([]byte, 8), []byte("vide\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00")...)
	stsd := append([]byte{0, 0, 0, 0, 0, 0, 0, 1}, mp4box("avc1", make([]byte, 78))...)
	udta := mp4box("udta", mp4box("\xa9xyz", []byte("\x00\x12\x15\xc7"+canary)))
	moov := mp4box("moov", mp4box("mvhd", mvhd),
		mp4box("trak", mp4box("tkhd", tkhd), mp4box("mdia", mp4box("hdlr", hdlr), mp4box("minf", mp4box("stbl", mp4box("stsd", stsd))))),
		udta, mp4box("meta", []byte("com.apple.quicktime.location.ISO6709"+canary)))
	return bytes.Join([][]byte{mp4box("ftyp", []byte(brand+"\x00\x00\x02\x00isomiso2")), moov, mp4box("mdat", []byte("frame-data-unchanged"))}, nil)
}

type memFile struct{ b []byte }

func (m *memFile) ReadAt(p []byte, off int64) (int, error) {
	if off >= int64(len(m.b)) {
		return 0, os.ErrClosed
	}
	n := copy(p, m.b[off:])
	return n, nil
}
func (m *memFile) WriteAt(p []byte, off int64) (int, error) { return copy(m.b[off:], p), nil }

func TestCheckVideoParsesAndNeutralisesMetadata(t *testing.T) {
	src := syntheticMP4("isom")
	f := &memFile{append([]byte{}, src...)}
	v, err := CheckVideo(f, int64(len(f.b)))
	if err != nil {
		t.Fatal(err)
	}
	if v.Mime != "video/mp4" || v.Codec != "avc1" || v.Rotation != 90 || v.Width != 1080 || v.Height != 1920 || v.DurationMs != 4500 {
		t.Fatalf("parsed %+v", v)
	}
	if v.MetadataBoxes != 2 || len(f.b) != len(src) {
		t.Fatalf("metadata boxes %d, size %d→%d", v.MetadataBoxes, len(src), len(f.b))
	}
	if bytes.Contains(f.b, []byte("udta")) || bytes.Contains(f.b, []byte("\x00meta")) {
		t.Fatal("metadata box still active")
	}
	if !bytes.Contains(f.b, []byte("frame-data-unchanged")) {
		t.Fatal("media data changed")
	}
	if v, _ := CheckVideo(&memFile{syntheticMP4("qt  ")}, int64(len(src))); v == nil || v.Mime != "video/quicktime" {
		t.Fatal("QuickTime brand not detected")
	}
}

func TestCheckVideoRejects(t *testing.T) {
	for name, b := range map[string][]byte{
		"html":           []byte("<html><body>not a video at all</body></html>"),
		"truncated":      syntheticMP4("isom")[:60],
		"webm-like-mkv":  append([]byte{0x1A, 0x45, 0xDF, 0xA3}, []byte("matroska........................")...),
		"no-moov (m4a?)": bytes.Join([][]byte{mp4box("ftyp", []byte("M4A \x00\x00\x00\x00")), mp4box("mdat", []byte("x"))}, nil),
	} {
		if _, err := CheckVideo(&memFile{b}, int64(len(b))); err == nil {
			t.Fatalf("%s accepted", name)
		}
	}
}

// TestRealVideoMetadataStripIsLossless uses FFmpeg (skipped if absent) to make a real MP4 with
// a location tag, strips it, and checks every decoded frame is identical.
func TestRealVideoMetadataStripIsLossless(t *testing.T) {
	ff, err := exec.LookPath("ffmpeg")
	if err != nil {
		t.Skip("ffmpeg not installed")
	}
	dir := t.TempDir()
	in := filepath.Join(dir, "in.mp4")
	cmd := exec.Command(ff, "-v", "error", "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=30:duration=1",
		"-c:v", "libx264", "-pix_fmt", "yuv420p", "-metadata", "location=+51.5007-000.1246/", "-metadata", "comment="+canary, "-y", in)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Skipf("ffmpeg cannot encode h264 here: %v %s", err, out)
	}
	frames := func(p string) [32]byte {
		out, err := exec.Command(ff, "-v", "error", "-i", p, "-f", "rawvideo", "-pix_fmt", "rgb24", "-").Output()
		if err != nil || len(out) == 0 {
			t.Fatalf("decode %s: %v", p, err)
		}
		return sha256.Sum256(out)
	}
	before := frames(in)
	raw, _ := os.ReadFile(in)
	if !bytes.Contains(raw, []byte(canary)) {
		t.Fatal("fixture lacks metadata")
	}
	fh, err := os.OpenFile(in, os.O_RDWR, 0)
	if err != nil {
		t.Fatal(err)
	}
	st, _ := fh.Stat()
	v, err := CheckVideo(fh, st.Size())
	fh.Close()
	if err != nil {
		t.Fatal(err)
	}
	if v.Codec != "avc1" || v.Width != 640 || v.Height != 360 || v.DurationMs < 900 {
		t.Fatalf("parsed %+v", v)
	}
	if frames(in) != before {
		t.Fatal("decoded frames changed")
	}
	probe, _ := exec.Command(ff, "-hide_banner", "-i", in).CombinedOutput()
	if bytes.Contains(probe, []byte("51.5007")) || bytes.Contains(probe, []byte(canary)) {
		t.Fatalf("metadata still visible to players:\n%s", probe)
	}
}
