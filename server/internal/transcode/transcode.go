// Package transcode runs FFmpeg (an optional, free, server-side dependency) to make video
// posters and a low-bandwidth H.264 rendition (ADR-024). The app works without it: videos are
// then served as uploaded, without a poster or low rendition.
//
// FFmpeg parses untrusted input, so every run has a timeout, reads only the local staged
// file, is limited to the formats Pingo accepts, and never runs on a request's critical path
// for longer than the poster step.
package transcode

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os/exec"
	"strings"
	"time"
)

// FFmpeg wraps an ffmpeg binary. A nil *FFmpeg means "not available".
type FFmpeg struct {
	path string
	sem  chan struct{} // limits concurrent renditions
}

// New resolves the ffmpeg binary: "off" disables it, "" or "auto" looks it up on PATH.
func New(setting string) *FFmpeg {
	switch setting {
	case "off":
		return nil
	case "", "auto":
		p, err := exec.LookPath("ffmpeg")
		if err != nil {
			return nil
		}
		setting = p
	}
	return &FFmpeg{path: setting, sem: make(chan struct{}, 1)}
}

// Available reports whether FFmpeg can be used.
func (f *FFmpeg) Available() bool { return f != nil }

var safeInput = []string{"-protocol_whitelist", "file", "-f"} // followed by the demuxer

func demuxer(mime string) string {
	if mime == "video/webm" {
		return "matroska,webm"
	}
	return "mov,mp4,m4a,3gp,3g2,mj2"
}

func (f *FFmpeg) run(ctx context.Context, timeout time.Duration, args ...string) ([]byte, error) {
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, f.path, append([]string{"-hide_banner", "-nostdin", "-v", "error"}, args...)...)
	var out, errb bytes.Buffer
	cmd.Stdout, cmd.Stderr = &out, &errb
	if err := cmd.Run(); err != nil {
		if errors.Is(ctx.Err(), context.DeadlineExceeded) {
			return nil, fmt.Errorf("ffmpeg timed out")
		}
		// stderr may name the file but never contains user content; keep it short.
		msg := strings.TrimSpace(errb.String())
		if len(msg) > 200 {
			msg = msg[:200]
		}
		return nil, fmt.Errorf("ffmpeg: %v: %s", err, msg)
	}
	return out.Bytes(), nil
}

// Poster returns an upright JPEG frame (≤ 960 px long edge) from near the start of the video.
func (f *FFmpeg) Poster(ctx context.Context, inPath, mime string) ([]byte, error) {
	args := append(append([]string{}, safeInput...), demuxer(mime), "-ss", "0.2", "-i", inPath,
		"-frames:v", "1", "-vf", "scale='if(gt(iw,ih),min(960,iw),-2)':'if(gt(iw,ih),-2,min(960,ih))'",
		"-q:v", "3", "-f", "image2", "-c:v", "mjpeg", "pipe:1")
	out, err := f.run(ctx, 30*time.Second, args...)
	if err == nil && len(out) == 0 {
		// Very short clips: seek past the end yields nothing; take the first frame.
		args[len(safeInput)+2] = "0"
		out, err = f.run(ctx, 30*time.Second, args...)
	}
	if err == nil && len(out) == 0 {
		err = errors.New("ffmpeg produced no poster")
	}
	return out, err
}

// LowRendition writes a ≤ 480p H.264/AAC MP4 (fast-start) for slow networks and for clients
// that cannot play the original codec (e.g. HEVC or WebM on some platforms).
func (f *FFmpeg) LowRendition(ctx context.Context, inPath, mime, outPath string) error {
	f.sem <- struct{}{}
	defer func() { <-f.sem }()
	args := append(append([]string{}, safeInput...), demuxer(mime), "-i", inPath,
		"-map", "0:v:0", "-map", "0:a:0?",
		"-vf", "scale='if(gt(iw,ih),-2,min(480,iw))':'if(gt(iw,ih),min(480,ih),-2)'",
		"-c:v", "libx264", "-preset", "veryfast", "-crf", "26", "-maxrate", "1200k", "-bufsize", "2400k", "-pix_fmt", "yuv420p",
		"-c:a", "aac", "-b:a", "96k", "-movflags", "+faststart", "-map_metadata", "-1", "-y", "-f", "mp4", outPath)
	_, err := f.run(ctx, 15*time.Minute, args...)
	return err
}

// ClipOptions selects a segment and its audio level.
type ClipOptions struct {
	StartMs, DurationMs int
	Volume              float64 // 0 mutes; 1 keeps the original level
}

func secs(ms int) string { return fmt.Sprintf("%.3f", float64(ms)/1000) }

// HasAudio reports whether the file has at least one audio stream.
func (f *FFmpeg) HasAudio(ctx context.Context, inPath, mime string) bool {
	args := append(append([]string{}, safeInput...), demuxer(mime), "-i", inPath, "-map", "0:a:0", "-t", "0.05", "-f", "null", "-")
	_, err := f.run(ctx, 30*time.Second, args...)
	return err == nil
}

// Clip writes a ≤ 512 px H.264/AAC MP4 of the segment (video sticker). Audio is kept, with
// the volume applied, unless the source has none or Volume is 0; the result reports which.
func (f *FFmpeg) Clip(ctx context.Context, inPath, mime, outPath string, o ClipOptions) (bool, error) {
	f.sem <- struct{}{}
	defer func() { <-f.sem }()
	withAudio := o.Volume > 0 && f.HasAudio(ctx, inPath, mime)
	args := append(append([]string{}, safeInput...), demuxer(mime), "-ss", secs(o.StartMs), "-t", secs(o.DurationMs), "-i", inPath,
		"-map", "0:v:0")
	if withAudio {
		args = append(args, "-map", "0:a:0", "-af", fmt.Sprintf("volume=%.2f", o.Volume), "-c:a", "aac", "-b:a", "96k")
	} else {
		args = append(args, "-an")
	}
	args = append(args,
		"-vf", "scale='if(gt(iw,ih),min(512,iw),-2)':'if(gt(iw,ih),-2,min(512,ih))',fps=30",
		"-c:v", "libx264", "-preset", "veryfast", "-crf", "27", "-pix_fmt", "yuv420p",
		"-movflags", "+faststart", "-map_metadata", "-1", "-y", "-f", "mp4", outPath)
	_, err := f.run(ctx, 2*time.Minute, args...)
	return withAudio, err
}

// GIF writes an animated GIF (≤ 360 px, 12 fps, optimised palette) of the segment. GIFs carry no sound.
func (f *FFmpeg) GIF(ctx context.Context, inPath, mime, outPath string, o ClipOptions) error {
	f.sem <- struct{}{}
	defer func() { <-f.sem }()
	args := append(append([]string{}, safeInput...), demuxer(mime), "-ss", secs(o.StartMs), "-t", secs(o.DurationMs), "-i", inPath,
		"-map", "0:v:0", "-an",
		"-vf", "fps=12,scale='if(gt(iw,ih),min(360,iw),-2)':'if(gt(iw,ih),-2,min(360,ih))':flags=lanczos,split[a][b];[a]palettegen=max_colors=128[p];[b][p]paletteuse=dither=bayer",
		"-loop", "0", "-map_metadata", "-1", "-y", "-f", "gif", outPath)
	_, err := f.run(ctx, 2*time.Minute, args...)
	return err
}
