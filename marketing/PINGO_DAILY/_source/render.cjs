// Render html/NN.html -> final PNG paths (1080x1920). Usage: node render.cjs [n,n,...]
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const jobs = JSON.parse(fs.readFileSync(path.join(__dirname, 'jobs.json')));
const only = process.argv[2] ? process.argv[2].split(',').map(Number) : null;
(async () => {
  const b = await chromium.launch({ args: ['--allow-file-access-from-files'] });
  const pg = await b.newPage({ viewport: { width: 1080, height: 1920 }, deviceScaleFactor: 1 });
  for (const j of jobs) {
    if (only && !only.includes(j.n)) continue;
    await pg.goto('file://' + j.html);
    await pg.waitForFunction(() => document.body.dataset.ready === '1', null, { timeout: 15000 });
    await pg.waitForTimeout(150);
    fs.mkdirSync(path.dirname(j.png), { recursive: true });
    await pg.screenshot({ path: j.png });
    process.stdout.write(j.n + ' ');
  }
  await b.close();
  console.log('\ndone');
})();
