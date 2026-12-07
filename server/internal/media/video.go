package media

import (
	"bytes"
	"encoding/binary"
	"io"
)

// Video is a validated video file.
type Video struct {
	Mime, Ext     string
	Codec         string // first video sample entry: avc1, hvc1, hev1, vp09, av01 … ("" for WebM)
	Width, Height int    // as displayed (rotation applied); 0 if unknown (WebM)
	DurationMs    int    // 0 if unknown (WebM)
	Rotation      int    // 0, 90, 180, 270
	// MetadataBoxes is how many metadata boxes were neutralised (udta, meta, XMP uuid).
	MetadataBoxes int
}

// ReadWriterAt is satisfied by *os.File.
type ReadWriterAt interface {
	io.ReaderAt
	io.WriterAt
}

// box is an ISO-BMFF box header position.
type box struct {
	typ        string
	start, end int64 // whole box
	body       int64 // first byte after the header
}

func readBox(r io.ReaderAt, at, limit int64) (box, error) {
	var h [16]byte
	if at+8 > limit {
		return box{}, ErrCorrupt
	}
	if _, err := r.ReadAt(h[:8], at); err != nil {
		return box{}, ErrCorrupt
	}
	size := int64(binary.BigEndian.Uint32(h[:4]))
	b := box{typ: string(h[4:8]), start: at, body: at + 8}
	switch size {
	case 0:
		size = limit - at
	case 1:
		if at+16 > limit {
			return box{}, ErrCorrupt
		}
		if _, err := r.ReadAt(h[8:16], at+8); err != nil {
			return box{}, ErrCorrupt
		}
		size = int64(binary.BigEndian.Uint64(h[8:16]))
		b.body = at + 16
	}
	if size < b.body-at || at+size > limit {
		return box{}, ErrCorrupt
	}
	b.end = at + size
	return b, nil
}

func children(r io.ReaderAt, parent box, skip int64) ([]box, error) {
	var out []box
	for at := parent.body + skip; at < parent.end; {
		b, err := readBox(r, at, parent.end)
		if err != nil {
			return nil, err
		}
		out = append(out, b)
		at = b.end
		if len(out) > 10_000 {
			return nil, ErrCorrupt
		}
	}
	return out, nil
}

// xmpUUID is the uuid box type used for XMP metadata in MP4.
var xmpUUID = []byte{0xBE, 0x7A, 0xCF, 0xCB, 0x97, 0xA9, 0x42, 0xE8, 0x9C, 0x71, 0x99, 0x94, 0x91, 0xE3, 0xAF, 0xAC}

// CheckVideo validates an MP4/MOV (ISO-BMFF) or WebM file of the given size and, for MP4/MOV,
// neutralises metadata in place (OD-22): user-data (`udta`), `meta` and XMP `uuid` boxes in the
// file, the movie and every track are renamed to `free`, which players skip. This removes
// location (©xyz, ISO6709 keys), device make/model and software tags without changing a
// single byte of audio or video data or any offsets. WebM is validated by signature only.
func CheckVideo(f ReadWriterAt, size int64) (*Video, error) {
	var head [64]byte
	n, _ := f.ReadAt(head[:], 0)
	if n < 16 {
		return nil, ErrCorrupt
	}
	if bytes.HasPrefix(head[:], []byte{0x1A, 0x45, 0xDF, 0xA3}) {
		if !bytes.Contains(head[:n], []byte("webm")) {
			return nil, ErrUnsupported
		}
		return &Video{Mime: "video/webm", Ext: ".webm"}, nil
	}
	if string(head[4:8]) != "ftyp" {
		return nil, ErrUnsupported
	}
	v := &Video{Mime: "video/mp4", Ext: ".mp4"}
	if string(head[8:12]) == "qt  " {
		v.Mime, v.Ext = "video/quicktime", ".mov"
	}
	file := box{start: 0, body: 0, end: size}
	top, err := children(f, file, 0)
	if err != nil {
		return nil, err
	}
	var moov *box
	hasData := false
	for i := range top {
		switch top[i].typ {
		case "moov":
			moov = &top[i]
		case "mdat":
			hasData = true
		case "udta", "meta":
			if err := neutralise(f, top[i]); err != nil {
				return nil, err
			}
			v.MetadataBoxes++
		case "uuid":
			if isXMP(f, top[i]) {
				if err := neutralise(f, top[i]); err != nil {
					return nil, err
				}
				v.MetadataBoxes++
			}
		}
	}
	if moov == nil || !hasData {
		return nil, ErrCorrupt
	}
	kids, err := children(f, *moov, 0)
	if err != nil {
		return nil, err
	}
	timescale, duration := int64(0), int64(0)
	foundVideo := false
	for _, k := range kids {
		switch k.typ {
		case "mvhd":
			timescale, duration = readMvhd(f, k)
		case "udta", "meta":
			if err := neutralise(f, k); err != nil {
				return nil, err
			}
			v.MetadataBoxes++
		case "uuid":
			if isXMP(f, k) {
				if err := neutralise(f, k); err != nil {
					return nil, err
				}
				v.MetadataBoxes++
			}
		case "trak":
			tk, err := children(f, k, 0)
			if err != nil {
				return nil, err
			}
			var w, h, rot int
			isVideo := false
			codec := ""
			for _, c := range tk {
				switch c.typ {
				case "tkhd":
					w, h, rot = readTkhd(f, c)
				case "udta", "meta":
					if err := neutralise(f, c); err != nil {
						return nil, err
					}
					v.MetadataBoxes++
				case "mdia":
					isVideo, codec = readMdia(f, c)
				}
			}
			if isVideo && !foundVideo {
				foundVideo = true
				v.Codec, v.Rotation = codec, rot
				if rot == 90 || rot == 270 {
					w, h = h, w
				}
				v.Width, v.Height = w, h
			}
		}
	}
	if !foundVideo {
		return nil, ErrUnsupported // audio-only MP4 is not a video
	}
	if timescale > 0 && duration > 0 {
		v.DurationMs = int(duration * 1000 / timescale)
	}
	return v, nil
}

