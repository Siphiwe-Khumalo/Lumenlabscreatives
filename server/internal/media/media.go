// Package media validates uploaded attachments by their content (never by the client's
// claimed type or file name) and produces image previews.
//
// Images are fully decoded (rejecting files that only look like images). Metadata such as
// EXIF/GPS is removed losslessly (strip.go); pixels are re-encoded only when an HD
// delivery copy must be smaller than the source or needs rotating (ADR-024). Documents are restricted to an allowlist of
// formats checked by structure. Voice notes are checked by container signature.
package media

import (
	"archive/zip"
	"bytes"
	"encoding/binary"
	"errors"
	"image"
	"image/color"
	stddraw "image/draw"
	"image/gif"
	"image/jpeg"
	"image/png"
	"path"
	"strings"
	"unicode"
	"unicode/utf8"

	"golang.org/x/image/draw"
	_ "golang.org/x/image/webp" // registers the WebP decoder
)

var (
	// ErrUnsupported means the content is not an accepted format for the attachment kind.
	ErrUnsupported = errors.New("unsupported file type")
	// ErrTooLarge means the image dimensions exceed the decode limits.
	ErrTooLarge = errors.New("image dimensions too large")
	// ErrCorrupt means the content claims a supported format but does not decode.
	ErrCorrupt = errors.New("file is damaged or not what it claims to be")
)

const (
	maxPixels     = 52_000_000 // decode limit (≈208 MB RGBA; 50 MP phone cameras) — guards against decompression bombs
	maxSide       = 12_000
	HDMaxSide     = 4096 // HD delivery copy: long edge (ADR-024)
	previewSide   = 960  // in-chat preview: sharp on 3x screens at bubble size
	jpegQuality   = 92
	previewQualty = 80
)

// Image is a validated image: the HD delivery copy, an optional original, and a preview.
// All variants are free of location/device metadata.
type Image struct {
	Data          []byte // HD delivery copy
	Mime, Ext     string
	Width, Height int  // of the delivery copy, as displayed
	Lossless      bool // Data is the source pixels unchanged (metadata removed only)
	Preview       []byte
	// Original is set in original-quality mode when it differs from Data: the uploaded file
	// with metadata removed losslessly (pixels identical to what the user picked).
	Original     []byte
	OriginalMime string
}

// ProcessImage validates an image and returns its HD delivery copy and preview.
func ProcessImage(data []byte) (*Image, error) { return ProcessImageQuality(data, false) }

// ProcessImageQuality validates an image (JPEG, PNG, GIF, WebP) and produces the HD delivery
// copy and preview; with original=true it also keeps the metadata-stripped original.
//
// The delivery copy is the source itself (losslessly stripped) whenever it is already within
// HD limits and needs no rotation; otherwise it is rotated/downscaled and encoded at high
// quality. Compression is never applied just to save bytes.
func ProcessImageQuality(data []byte, original bool) (*Image, error) {
	cfg, format, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil {
		return nil, ErrUnsupported
	}
	if cfg.Width <= 0 || cfg.Height <= 0 {
		return nil, ErrCorrupt
	}
	if cfg.Width > maxSide || cfg.Height > maxSide || cfg.Width*cfg.Height > maxPixels {
		return nil, ErrTooLarge
	}
	img, _, err := image.Decode(bytes.NewReader(data))
	if err != nil {
		return nil, ErrCorrupt
	}
	var stripped []byte
	var mime, ext string
	orientation := 1
	switch format {
	case "jpeg":
		orientation = exifOrientation(data)
		stripped, err = StripJPEG(data)
		mime, ext = "image/jpeg", ".jpg"
	case "png":
		stripped, err = StripPNG(data)
		mime, ext = "image/png", ".png"
	case "webp":
		stripped, err = StripWebP(data)
		mime, ext = "image/webp", ".webp"
	case "gif":
		// Keep the bytes so animation survives; validate every frame decodes.
		if _, err := gif.DecodeAll(bytes.NewReader(data)); err != nil {
			return nil, ErrCorrupt
		}
		stripped, mime, ext = data, "image/gif", ".gif"
	default:
		return nil, ErrUnsupported
	}
	if err != nil {
		return nil, err
	}
	if c2, f2, err := image.DecodeConfig(bytes.NewReader(stripped)); err != nil || f2 != format || c2.Width != cfg.Width || c2.Height != cfg.Height {
		return nil, ErrCorrupt
	}

	upright := image.Image(img)
	if orientation > 1 {
		upright = Orient(toNRGBA(img), orientation)
	}
	b := upright.Bounds()
	out := &Image{}
	long := max(b.Dx(), b.Dy())
	if format == "gif" || (long <= HDMaxSide && orientation <= 1) {
		out.Data, out.Mime, out.Ext, out.Lossless = stripped, mime, ext, true
		out.Width, out.Height = b.Dx(), b.Dy()
	} else {
		hd := upright
		if long > HDMaxSide {
			hd = scale(upright, HDMaxSide)
		}
		var buf bytes.Buffer
		if format == "png" && !isOpaque(img) {
			err = png.Encode(&buf, hd)
			out.Mime, out.Ext = "image/png", ".png"
		} else {
			err = jpeg.Encode(&buf, hd, &jpeg.Options{Quality: jpegQuality})
			out.Mime, out.Ext = "image/jpeg", ".jpg"
		}
		if err != nil {
			return nil, err
		}
		hb := hd.Bounds()
		out.Data, out.Width, out.Height = buf.Bytes(), hb.Dx(), hb.Dy()
	}
	if original && !bytes.Equal(stripped, out.Data) {
		out.Original, out.OriginalMime = stripped, mime
	}
	out.Preview, err = Preview(upright)
	return out, err
}

