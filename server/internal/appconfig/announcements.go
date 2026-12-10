package appconfig

import (
	"context"
	"io"
	"net/http"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
)

// Announcement is a post from the official Pingo account, shown to everyone (read-only).
type Announcement struct {
	ID           uuid.UUID `json:"id"`
	Title        string    `json:"title"`
	Body         string    `json:"body"`
	ImageURL     *string   `json:"image_url,omitempty"`
	ButtonLabel  *string   `json:"button_label,omitempty"`
	ButtonAction *string   `json:"button_action,omitempty"`
	CreatedAt    time.Time `json:"created_at"`
}

var uploadedImage = regexp.MustCompile(`^/v1/announcements/images/[0-9a-f-]{36}$`)

// Buttons can open these Pingo screens, or a website.
var announceActions = map[string]bool{
	"open:new_chat": true, "open:new_group": true, "open:pip": true, "open:profile": true, "open:sounds": true,
	"open:status": true, "open:communities": true, "open:studio": true, "open:update": true,
}

type AnnouncementInput struct {
	Title        string `json:"title"`
	Body         string `json:"body"`
	ImageURL     string `json:"image_url"`
	ButtonLabel  string `json:"button_label"`
	ButtonAction string `json:"button_action"`
	Notify       *bool  `json:"notify"` // push "Pingo ✓: <title>" to everyone (default true)
}

func opt(s string) *string {
	if s = strings.TrimSpace(s); s == "" {
		return nil
	}
	return &s
}

func (s *Service) Announcements(ctx context.Context) ([]Announcement, error) {
	rows, err := s.pool.Query(ctx, `SELECT id, title, body, image_url, button_label, button_action, created_at FROM announcements ORDER BY created_at DESC LIMIT 50`)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (Announcement, error) {
		var a Announcement
		return a, r.Scan(&a.ID, &a.Title, &a.Body, &a.ImageURL, &a.ButtonLabel, &a.ButtonAction, &a.CreatedAt)
	})
}

func (s *Service) Announce(ctx context.Context, in AnnouncementInput) (Announcement, error) {
	a := Announcement{ID: uuid.Must(uuid.NewV7()), Title: strings.TrimSpace(in.Title), Body: strings.TrimSpace(in.Body),
		ImageURL: opt(in.ImageURL), ButtonLabel: opt(in.ButtonLabel), ButtonAction: opt(in.ButtonAction), CreatedAt: time.Now().UTC()}
	switch {
	case a.Title == "" || utf8.RuneCountInString(a.Title) > 120:
		return a, apperr.Invalid("invalid_title", "Title: 1–120 characters")
	case utf8.RuneCountInString(a.Body) > 2000:
		return a, apperr.Invalid("invalid_body", "Message: up to 2000 characters")
	case a.ImageURL != nil && !uploadedImage.MatchString(*a.ImageURL) && (!strings.HasPrefix(*a.ImageURL, "https://") || len(*a.ImageURL) > 500):
		return a, apperr.Invalid("invalid_image", "Picture link must start with https://")
	case (a.ButtonLabel == nil) != (a.ButtonAction == nil):
		return a, apperr.Invalid("invalid_button", "A button needs both a label and an action")
	case a.ButtonLabel != nil && utf8.RuneCountInString(*a.ButtonLabel) > 30:
		return a, apperr.Invalid("invalid_button", "Button label: up to 30 characters")
	case a.ButtonAction != nil && !announceActions[*a.ButtonAction] && !(strings.HasPrefix(*a.ButtonAction, "https://") && len(*a.ButtonAction) <= 500):
		return a, apperr.Invalid("invalid_button", "Button action must be a Pingo screen or an https:// link")
	}
	_, err := s.pool.Exec(ctx, `INSERT INTO announcements (id, title, body, image_url, button_label, button_action, created_at) VALUES ($1, $2, $3, $4, $5, $6, $7)`,
		a.ID, a.Title, a.Body, a.ImageURL, a.ButtonLabel, a.ButtonAction, a.CreatedAt)
	return a, err
}

