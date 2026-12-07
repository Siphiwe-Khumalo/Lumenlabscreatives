package media

import (
	"bytes"
	"encoding/base64"
	"encoding/binary"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"math"
	"math/rand"
	"testing"
)

const canary = "PINGO-LOCATION-CANARY-51.5007N-0.1246W"

// photo returns a noisy RGB image (noise makes any re-encoding detectable).
func photo(w, h int) *image.NRGBA {
	r := rand.New(rand.NewSource(int64(w*h + 7)))
	img := image.NewNRGBA(image.Rect(0, 0, w, h))
	for i := range img.Pix {
		img.Pix[i] = byte(r.Intn(256))
	}
	for i := 3; i < len(img.Pix); i += 4 {
		img.Pix[i] = 255
	}
	return img
}

// jpegWithMetadata encodes img and inserts EXIF (orientation + location canary), XMP and a comment.
func jpegWithMetadata(t *testing.T, img image.Image, orientation int) []byte {
	t.Helper()
	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, img, &jpeg.Options{Quality: 95}); err != nil {
		t.Fatal(err)
	}
	src := buf.Bytes()
	exif := minimalExif(orientation)
	exif = append(exif, []byte(canary)...) // trailing bytes inside the APP1 payload
	binary.BigEndian.PutUint16(exif[2:], uint16(len(exif)-2))
	seg := func(marker byte, payload string) []byte {
		s := []byte{0xFF, marker, 0, 0}
		binary.BigEndian.PutUint16(s[2:], uint16(len(payload)+2))
		return append(s, payload...)
	}
	out := append([]byte{}, src[:2]...)
	out = append(out, exif...)
	out = append(out, seg(0xE1, "http://ns.adobe.com/xap/1.0/\x00<x:xmpmeta>"+canary+"</x:xmpmeta>")...)
	out = append(out, seg(0xFE, "comment "+canary)...)
	out = append(out, src[2:]...)
	return append(out, []byte("trailing multi-picture data "+canary)...)
}

func decodePix(t *testing.T, b []byte) *image.NRGBA {
	t.Helper()
	img, _, err := image.Decode(bytes.NewReader(b))
	if err != nil {
		t.Fatal(err)
	}
	return toNRGBA(img)
}

func samePixels(a, b *image.NRGBA) bool { return a.Bounds() == b.Bounds() && bytes.Equal(a.Pix, b.Pix) }

func TestStripJPEGIsLossless(t *testing.T) {
	data := jpegWithMetadata(t, photo(320, 200), 1)
	out, err := StripJPEG(data)
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Contains(out, []byte(canary)) {
		t.Fatal("location canary survived stripping")
	}
	if !samePixels(decodePix(t, data), decodePix(t, out)) {
		t.Fatal("pixels changed: stripping must not re-encode")
	}
	if exifOrientation(out) != 1 || bytes.Contains(out, []byte("Exif")) {
		t.Fatal("orientation 1 needs no EXIF at all")
	}
	if _, err := StripJPEG(data[:len(data)/2]); err == nil {
		t.Fatal("truncated JPEG accepted")
	}
}

func TestHDKeepsSourcePixelsWhenWithinLimits(t *testing.T) {
	data := jpegWithMetadata(t, photo(1200, 800), 1)
	img, err := ProcessImageQuality(data, true)
	if err != nil {
		t.Fatal(err)
	}
	if !img.Lossless || img.Original != nil {
		t.Fatalf("expected lossless delivery copy and no separate original (lossless=%v)", img.Lossless)
	}
	if bytes.Contains(img.Data, []byte(canary)) || bytes.Contains(img.Preview, []byte(canary)) {
		t.Fatal("metadata leaked")
	}
	if !samePixels(decodePix(t, data), decodePix(t, img.Data)) {
		t.Fatal("HD copy of an in-limits photo must be pixel-identical")
	}
}

func TestOriginalModePreservesPixelsAndOrientation(t *testing.T) {
	src := photo(5000, 3000)
	data := jpegWithMetadata(t, src, 6) // rotated 90°, larger than HD
	img, err := ProcessImageQuality(data, true)
	if err != nil {
		t.Fatal(err)
	}
	// Delivery: upright and within HD.
	if img.Width != 2458 || img.Height != 4096 || img.Lossless {
		t.Fatalf("delivery %dx%d lossless=%v", img.Width, img.Height, img.Lossless)
	}
	d := decodePix(t, img.Data)
	if d.Bounds().Dx() != 2458 || d.Bounds().Dy() != 4096 {
		t.Fatalf("decoded delivery %v", d.Bounds())
	}
	// Original: same compressed pixels as uploaded, orientation preserved, location gone.
	if img.Original == nil || img.OriginalMime != "image/jpeg" {
		t.Fatal("original missing")
	}
	if bytes.Contains(img.Original, []byte(canary)) {
		t.Fatal("location canary in original")
	}
	if exifOrientation(img.Original) != 6 {
		t.Fatalf("orientation lost: %d", exifOrientation(img.Original))
	}
	if !samePixels(decodePix(t, data), decodePix(t, img.Original)) {
		t.Fatal("original pixels changed")
	}
	if p, _, _ := image.DecodeConfig(bytes.NewReader(img.Preview)); p.Width != 576 || p.Height != 960 {
		t.Fatalf("preview not upright: %dx%d", p.Width, p.Height)
	}
}

