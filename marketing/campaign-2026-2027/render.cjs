// Exports every poster as PNG: poster.png (1080×1350, 4:5) and poster-status.png (1080×1920, 9:16).
// The HTML files are the editable sources. Run: NODE_PATH=$(npm root -g) node render.cjs [poster-folder…]
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

(async () => {
  const only = process.argv.slice(2);
  const dirs = fs.readdirSync(__dirname).filter((d) => d.startsWith('poster-') && (!only.length || only.includes(d))).sort();
  const browser = await chromium.launch();
  for (const d of dirs) {
    const src = path.join(__dirname, d, 'poster.html');
    if (!fs.existsSync(src)) continue;
    for (const [w, h, name, story] of [[1080, 1350, 'poster.png', false], [1080, 1920, 'poster-status.png', true]]) {
      const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
      await page.goto('file://' + src + (story ? '#story' : ''));
      await page.evaluate((s) => { if (s) document.documentElement.classList.add('story'); }, story);
      await page.evaluate(() => document.fonts.ready);
      await page.waitForTimeout(500);
      await page.screenshot({ path: path.join(__dirname, d, name) });
      await page.close();
    }
    console.log('rendered', d);
  }
  await browser.close();
})();
