// Injected into a rendered poster page. Builds a deterministic timeline: window.seek(t) sets every frame.
(() => {
  const SEL = ['.lock', '.kick', 'h1', '.chat', '.chat .top', '.chat .body > *', '.li', '.poll .ph2', '.opt', '.nt',
    '.cell', '.tr', '.phone', '.chip', '.big', '.sub', '.safe > div[style*="gap:22px"] > div', '.sign', '.stamp',
    '.safe > img', '.safe > div[style*="gap:26px"]', '.safe > div[style*="background:#fff"]'].join(',');
  const STEP = { chat: .35, lock: .15, kick: .2, H1: .6, top: .3, b: .8, sep: .35, li: .5, ph2: .15, opt: .35, nt: .75, cell: .35,
    tr: .45, phone: .55, chip: .25, big: .9, sub: .45, sign: .05, stamp: .1 };
  const els = [...document.querySelectorAll(SEL)];
  const items = []; let cur = .25;
  for (const el of els) {
    const k = (el.style.gap === '26px') ? 'li' : el.tagName === 'H1' ? 'H1' : [...el.classList].find(c => STEP[c] !== undefined) || 'x';
    let kind = 'up';
    if (['b', 'sep', 'cell', 'chip', 'big', 'opt'].includes(k)) kind = 'pop';
    if (['li', 'tr', 'stamp'].includes(k)) kind = 'left';
    if (k === 'nt') kind = 'drop';
    if (k === 'phone') kind = 'rise';
    if (['lock', 'sign', 'top'].includes(k)) kind = 'fade';
    if (k === 'chat') { kind = 'rise'; }
    if (el.closest('.chat .body') && el.classList.contains('voice')) kind = 'pop';
    const num = k === 'big' && /^\d+$/.test(el.textContent.trim()) ? +el.textContent.trim() : null;
    items.push({ el, base: parseFloat(getComputedStyle(el).opacity) || 1, start: cur, dur: kind === 'rise' ? .9 : .55, kind, num });
    cur += STEP[k] ?? .3;
  }
  const ease = x => 1 - Math.pow(1 - Math.min(1, Math.max(0, x)), 3);
  const back = x => { x = Math.min(1, Math.max(0, x)); const c = 1.6; return 1 + (c + 1) * Math.pow(x - 1, 3) + c * Math.pow(x - 1, 2); };
  // countdown poster: 23:59:55 -> 00:00:00, then 2027
  const digits = [...document.querySelectorAll('span[style*="inline-grid"]')];
  const yearEl = digits.length === 6 ? document.querySelector('.big') : null;
  if (yearEl) { const it = items.find(i => i.el === yearEl); if (it) { it.start = Math.max(it.start, 5.2); it.num = null; } }
  const photo = document.querySelector('.ph');
  window.TOTAL = Math.min(13, Math.max(7, (yearEl ? 6.2 : cur) + 3.2));
  window.seek = t => {
    for (const it of items) {
      const p = (t - it.start) / it.dur, e = ease(p), o = Math.min(1, Math.max(0, p * 1.6));
      const s = it.el.style;
      s.opacity = o * it.base;
      if (it.kind === 'up') s.transform = `translateY(${(1 - e) * 46}px)`;
      if (it.kind === 'rise') s.transform = `translateY(${(1 - e) * 260}px)`;
      if (it.kind === 'drop') s.transform = `translateY(${(1 - e) * -60}px) scale(${.96 + .04 * e})`;
      if (it.kind === 'left') s.transform = `translateX(${(1 - e) * -70}px)`;
      if (it.kind === 'pop') { s.transform = `scale(${.82 + .18 * back(p)})`; s.transformOrigin = it.el.classList.contains('me') ? 'right bottom' : 'left bottom'; }
      if (it.kind === 'pop' && it.el.classList.contains('big')) s.transformOrigin = 'left center';
      if (it.num !== null) it.el.textContent = Math.round(it.num * ease((t - it.start) / 1.1));
    }
    if (photo) photo.style.transform = `scale(${1.12 - .12 * (t / window.TOTAL)})`;
    if (yearEl) {
      const secs = t < 5.0 ? Math.min(59, 55 + Math.floor(Math.max(0, t - 1) )) : null;
      const txt = secs === null ? '000000' : '2359' + secs;
      digits.forEach((d, i) => d.textContent = txt[i]);
      if (yearEl.style.opacity > 0) yearEl.style.transformOrigin = 'center';
    }
  };
  window.EVENTS = items.filter(i => i.el.matches('.chat .body > .b, .nt')).map(i => +i.start.toFixed(3));
  window.seek(0);
})();
