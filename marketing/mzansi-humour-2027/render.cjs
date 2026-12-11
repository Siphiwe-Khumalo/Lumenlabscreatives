// Exports every poster: poster.png (1080×1350, 4:5) and poster-status.png (1080×1920, 9:16).
// The HTML files are the editable sources. Run: NODE_PATH=$(npm root -g) node render.cjs [name-filter]
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

(async () => {
  const filter = process.argv[2] || '';
  const posters = [];
  for (const c of fs.readdirSync(__dirname).filter((d) => d.startsWith('campaign-'))) {
    for (const p of fs.readdirSync(path.join(__dirname, c)).sort()) {
      const f = path.join(__dirname, c, p, 'poster.html');
      if (fs.existsSync(f) && p.includes(filter)) posters.push(f);
    }
  }
  const browser = await chromium.launch();
  for (const src of posters) {
    for (const [w, h, name, story] of [[1080, 1350, 'poster.png', false], [1080, 1920, 'poster-status.png', true]]) {
      const page = await browser.newPage({ viewport: { width: w, height: h } });
      await page.goto('file://' + src);
      await page.evaluate((s) => { if (s) document.documentElement.classList.add('story'); }, story);
      await page.evaluate(() => document.fonts.ready);
      await page.waitForTimeout(400);
      await page.screenshot({ path: path.join(path.dirname(src), name) });
      await page.close();
    }
    console.log('rendered', path.basename(path.dirname(src)));
  }
  await browser.close();
})();
