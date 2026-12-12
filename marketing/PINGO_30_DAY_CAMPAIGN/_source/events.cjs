// Dump timeline (duration + bubble/notification pop times) for each video, for the audio mix.
const { chromium } = require('playwright'); const fs = require('fs'), path = require('path');
const jobs = JSON.parse(fs.readFileSync(path.join(__dirname, 'jobs.json')));
const vids = fs.readdirSync(path.join(__dirname, '..', 'Videos')).filter(f => f.endsWith('.mp4'));
(async () => {
  const b = await chromium.launch({ args: ['--allow-file-access-from-files'] });
  const pg = await b.newPage({ viewport: { width: 1080, height: 1920 } }); const out = {};
  for (const v of vids) {
    const [d, m, p] = v.split('_'); const slot = p === 'P1' ? 'Post_01_Morning' : 'Post_02_Evening';
    const j = jobs.find(x => x.png.includes(`/${d}_${m}/${slot}.png`));
    await pg.goto('file://' + j.html); await pg.waitForFunction(() => document.body.dataset.ready === '1');
    await pg.addScriptTag({ path: path.join(__dirname, 'motion.js') });
    out[v] = await pg.evaluate(() => ({ total: window.TOTAL, events: window.EVENTS }));
  }
  fs.writeFileSync(path.join(__dirname, 'events.json'), JSON.stringify(out, null, 1)); await b.close();
})();
