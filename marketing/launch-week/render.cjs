// Renders the welcome post graphics: node render.cjs  (needs Playwright's Chromium)
const { chromium } = require('playwright');
const path = require('path');
(async () => {
  const b = await chromium.launch();
  for (const [f, w, h, out] of [['welcome-banner.html', 1200, 700, 'welcome-banner.jpg'], ['welcome-social.html', 1080, 1350, 'welcome-social.png']]) {
    const p = await b.newPage({ viewport: { width: w, height: h } });
    await p.goto('file://' + path.join(__dirname, f));
    await p.waitForTimeout(800);
    await p.screenshot({ path: path.join(__dirname, out), type: out.endsWith('jpg') ? 'jpeg' : 'png', quality: out.endsWith('jpg') ? 88 : undefined });
  }
  await b.close();
})();