// scale resizes img so its long edge is side (high-quality Catmull-Rom).
func scale(img image.Image, side int) image.Image {
	b := img.Bounds()
	w, h := b.Dx(), b.Dy()
	f := float64(side) / float64(max(w, h))
	tw, th := max(1, int(float64(w)*f+0.5)), max(1, int(float64(h)*f+0.5))
	dst := image.NewNRGBA(image.Rect(0, 0, tw, th))
	draw.CatmullRom.Scale(dst, dst.Bounds(), img, b, draw.Src, nil)
	return dst
}

// Preview renders a JPEG no larger than previewSide on its longest side, flattened onto white.
func Preview(img image.Image) ([]byte, error) {
	b := img.Bounds()
	w, h := b.Dx(), b.Dy()
	scale := float64(previewSide) / float64(max(w, h))
	if scale > 1 {
		scale = 1
	}
	tw, th := max(1, int(float64(w)*scale+0.5)), max(1, int(float64(h)*scale+0.5))
	dst := image.NewRGBA(image.Rect(0, 0, tw, th))
	stddraw.Draw(dst, dst.Bounds(), image.NewUniform(color.White), image.Point{}, stddraw.Src)
	draw.CatmullRom.Scale(dst, dst.Bounds(), img, b, draw.Over, nil)
	var buf bytes.Buffer
	err := jpeg.Encode(&buf, dst, &jpeg.Options{Quality: previewQualty})
	return buf.Bytes(), err
}

func isOpaque(img image.Image) bool {
	if o, ok := img.(interface{ Opaque() bool }); ok {
		return o.Opaque()
	}
	return false
}

func toNRGBA(img image.Image) *image.NRGBA {
	if n, ok := img.(*image.NRGBA); ok {
		return n
	}
	b := img.Bounds()
	n := image.NewNRGBA(image.Rect(0, 0, b.Dx(), b.Dy()))
	stddraw.Draw(n, n.Bounds(), img, b.Min, stddraw.Src)
	return n
}

// Orient applies an EXIF orientation (1–8) so the re-encoded image displays upright
// without the metadata that originally carried the rotation.
func Orient(src *image.NRGBA, o int) *image.NRGBA {
	if o < 2 || o > 8 {
		return src
	}
	w, h := src.Bounds().Dx(), src.Bounds().Dy()
	dw, dh := w, h
	if o >= 5 {
		dw, dh = h, w
	}
	dst := image.NewNRGBA(image.Rect(0, 0, dw, dh))
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			var dx, dy int
			switch o {
			case 2:
				dx, dy = w-1-x, y
			case 3:
				dx, dy = w-1-x, h-1-y
			case 4:
				dx, dy = x, h-1-y
			case 5:
				dx, dy = y, x
			case 6:
				dx, dy = h-1-y, x
			case 7:
				dx, dy = h-1-y, w-1-x
			case 8:
				dx, dy = y, w-1-x
			}
			si := src.PixOffset(x, y)
			di := dst.PixOffset(dx, dy)
			copy(dst.Pix[di:di+4], src.Pix[si:si+4])
		}
	}
	return dst
}

// exifOrientation reads the orientation tag from a JPEG's APP1 segment (1 if absent).
func exifOrientation(b []byte) int {
	if len(b) < 4 || b[0] != 0xFF || b[1] != 0xD8 {
		return 1
	}
	for i := 2; i+4 <= len(b); {
		if b[i] != 0xFF {
			return 1
		}
		marker := b[i+1]
		if marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) {
			i += 2
			continue
		}
		if marker == 0xDA || marker == 0xD9 {
			return 1
		}
		l := int(b[i+2])<<8 | int(b[i+3])
		if l < 2 || i+2+l > len(b) {
			return 1
		}
		if marker == 0xE1 {
			if o := parseExif(b[i+4 : i+2+l]); o > 0 {
				return o
			}
		}
		i += 2 + l
	}
	return 1
}

