// Renders the festive graphics: NODE_PATH=$(npm root -g) node render.cjs
const { chromium } = require('playwright');
const path = require('path');
(async () => {
  const b = await chromium.launch();
  for (const [f, w, h] of [['christmas-banner', 1200, 700], ['christmas-status', 1080, 1920], ['newyear-banner', 1200, 700], ['newyear-status', 1080, 1920]]) {
    const p = await b.newPage({ viewport: { width: w, height: h } });
    await p.goto('file://' + path.join(__dirname, f + '.html'));
    await p.waitForTimeout(800);
    await p.screenshot({ path: path.join(__dirname, f + '.jpg'), type: 'jpeg', quality: 90 });
  }
  await b.close();
})();
