// NODE_PATH=$(npm root -g) node render.cjs → safety-tips.png (1080×1350), safety-tips-status.png (1080×1920), banner.jpg (1200×700)
const { chromium } = require('playwright');
const path = require('path');
(async () => {
  const b = await chromium.launch();
  for (const [f, w, h, out, story] of [['poster.html', 1080, 1350, 'safety-tips.png', false], ['poster.html', 1080, 1920, 'safety-tips-status.png', true], ['banner.html', 1200, 700, 'banner.jpg', false]]) {
    const p = await b.newPage({ viewport: { width: w, height: h } });
    await p.goto('file://' + path.join(__dirname, f));
    await p.evaluate((s) => { if (s) document.documentElement.classList.add('story'); }, story);
    await p.evaluate(() => document.fonts.ready);
    await p.waitForTimeout(400);
    await p.screenshot({ path: path.join(__dirname, out), type: out.endsWith('jpg') ? 'jpeg' : 'png', quality: out.endsWith('jpg') ? 90 : undefined });
  }
  await b.close();
})();
