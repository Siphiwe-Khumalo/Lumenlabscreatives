package media

import (
	"bytes"
	"encoding/binary"
)

// Lossless metadata stripping (ADR-024, OD-22).
//
// These functions remove location, camera/device and free-text metadata WITHOUT decoding
// or re-encoding the image: the compressed pixel data is copied byte for byte, so the
// picture is exactly the original. Colour information (ICC profiles, gamma, HDR colour
// chunks) is kept because removing it would change how the image looks.

// StripJPEG removes EXIF (incl. GPS), XMP, IPTC, comments and vendor APP segments from a
// JPEG, keeping JFIF, ICC profile and Adobe segments. If the image had a non-default EXIF
// orientation, a minimal EXIF block containing only the orientation is written back so the
// picture still displays upright. Data after the end-of-image marker (for example secondary
// "multi-picture" images) is dropped.
func StripJPEG(b []byte) ([]byte, error) {
	if len(b) < 4 || b[0] != 0xFF || b[1] != 0xD8 {
		return nil, ErrCorrupt
	}
	orientation := exifOrientation(b)
	out := bytes.NewBuffer(make([]byte, 0, len(b)))
	out.Write(b[:2]) // SOI
	wroteExif := false
	writeExif := func() {
		if !wroteExif && orientation > 1 {
			out.Write(minimalExif(orientation))
		}
		wroteExif = true
	}
	i := 2
	for {
		if i+4 > len(b) || b[i] != 0xFF {
			return nil, ErrCorrupt
		}
		marker := b[i+1]
		if marker == 0xFF { // fill byte
			i++
			continue
		}
		if marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) {
			return nil, ErrCorrupt // unexpected standalone marker before scan data
		}
		if marker == 0xD9 {
			return nil, ErrCorrupt // EOI before any scan
		}
		l := int(b[i+2])<<8 | int(b[i+3])
		if l < 2 || i+2+l > len(b) {
			return nil, ErrCorrupt
		}
		seg := b[i : i+2+l]
		payload := b[i+4 : i+2+l]
		switch {
		case marker == 0xE0: // APP0 JFIF/JFXX
			out.Write(seg)
		case marker == 0xE2 && bytes.HasPrefix(payload, []byte("ICC_PROFILE\x00")):
			writeExif()
			out.Write(seg)
		case marker == 0xEE && bytes.HasPrefix(payload, []byte("Adobe")):
			writeExif()
			out.Write(seg)
		case marker >= 0xE1 && marker <= 0xEF, marker == 0xFE: // other APPn, COM: dropped
		case marker == 0xDA: // SOS: copy the scan(s) through EOI, dropping metadata between scans
			writeExif()
			if err := copyScans(b, i, out); err != nil {
				return nil, err
			}
			return out.Bytes(), nil
		default: // DQT, DHT, SOFn, DRI, ...
			writeExif()
			out.Write(seg)
		}
		i += 2 + l
	}
}

// copyScans copies from the first SOS up to and including EOI. Markers between progressive
// scans (DHT, SOS, DRI) are kept; APPn/COM segments there are dropped.
func copyScans(b []byte, i int, out *bytes.Buffer) error {
	for i+1 < len(b) {
		if b[i] != 0xFF {
			return ErrCorrupt
		}
		marker := b[i+1]
		if marker == 0xD9 {
			out.Write(b[i : i+2])
			return nil
		}
		if i+4 > len(b) {
			return ErrCorrupt
		}
		l := int(b[i+2])<<8 | int(b[i+3])
		if l < 2 || i+2+l > len(b) {
			return ErrCorrupt
		}
		if !((marker >= 0xE0 && marker <= 0xEF) || marker == 0xFE) {
			out.Write(b[i : i+2+l])
		}
		i += 2 + l
		if marker != 0xDA {
			continue
		}
		// Entropy-coded data: runs until a marker other than stuffing (FF00) or RSTn.
		start := i
		for i < len(b) {
			if b[i] == 0xFF && i+1 < len(b) {
				n := b[i+1]
				if n == 0x00 || (n >= 0xD0 && n <= 0xD7) {
					i += 2
					continue
				}
				if n == 0xFF {
					i++
					continue
				}
				break
			}
			i++
		}
		if i >= len(b) {
			return ErrCorrupt // truncated: no EOI
		}
		out.Write(b[start:i])
	}
	return ErrCorrupt
}

