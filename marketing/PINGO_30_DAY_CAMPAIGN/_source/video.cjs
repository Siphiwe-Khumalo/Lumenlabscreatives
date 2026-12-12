// Silent 1080x1920 30fps MP4s from selected posters. Usage: node video.cjs [n,n,...]
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const fs = require('fs'), path = require('path');
const jobs = JSON.parse(fs.readFileSync(path.join(__dirname, 'jobs.json')));
const PICK = { 1: '5_Minutes_Away', 2: 'Meet_Pingo', 3: 'For_Awareness', 5: 'Scam_Signs', 7: '47_Voice_Notes',
  13: 'Heyyy_Stranger', 17: 'December_vs_January', 21: '23_Said_Im_In', 25: 'Christmas_Eve_Group', 28: 'Christmas_Tier_List',
  30: 'Leftovers', 37: 'NYE_412_Messages', 40: 'Countdown_2027', 53: 'Office_Group_0759', 60: 'Download_Pingo' };
const only = process.argv[2] ? process.argv[2].split(',').map(Number) : Object.keys(PICK).map(Number);
const OUT = path.join(__dirname, '..', 'Videos');
const FPS = 30;
(async () => {
  fs.mkdirSync(OUT, { recursive: true });
  const b = await chromium.launch({ args: ['--allow-file-access-from-files'] });
  const pg = await b.newPage({ viewport: { width: 1080, height: 1920 } });
  for (const n of only) {
    const j = jobs.find(x => x.n === n);
    await pg.goto('file://' + j.html);
    await pg.waitForFunction(() => document.body.dataset.ready === '1');
    await pg.addScriptTag({ path: path.join(__dirname, 'motion.js') });
    const total = await pg.evaluate(() => window.TOTAL);
    const name = path.basename(path.dirname(j.png)) + '_' + path.basename(j.png, '.png').replace('Post_0', 'P') + '_' + PICK[n] + '.mp4';
    const file = path.join(OUT, name);
    const ff = spawn('ffmpeg', ['-y', '-loglevel', 'error', '-f', 'image2pipe', '-framerate', String(FPS), '-i', '-',
      '-c:v', 'libx264', '-preset', 'medium', '-crf', '19', '-pix_fmt', 'yuv420p', '-an', '-movflags', '+faststart', file]);
    const done = new Promise((res, rej) => ff.on('close', c => c ? rej(new Error('ffmpeg ' + c)) : res()));
    const frames = Math.round(total * FPS);
    for (let f = 0; f < frames; f++) {
      await pg.evaluate(t => window.seek(t), f / FPS);
      const buf = await pg.screenshot({ type: 'jpeg', quality: 92 });
      if (!ff.stdin.write(buf)) await new Promise(r => ff.stdin.once('drain', r));
    }
    ff.stdin.end(); await done;
    console.log(n, name, total.toFixed(1) + 's');
  }
  await b.close();
})();
