// Renders poster.html to pingo-coming-soon.png (1080×1920, WhatsApp Status). Usage: node render.cjs
const { chromium } = require('playwright');
const path = require('path');
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1080, height: 1920 }, deviceScaleFactor: 1 });
  await p.goto('file://' + path.join(__dirname, 'poster.html'));
  await p.waitForTimeout(500);
  await p.screenshot({ path: path.join(__dirname, 'pingo-coming-soon.png') });
  await b.close();
})();