func TestHDQualityOfDownscaledCopy(t *testing.T) {
	// A smooth gradient (like sky) must not band or blur badly when downscaled to HD.
	src := image.NewNRGBA(image.Rect(0, 0, 6000, 4000))
	for y := 0; y < 4000; y++ {
		for x := 0; x < 6000; x++ {
			src.SetNRGBA(x, y, color.NRGBA{uint8(x * 255 / 6000), uint8(y * 255 / 4000), 180, 255})
		}
	}
	var buf bytes.Buffer
	_ = png.Encode(&buf, src)
	img, err := ProcessImageQuality(buf.Bytes(), false)
	if err != nil {
		t.Fatal(err)
	}
	if img.Width != 4096 || img.Height != 2731 || img.Mime != "image/jpeg" {
		t.Fatalf("got %dx%d %s", img.Width, img.Height, img.Mime)
	}
	got := decodePix(t, img.Data)
	ref := toNRGBA(scale(src, HDMaxSide))
	if p := psnr(ref, got); p < 40 {
		t.Fatalf("HD copy PSNR %.1f dB, want ≥ 40 dB (visually lossless)", p)
	}
}

func TestStripPNGDropsTextKeepsPixels(t *testing.T) {
	var buf bytes.Buffer
	_ = png.Encode(&buf, photo(64, 48))
	b := buf.Bytes()
	chunk := func(typ, data string) []byte {
		c := make([]byte, 8, 12+len(data))
		binary.BigEndian.PutUint32(c, uint32(len(data)))
		copy(c[4:], typ)
		c = append(c, data...)
		return append(c, 0, 0, 0, 0) // CRC unchecked by decoders for ancillary chunks we drop
	}
	withText := append(append(append([]byte{}, b[:33]...), chunk("tEXt", "Location\x00"+canary)...), b[33:]...)
	out, err := StripPNG(withText)
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Contains(out, []byte(canary)) || !bytes.Equal(out, b) {
		t.Fatal("PNG metadata not stripped exactly")
	}
}

func TestStripWebP(t *testing.T) {
	vp8l, _ := base64.StdEncoding.DecodeString("UklGRhoAAABXRUJQVlA4TA0AAAAvAAAAEAcQERGIiP4HAA==") // 1x1 lossless
	body := vp8l[12:]                                                                              // the VP8L chunk
	vp8x := []byte("VP8X\x0a\x00\x00\x00\x0c\x00\x00\x00\x00\x00\x00\x00\x00\x00")                 // EXIF|XMP flags, 1x1 canvas
	exif := append([]byte("EXIF"), 0, 0, 0, 0)
	binary.LittleEndian.PutUint32(exif[4:], uint32(len(canary)))
	exif = append(exif, canary...)
	if len(canary)%2 == 1 {
		exif = append(exif, 0)
	}
	riff := append([]byte("RIFF\x00\x00\x00\x00WEBP"), append(append(vp8x, body...), exif...)...)
	binary.LittleEndian.PutUint32(riff[4:], uint32(len(riff)-8))
	out, err := StripWebP(riff)
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Contains(out, []byte(canary)) || out[20]&0x0c != 0 {
		t.Fatal("EXIF not removed / flags not cleared")
	}
	if _, f, err := image.DecodeConfig(bytes.NewReader(out)); err != nil || f != "webp" {
		t.Fatalf("stripped webp no longer decodes: %v", err)
	}
}

// psnr compares two equally sized images (RGB channels).
func psnr(a, b *image.NRGBA) float64 {
	var se float64
	n := 0
	for i := 0; i < len(a.Pix); i += 4 {
		for c := 0; c < 3; c++ {
			d := float64(a.Pix[i+c]) - float64(b.Pix[i+c])
			se += d * d
			n++
		}
	}
	if se == 0 {
		return 99
	}
	mse := se / float64(n)
	return 10 * log10(255*255/mse)
}

func log10(x float64) float64 { return math.Log10(x) }