func parseExif(seg []byte) int {
	if len(seg) < 14 || string(seg[:6]) != "Exif\x00\x00" {
		return 0
	}
	t := seg[6:]
	var bo binary.ByteOrder
	switch string(t[:2]) {
	case "II":
		bo = binary.LittleEndian
	case "MM":
		bo = binary.BigEndian
	default:
		return 0
	}
	off := int(bo.Uint32(t[4:8]))
	if off < 8 || off+2 > len(t) {
		return 0
	}
	n := int(bo.Uint16(t[off:]))
	for k := 0; k < n; k++ {
		e := off + 2 + k*12
		if e+12 > len(t) {
			return 0
		}
		if bo.Uint16(t[e:]) == 0x0112 {
			if v := int(bo.Uint16(t[e+8:])); v >= 1 && v <= 8 {
				return v
			}
			return 0
		}
	}
	return 0
}

// Document is a validated document attachment.
type Document struct {
	Mime, Filename string
}

var ooxml = map[string]struct{ part, mime, ext string }{
	"docx": {"word/document.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.document", ".docx"},
	"xlsx": {"xl/workbook.xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", ".xlsx"},
	"pptx": {"ppt/presentation.xml", "application/vnd.openxmlformats-officedocument.presentationml.presentation", ".pptx"},
}

var textTypes = map[string]string{".txt": "text/plain; charset=utf-8", ".csv": "text/csv; charset=utf-8", ".md": "text/markdown; charset=utf-8"}

// CheckDocument accepts PDF, Office Open XML (docx/xlsx/pptx, macro-free) and UTF-8 text
// (txt/csv/md). The stored file name always ends in the extension of the detected type.
func CheckDocument(data []byte, filename string) (*Document, error) {
	name := SanitizeFilename(filename)
	ext := strings.ToLower(path.Ext(name))
	switch {
	case bytes.HasPrefix(data, []byte("%PDF-")):
		return &Document{"application/pdf", withExt(name, ".pdf")}, nil
	case bytes.HasPrefix(data, []byte("PK\x03\x04")):
		zr, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
		if err != nil {
			return nil, ErrCorrupt
		}
		files := map[string]bool{}
		for _, f := range zr.File {
			files[f.Name] = true
			if strings.HasSuffix(strings.ToLower(f.Name), "vbaproject.bin") {
				return nil, ErrUnsupported // macro-enabled documents are refused
			}
		}
		if !files["[Content_Types].xml"] {
			return nil, ErrUnsupported // arbitrary zip archives are not accepted
		}
		for _, t := range ooxml {
			if files[t.part] {
				return &Document{t.mime, withExt(name, t.ext)}, nil
			}
		}
		return nil, ErrUnsupported
	case utf8.Valid(data) && !bytes.ContainsRune(data, 0):
		mime, ok := textTypes[ext]
		if !ok {
			mime, name = textTypes[".txt"], withExt(name, ".txt")
		}
		return &Document{mime, name}, nil
	}
	return nil, ErrUnsupported
}

// Audio is a validated voice note container.
type Audio struct{ Mime, Ext string }

// CheckAudio identifies the audio container produced by the Pingo recorders:
// AAC in MP4/M4A (Android, iOS), Opus in WebM or Ogg (web), plus WAV and MP3.
func CheckAudio(data []byte) (*Audio, error) {
	switch {
	case len(data) < 16:
		return nil, ErrCorrupt
	case string(data[4:8]) == "ftyp":
		return &Audio{"audio/mp4", ".m4a"}, nil
	case bytes.HasPrefix(data, []byte{0x1A, 0x45, 0xDF, 0xA3}):
		return &Audio{"audio/webm", ".webm"}, nil
	case bytes.HasPrefix(data, []byte("OggS")):
		return &Audio{"audio/ogg", ".ogg"}, nil
	case bytes.HasPrefix(data, []byte("RIFF")) && string(data[8:12]) == "WAVE":
		return &Audio{"audio/wav", ".wav"}, nil
	case bytes.HasPrefix(data, []byte("ID3")) || (data[0] == 0xFF && data[1]&0xE0 == 0xE0):
		return &Audio{"audio/mpeg", ".mp3"}, nil
	}
	return nil, ErrUnsupported
}

// SanitizeFilename keeps a display-safe base name: no paths, control characters or
// leading dots, at most 120 characters.
func SanitizeFilename(name string) string {
	name = strings.ReplaceAll(name, "\\", "/")
	name = path.Base(name)
	name = strings.Map(func(r rune) rune {
		if unicode.IsControl(r) || r == '/' || r == '"' || r == utf8.RuneError {
			return -1
		}
		return r
	}, name)
	name = strings.TrimLeft(strings.TrimSpace(name), ".")
	if r := []rune(name); len(r) > 120 {
		ext := path.Ext(name)
		if len([]rune(ext)) > 10 {
			ext = ""
		}
		name = string(r[:120-len([]rune(ext))]) + ext
	}
	if name == "" {
		name = "file"
	}
	return name
}

func withExt(name, ext string) string {
	if strings.EqualFold(path.Ext(name), ext) {
		return name
	}
	return SanitizeFilename(name + ext)
}