func (s *Service) announcementRoutes(mux *http.ServeMux, j func(fn func(r *http.Request) (int, any, error)) http.HandlerFunc, a auth.Authenticator) {
	// Signed in: mute / unmute the official account's notifications.
	mux.HandleFunc("GET /v1/announcements/mute", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		var muted bool
		if err := s.pool.QueryRow(r.Context(), `SELECT EXISTS (SELECT 1 FROM official_mutes WHERE account_id = $1)`, p.AccountID).Scan(&muted); err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, 200, map[string]any{"muted": muted})
	}))
	mux.HandleFunc("PUT /v1/announcements/mute", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		if _, err := s.pool.Exec(r.Context(), `INSERT INTO official_mutes (account_id) VALUES ($1) ON CONFLICT DO NOTHING`, p.AccountID); err != nil {
			httpx.Error(w, r, err)
			return
		}
		w.WriteHeader(204)
	}))
	mux.HandleFunc("DELETE /v1/announcements/mute", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		if _, err := s.pool.Exec(r.Context(), `DELETE FROM official_mutes WHERE account_id = $1`, p.AccountID); err != nil {
			httpx.Error(w, r, err)
			return
		}
		w.WriteHeader(204)
	}))
	// Pictures: the admin uploads one (raw body), everyone can fetch it.
	mux.HandleFunc("POST /v1/admin/announcements/images", j(func(r *http.Request) (int, any, error) {
		if err := s.admin(r); err != nil {
			return 0, nil, err
		}
		data, err := io.ReadAll(io.LimitReader(r.Body, 3<<20+1))
		if err != nil {
			return 0, nil, err
		}
		if len(data) == 0 || len(data) > 3<<20 {
			return 0, nil, apperr.Invalid("image_too_big", "Pictures can be up to 3 MB")
		}
		ct := http.DetectContentType(data)
		switch ct {
		case "image/jpeg", "image/png", "image/webp", "image/gif":
		default:
			return 0, nil, apperr.Invalid("not_an_image", "Upload a JPG, PNG, WebP or GIF picture")
		}
		id := uuid.Must(uuid.NewV7())
		if _, err := s.pool.Exec(r.Context(), `INSERT INTO announcement_images (id, content_type, data) VALUES ($1, $2, $3)`, id, ct, data); err != nil {
			return 0, nil, err
		}
		return 201, map[string]any{"image_url": "/v1/announcements/images/" + id.String()}, nil
	}))
	mux.HandleFunc("GET /v1/announcements/images/{id}", func(w http.ResponseWriter, r *http.Request) {
		id, err := uuid.Parse(r.PathValue("id"))
		if err != nil {
			http.NotFound(w, r)
			return
		}
		var ct string
		var data []byte
		if err := s.pool.QueryRow(r.Context(), `SELECT content_type, data FROM announcement_images WHERE id = $1`, id).Scan(&ct, &data); err != nil {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", ct)
		w.Header().Set("Cache-Control", "public, max-age=31536000, immutable")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		_, _ = w.Write(data)
	})
	// Everyone (public): the official account's posts.
	mux.HandleFunc("GET /v1/announcements", j(func(r *http.Request) (int, any, error) {
		as, err := s.Announcements(r.Context())
		return 200, map[string]any{"announcements": as}, err
	}))
	mux.HandleFunc("POST /v1/admin/announcements", j(func(r *http.Request) (int, any, error) {
		if err := s.admin(r); err != nil {
			return 0, nil, err
		}
		var in AnnouncementInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		a, err := s.Announce(r.Context(), in)
		if err == nil && (in.Notify == nil || *in.Notify) && s.Broadcast != nil {
			s.Broadcast("Pingo ✓", a.Title, s.mutedSet)
		}
		return 201, a, err
	}))
	mux.HandleFunc("DELETE /v1/admin/announcements/{id}", j(func(r *http.Request) (int, any, error) {
		if err := s.admin(r); err != nil {
			return 0, nil, err
		}
		id, err := uuid.Parse(r.PathValue("id"))
		if err != nil {
			return 0, nil, apperr.NotFound("Not found")
		}
		tag, err := s.pool.Exec(r.Context(), `DELETE FROM announcements WHERE id = $1`, id)
		if err == nil && tag.RowsAffected() == 0 {
			return 0, nil, apperr.NotFound("Not found")
		}
		return 204, nil, err
	}))
	// The operator's page (the admin password is typed in, never embedded).
	mux.HandleFunc("GET /admin/announce", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Robots-Tag", "noindex")
		w.Header().Set("Referrer-Policy", "no-referrer")
		_, _ = w.Write([]byte(announcePage))
	})
}

