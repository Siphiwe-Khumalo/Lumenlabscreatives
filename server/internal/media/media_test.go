package media

import (
	"archive/zip"
	"bytes"
	"image"
	"image/color"
	"image/gif"
	"image/png"
	"testing"
)

func TestOrientRotates90(t *testing.T) {
	src := image.NewNRGBA(image.Rect(0, 0, 3, 2))
	src.Set(0, 0, color.NRGBA{255, 0, 0, 255}) // top-left red
	out := Orient(src, 6)                      // rotate 90° clockwise
	if b := out.Bounds(); b.Dx() != 2 || b.Dy() != 3 {
		t.Fatalf("dims %v", b)
	}
	if r, _, _, _ := out.At(1, 0).RGBA(); r>>8 != 255 {
		t.Fatal("top-left pixel should move to top-right after 90° CW")
	}
}

func TestProcessImageRejectsBombsAndFakes(t *testing.T) {
	var buf bytes.Buffer
	_ = png.Encode(&buf, image.NewGray(image.Rect(0, 0, 20000, 1)))
	if _, err := ProcessImage(buf.Bytes()); err != ErrTooLarge {
		t.Fatalf("expected ErrTooLarge, got %v", err)
	}
	if _, err := ProcessImage([]byte("GIF89a not really")); err == nil {
		t.Fatal("fake gif accepted")
	}
	buf.Reset()
	_ = png.Encode(&buf, image.NewRGBA(image.Rect(0, 0, 1000, 500)))
	img, err := ProcessImage(buf.Bytes())
	if err != nil || img.Mime != "image/png" || len(img.Preview) == 0 {
		t.Fatalf("png: %v", err)
	}
	pv, _, _ := image.DecodeConfig(bytes.NewReader(img.Preview))
	if pv.Width != 960 || pv.Height != 480 {
		t.Fatalf("preview size %dx%d", pv.Width, pv.Height)
	}
}

func zipWith(names ...string) []byte {
	var buf bytes.Buffer
	w := zip.NewWriter(&buf)
	for _, n := range names {
		f, _ := w.Create(n)
		_, _ = f.Write([]byte("x"))
	}
	_ = w.Close()
	return buf.Bytes()
}

func TestCheckDocument(t *testing.T) {
	cases := []struct {
		data     []byte
		name     string
		wantMime string
		wantName string
	}{
		{[]byte("%PDF-1.4"), "a.pdf", "application/pdf", "a.pdf"},
		{zipWith("[Content_Types].xml", "word/document.xml"), "letter", "application/vnd.openxmlformats-officedocument.wordprocessingml.document", "letter.docx"},
		{[]byte("name,age\nann,3\n"), "people.csv", "text/csv; charset=utf-8", "people.csv"},
		{[]byte("hello"), "notes.exe", "text/plain; charset=utf-8", "notes.exe.txt"},
	}
	for _, c := range cases {
		d, err := CheckDocument(c.data, c.name)
		if err != nil || d.Mime != c.wantMime || d.Filename != c.wantName {
			t.Fatalf("%s: %+v %v", c.name, d, err)
		}
	}
	for name, data := range map[string][]byte{
		"plain zip":    zipWith("a.txt"),
		"macro docx":   zipWith("[Content_Types].xml", "word/document.xml", "word/vbaProject.bin"),
		"binary":       {0x00, 0x01, 0x02, 0xFF},
		"windows exe":  []byte("MZ\x90\x00\x03\x00"),
		"invalid utf8": {0xC3, 0x28, 0x41},
	} {
		if _, err := CheckDocument(data, "x.pdf"); err == nil {
			t.Fatalf("%s accepted", name)
		}
	}
}

func TestSanitizeFilename(t *testing.T) {
	for in, want := range map[string]string{
		"../../etc/passwd":     "passwd",
		`C:\Users\x\cv.pdf`:    "cv.pdf",
		".hidden":              "hidden",
		"a\x00b\nc.txt":        "abc.txt",
		"":                     "file",
		"report \"final\".pdf": "report final.pdf",
	} {
		if got := SanitizeFilename(in); got != want {
			t.Fatalf("%q → %q, want %q", in, got, want)
		}
	}
}

func TestCheckAudio(t *testing.T) {
	ok := map[string][]byte{
		"audio/mp4":  append([]byte{0, 0, 0, 0x20}, []byte("ftypM4A ............")...),
		"audio/webm": append([]byte{0x1A, 0x45, 0xDF, 0xA3}, make([]byte, 20)...),
		"audio/ogg":  append([]byte("OggS"), make([]byte, 20)...),
	}
	for mime, data := range ok {
		if a, err := CheckAudio(data); err != nil || a.Mime != mime {
			t.Fatalf("%s: %v %v", mime, a, err)
		}
	}
	if _, err := CheckAudio([]byte("<html>this is not audio at all</html>")); err == nil {
		t.Fatal("html accepted as audio")
	}
}

func TestAnimatedGIFAccepted(t *testing.T) {
	var buf bytes.Buffer
	pal := color.Palette{color.Black, color.White}
	g := &gif.GIF{LoopCount: 0}
	for i := 0; i < 3; i++ {
		f := image.NewPaletted(image.Rect(0, 0, 8, 8), pal)
		f.SetColorIndex(i, i, 1)
		g.Image, g.Delay = append(g.Image, f), append(g.Delay, 10)
	}
	if err := gif.EncodeAll(&buf, g); err != nil {
		t.Fatal(err)
	}
	img, err := ProcessImage(buf.Bytes())
	if err != nil || img.Mime != "image/gif" {
		t.Fatalf("gif: %v %v", err, img)
	}
	if out, _ := gif.DecodeAll(bytes.NewReader(img.Data)); len(out.Image) != 3 {
		t.Fatal("animation frames lost")
	}
}
