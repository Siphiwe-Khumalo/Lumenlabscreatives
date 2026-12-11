// Waves: home (hero, vibes), Reads from Pingo, an article, and a Wave page with its cover.
// node tools/e2e/waves_shots.cjs outDir
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("await page.getByText('Connected').waitFor({ timeout: T });", "await page.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });")
  .replace("name: 'Alice Tester'", "name: 'Siphiwe Khumalo'");
eval(helpers + `
(async () => {
  const browser = await chromium.launch();
  const a = await newUser(browser, 'light');
  let ok = true;
  const shot = async (n) => { await a.mouse.move(2, 2); await a.waitForTimeout(1200); await a.screenshot({ path: OUT + '/w-' + n + '.png' }); };
  try {
    await register(a, alice);
    step('Waves home');
    await a.getByRole('button', { name: 'Waves' }).click();
    await waitForSnapshot(a, /Find your Wave/);
    await shot('1-home');
    step('Reads from Pingo');
    await a.mouse.move(210, 500); await a.mouse.wheel(0, 520); await a.waitForTimeout(800);
    await shot('2-reads');
    await a.getByRole('button', { name: 'Topic Science' }).click();
    await a.waitForTimeout(600);
    await a.getByRole('button', { name: /^Article: Why Table Mountain/ }).click();
    await waitForSnapshot(a, /Cape Doctor/);
    await shot('3-article');
    await a.mouse.move(210, 500); await a.mouse.wheel(0, 900); await a.waitForTimeout(700);
    await shot('4-article-end');
    await a.getByRole('button', { name: 'Back' }).first().click();
    step('Start a Wave');
    await a.getByRole('button', { name: 'Start a Wave' }).first().click();
    await type(a, 'Name', 'Soweto Braai Crew');
    await type(a, 'Handle', 'braaicrew' + suffix);
    await a.getByRole('button', { name: 'Create' }).click();
    await a.waitForTimeout(1800);
    await shot('5-wave');
  } catch (e) {
    ok = false; console.log('FAIL', e.message);
    await a.screenshot({ path: OUT + '/w-fail.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