const announcePage = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Pingo · Official announcements &amp; status</title><meta name="robots" content="noindex">
<style>
:root{color-scheme:light dark;--bg:#f3f5fa;--card:#fff;--fg:#1b1c1e;--muted:#5e6166;--accent:#2f6690;--line:#0000001a}
@media (prefers-color-scheme:dark){:root{--bg:#1c2240;--card:#283055;--fg:#ecedef;--muted:#b8bed6;--accent:#9cc4e4;--line:#ffffff22}}
*{box-sizing:border-box}body{margin:0;font:16px/1.5 system-ui,sans-serif;background:var(--bg);color:var(--fg)}
main{max-width:560px;margin:0 auto;padding:24px 16px 60px}h1{font-size:26px;margin:0 0 4px}p{color:var(--muted);margin:.3em 0 1em}
section{background:var(--card);border-radius:22px;padding:18px;margin:14px 0;border:1px solid var(--line)}
label{display:block;font-weight:600;margin:12px 0 4px}input,textarea,select{width:100%;padding:12px;border-radius:12px;border:1px solid var(--line);background:var(--bg);color:var(--fg);font:inherit}
textarea{min-height:140px}button{margin-top:16px;width:100%;padding:14px;border:0;border-radius:999px;background:var(--accent);color:#fff;font-weight:700;font-size:16px;cursor:pointer}
.alt{background:transparent;color:var(--accent);border:1.5px solid var(--accent)}#msg{margin-top:12px;font-weight:600}.post{border-top:1px solid var(--line);padding:10px 0}.post b{display:block}.del{width:auto;padding:6px 14px;margin:6px 0 0;font-size:13px}
</style></head><body><main>
<h1>Pingo ✓ announcements</h1><p>Posts here appear in the official “Pingo” chat for every user. Keep them useful: new features, tips, safety.</p>
<section><label for="tok">Admin password (PINGO_ADMIN_TOKEN from Render)</label><input id="tok" type="password" autocomplete="off"></section>
<section>
<label for="title">Title</label><input id="title" maxlength="120" placeholder="New: What’s happening boards 🎉">
<label for="body">Message</label><textarea id="body" maxlength="2000" placeholder="Every community now has a What’s happening board…"></textarea>
<label for="file">Picture (optional)</label><input id="file" type="file" accept="image/*">
<input id="img" placeholder="…or paste a picture link (https://…)" style="margin-top:8px">
<label for="bl">Button label (optional)</label><input id="bl" maxlength="30" placeholder="Get started">
<label for="ba">Button opens</label>
<select id="ba"><option value="">No button</option><option value="open:update">Update Pingo</option><option value="open:new_chat">New chat</option><option value="open:new_group">New group</option>
<option value="open:communities">Communities</option><option value="open:status">Status</option><option value="open:pip">Pip (AI)</option><option value="open:profile">Profile</option>
<option value="open:sounds">Calls &amp; sounds settings</option><option value="open:studio">Pingo Studio</option><option value="url">A website (type the link below)</option></select>
<input id="url" placeholder="https://… (only for “A website”)" style="margin-top:8px">
<label style="display:flex;gap:8px;align-items:center;font-weight:500"><input id="notify" type="checkbox" checked style="width:auto"> Send a notification to everyone</label>
<button id="send">Send to everyone</button><div id="msg"></div>
</section>
<section><b>Sent</b><button class="alt" id="load">Show sent announcements</button><div id="list"></div></section>
<h1 style="margin-top:28px">Pingo ✓ status</h1><p>A photo or video (up to 60 seconds) at the front of everyone’s stories for 24 hours. People can react; there are no comments or replies.</p>
<section>
<label for="sfile">Photo or video</label><input id="sfile" type="file" accept="image/*,video/mp4,video/quicktime">
<label for="scap">Caption (optional)</label><textarea id="scap" maxlength="700" style="min-height:80px" placeholder="We’re live! 🇿🇦"></textarea>
<button id="spost">Post status</button><div id="smsg" style="margin-top:12px;font-weight:600"></div>
</section>
<section><b>Live statuses</b><button class="alt" id="sload">Show live statuses</button><div id="slist"></div></section>
</main><script>
const $=id=>document.getElementById(id);$('tok').value=sessionStorage.getItem('pt')||'';
const hdr=()=>{sessionStorage.setItem('pt',$('tok').value.trim());return{'Authorization':'Bearer '+$('tok').value.trim(),'Content-Type':'application/json'}};
$('file').onchange=async()=>{const f=$('file').files[0];if(!f)return;$('msg').textContent='Uploading picture…';
 const h=hdr();delete h['Content-Type'];const r=await fetch('/v1/admin/announcements/images',{method:'POST',headers:h,body:f});
 const j=await r.json().catch(()=>({}));if(r.ok){$('img').value=j.image_url;$('msg').textContent='Picture ready ✓'}else{$('msg').textContent=r.status===404?'Wrong admin password.':(j.detail||'Upload failed')}};
$('send').onclick=async()=>{const ba=$('ba').value==='url'?$('url').value.trim():$('ba').value;
 const body={title:$('title').value,body:$('body').value,image_url:$('img').value,button_label:ba?($('bl').value||'Open'):'',button_action:ba,notify:$('notify').checked};
 if(!confirm('Send this to everyone on Pingo?'))return;
 const r=await fetch('/v1/admin/announcements',{method:'POST',headers:hdr(),body:JSON.stringify(body)});
 const j=await r.json().catch(()=>({}));$('msg').textContent=r.ok?'Sent ✓ Everyone sees it next time they open Pingo.':(r.status===404?'Wrong admin password.':(j.detail||'Could not send ('+r.status+')'));
 if(r.ok){$('title').value='';$('body').value='';load()}};
async function load(){const r=await fetch('/v1/announcements');const j=await r.json();$('list').innerHTML='';
 for(const a of j.announcements){const d=document.createElement('div');d.className='post';const b=document.createElement('b');b.textContent=a.title;
  const t=document.createElement('div');t.textContent=new Date(a.created_at).toLocaleString();const x=document.createElement('button');x.className='alt del';x.textContent='Delete';
  x.onclick=async()=>{if(!confirm('Delete “'+a.title+'” for everyone?'))return;const r=await fetch('/v1/admin/announcements/'+a.id,{method:'DELETE',headers:hdr()});
   if(r.ok)load();else alert(r.status===404?'Wrong admin password.':'Could not delete')};d.append(b,t,x);$('list').append(d)}}
$('load').onclick=load;
let sAtt=null,sKind='';
$('sfile').onchange=async()=>{const f=$('sfile').files[0];sAtt=null;if(!f)return;sKind=f.type.startsWith('video/')?'video':'image';
 if(sKind==='video'){const ms=await new Promise(res=>{const v=document.createElement('video');v.preload='metadata';v.onloadedmetadata=()=>res(v.duration*1000);v.onerror=()=>res(0);v.src=URL.createObjectURL(f)});
  if(ms>60500){$('smsg').textContent='That video is '+Math.round(ms/1000)+' seconds. Status videos can be up to 60 seconds.';$('sfile').value='';return}}
 $('smsg').textContent='Uploading '+(sKind==='video'?'video':'photo')+'… (keep this page open)';const h=hdr();delete h['Content-Type'];
 const r=await fetch('/v1/admin/status/media?kind='+sKind,{method:'POST',headers:h,body:f});const j=await r.json().catch(()=>({}));
 if(r.ok){sAtt=j.id;$('smsg').textContent=(sKind==='video'?'Video':'Photo')+' ready ✓'}else{$('smsg').textContent=r.status===404?'Wrong admin password.':(j.detail||'Upload failed')}};
$('spost').onclick=async()=>{if(!sAtt){$('smsg').textContent='Choose a photo or video first.';return}
 if(!confirm('Post this status for everyone on Pingo?'))return;
 const r=await fetch('/v1/admin/status',{method:'POST',headers:hdr(),body:JSON.stringify({client_id:crypto.randomUUID(),kind:sKind,body:$('scap').value,attachment_id:sAtt})});
 const j=await r.json().catch(()=>({}));$('smsg').textContent=r.ok?'Posted ✓ Everyone sees it in their stories for 24 hours.':(r.status===404?'Wrong admin password.':(j.detail||'Could not post ('+r.status+')'));
 if(r.ok){sAtt=null;$('sfile').value='';$('scap').value='';sload()}};
async function sload(){const r=await fetch('/v1/admin/status',{headers:hdr()});if(!r.ok){$('slist').textContent=r.status===404?'Wrong admin password.':'Could not load';return}
 const j=await r.json();$('slist').innerHTML='';if(!j.statuses.length){$('slist').textContent='No live statuses.';return}
 for(const st of j.statuses){const d=document.createElement('div');d.className='post';const b=document.createElement('b');b.textContent=(st.kind==='video'?'🎬 ':'🖼️ ')+(st.body||'(no caption)');
  const t=document.createElement('div');t.textContent=new Date(st.created_at).toLocaleString()+' · '+(st.view_count||0)+' views';const x=document.createElement('button');x.className='alt del';x.textContent='Delete';
  x.onclick=async()=>{if(!confirm('Delete this status for everyone?'))return;const r=await fetch('/v1/admin/status/'+st.id,{method:'DELETE',headers:hdr()});if(r.ok)sload();else alert(r.status===404?'Wrong admin password.':'Could not delete')};
  d.append(b,t,x);$('slist').append(d)}}
$('sload').onclick=sload;
</script></body></html>`

// mutedSet: accounts that turned off the official account's notifications.
func (s *Service) mutedSet() map[string]bool {
	out := map[string]bool{}
	rows, err := s.pool.Query(context.Background(), `SELECT account_id FROM official_mutes`)
	if err != nil {
		return out
	}
	defer rows.Close()
	for rows.Next() {
		var id uuid.UUID
		if rows.Scan(&id) == nil {
			out[id.String()] = true
		}
	}
	return out
}