func neutralise(f io.WriterAt, b box) error {
	_, err := f.WriteAt([]byte("free"), b.start+4)
	return err
}

func isXMP(r io.ReaderAt, b box) bool {
	var id [16]byte
	if b.body+16 > b.end {
		return false
	}
	_, err := r.ReadAt(id[:], b.body)
	return err == nil && bytes.Equal(id[:], xmpUUID)
}

func readMvhd(r io.ReaderAt, b box) (timescale, duration int64) {
	var buf [32]byte
	n, _ := r.ReadAt(buf[:], b.body)
	if n < 20 {
		return 0, 0
	}
	if buf[0] == 1 && n >= 32 {
		return int64(binary.BigEndian.Uint32(buf[20:24])), int64(binary.BigEndian.Uint64(buf[24:32]))
	}
	return int64(binary.BigEndian.Uint32(buf[12:16])), int64(binary.BigEndian.Uint32(buf[16:20]))
}

func readTkhd(r io.ReaderAt, b box) (w, h, rotation int) {
	var buf [96]byte
	n, _ := r.ReadAt(buf[:], b.body)
	off := 40 // version 0: flags(4) created(4) modified(4) id(4) reserved(4) duration(4) reserved(8) layer..(8)
	if n > 0 && buf[0] == 1 {
		off = 52
	}
	if n < off+44 {
		return 0, 0, 0
	}
	m := buf[off : off+36]
	a := int32(binary.BigEndian.Uint32(m[0:4]))
	bb := int32(binary.BigEndian.Uint32(m[4:8]))
	c := int32(binary.BigEndian.Uint32(m[12:16]))
	d := int32(binary.BigEndian.Uint32(m[16:20]))
	const one = 0x10000
	switch {
	case a == 0 && bb == one && c == -one && d == 0:
		rotation = 90
	case a == -one && d == -one:
		rotation = 180
	case a == 0 && bb == -one && c == one && d == 0:
		rotation = 270
	}
	w = int(binary.BigEndian.Uint32(buf[off+36:off+40]) >> 16)
	h = int(binary.BigEndian.Uint32(buf[off+40:off+44]) >> 16)
	return w, h, rotation
}

// readMdia reports whether the track is video and its codec (first stsd entry).
func readMdia(r io.ReaderAt, mdia box) (bool, string) {
	kids, err := children(r, mdia, 0)
	if err != nil {
		return false, ""
	}
	isVideo := false
	codec := ""
	for _, k := range kids {
		switch k.typ {
		case "hdlr":
			var buf [12]byte
			if n, _ := r.ReadAt(buf[:], k.body); n == 12 && string(buf[8:12]) == "vide" {
				isVideo = true
			}
		case "minf":
			codec = findCodec(r, k)
		}
	}
	return isVideo, codec
}

func findCodec(r io.ReaderAt, minf box) string {
	kids, err := children(r, minf, 0)
	if err != nil {
		return ""
	}
	for _, k := range kids {
		if k.typ != "stbl" {
			continue
		}
		st, err := children(r, k, 0)
		if err != nil {
			return ""
		}
		for _, s := range st {
			if s.typ == "stsd" {
				var buf [16]byte // version/flags(4) count(4) entry size(4) type(4)
				if n, _ := r.ReadAt(buf[:], s.body); n == 16 {
					return string(buf[12:16])
				}
			}
		}
	}
	return ""
}