// minimalExif builds an APP1 segment holding only the orientation tag (big-endian TIFF).
func minimalExif(o int) []byte {
	tiff := []byte{'M', 'M', 0, 42, 0, 0, 0, 8, // header, IFD0 at offset 8
		0, 1, // 1 entry
		0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, byte(o), 0, 0, // Orientation SHORT = o
		0, 0, 0, 0} // no next IFD
	payload := append([]byte("Exif\x00\x00"), tiff...)
	seg := []byte{0xFF, 0xE1, 0, 0}
	binary.BigEndian.PutUint16(seg[2:], uint16(len(payload)+2))
	return append(seg, payload...)
}

var pngSig = []byte{0x89, 'P', 'N', 'G', '\r', '\n', 0x1A, '\n'}

// pngKeep lists chunks needed to reproduce the image exactly (pixels, palette,
// transparency, colour management, animation, HDR). Everything else — eXIf, tEXt, zTXt,
// iTXt, tIME and private chunks — is dropped.
var pngKeep = map[string]bool{
	"IHDR": true, "PLTE": true, "IDAT": true, "IEND": true, "tRNS": true, "cHRM": true, "gAMA": true,
	"iCCP": true, "sBIT": true, "sRGB": true, "pHYs": true, "acTL": true, "fcTL": true, "fdAT": true,
	"cICP": true, "mDCv": true, "cLLi": true, "bKGD": true,
}

// StripPNG removes metadata chunks from a PNG, copying kept chunks (with their CRCs) verbatim.
func StripPNG(b []byte) ([]byte, error) {
	if !bytes.HasPrefix(b, pngSig) {
		return nil, ErrCorrupt
	}
	out := bytes.NewBuffer(make([]byte, 0, len(b)))
	out.Write(pngSig)
	for i := len(pngSig); ; {
		if i+12 > len(b) {
			return nil, ErrCorrupt
		}
		n := int(binary.BigEndian.Uint32(b[i:]))
		if n < 0 || i+12+n > len(b) {
			return nil, ErrCorrupt
		}
		typ := string(b[i+4 : i+8])
		if pngKeep[typ] {
			out.Write(b[i : i+12+n])
		}
		i += 12 + n
		if typ == "IEND" {
			return out.Bytes(), nil
		}
	}
}

// StripWebP removes EXIF and XMP chunks from a WebP container and clears the matching
// VP8X feature flags. Image data chunks are copied verbatim.
func StripWebP(b []byte) ([]byte, error) {
	if len(b) < 12 || string(b[:4]) != "RIFF" || string(b[8:12]) != "WEBP" {
		return nil, ErrCorrupt
	}
	riffEnd := 8 + int(binary.LittleEndian.Uint32(b[4:8]))
	if riffEnd > len(b) || riffEnd < 12 {
		return nil, ErrCorrupt
	}
	out := bytes.NewBuffer(make([]byte, 0, len(b)))
	out.Write([]byte("RIFF\x00\x00\x00\x00WEBP"))
	for i := 12; i < riffEnd; {
		if i+8 > riffEnd {
			return nil, ErrCorrupt
		}
		fourcc := string(b[i : i+4])
		n := int(binary.LittleEndian.Uint32(b[i+4:]))
		padded := n + n&1
		if n < 0 || i+8+n > riffEnd {
			return nil, ErrCorrupt
		}
		end := min(i+8+padded, riffEnd)
		chunk := b[i:end]
		switch fourcc {
		case "EXIF", "XMP ":
		case "VP8X":
			c := append([]byte(nil), chunk...)
			if len(c) > 8 {
				c[8] &^= 0x08 | 0x04 // EXIF and XMP flags
			}
			out.Write(c)
		default:
			out.Write(chunk)
		}
		i = end
	}
	res := out.Bytes()
	binary.LittleEndian.PutUint32(res[4:8], uint32(len(res)-8))
	return res, nil
}
