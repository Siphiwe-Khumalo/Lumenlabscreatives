// Browser E2E: the operator posts a photo and a video status as "Pingo ✓" from the admin page;
// a brand-new user (no contacts) sees it first in their stories, with reactions but no comments.
// ADMIN_TOKEN=... PHOTO=… VIDEO=… node tools/e2e/official_status_e2e.cjs [outDir]
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("await page.getByText('Connected').waitFor({ timeout: T });", "await page.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });");
eval(helpers + `
(async () => {
  const browser = await chromium.launch();
  const a = await newUser(browser, 'light');
  let ok = true;
  try {
    await register(a, alice);
    step('Operator posts a photo status and a video status');
    const adm = await (await browser.newContext({ viewport: { width: 420, height: 900 } })).newPage();
    adm.on('dialog', (d) => d.accept());
    await adm.goto('http://localhost:8080/admin/announce');
    await adm.fill('#tok', process.env.ADMIN_TOKEN);
    for (const [file, cap, ready] of [[process.env.PHOTO, 'We’re live! 🇿🇦', 'Photo ready'], [process.env.VIDEO, 'Made for South Africans 🇿🇦', 'Video ready']]) {
      await adm.setInputFiles('#sfile', file);
      await adm.waitForSelector('text=' + ready, { timeout: 60000 });
      await adm.fill('#scap', cap);
      await adm.click('#spost');
      await adm.waitForSelector('text=Posted ✓', { timeout: 15000 });
      await adm.locator('#smsg').evaluate((e) => (e.textContent = ''));
    }
    await adm.click('#sload');
    await adm.waitForSelector('text=views', { timeout: 10000 });
    await adm.screenshot({ path: OUT + '/os0-admin.png', fullPage: true });

    step('New user sees the Pingo story first');
    await a.goto(APP); await a.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await a.getByRole('button', { name: /^Pingo, new story/ }).waitFor({ timeout: T });
    await a.waitForTimeout(1500);
    await a.mouse.move(2, 2);
    await a.screenshot({ path: OUT + '/os1-chats.png' });

    step('Viewer: verified Pingo, reactions, no comments or replies');
    await a.getByRole('button', { name: /^Pingo, new story/ }).click();
    await waitForSnapshot(a, /We’re live!/);
    await a.waitForTimeout(800);
    await a.screenshot({ path: OUT + '/os2-photo.png' });
    const snap = await a.locator('body').ariaSnapshot().catch(() => '');
    if (!/Verified/.test(snap)) throw new Error('no verified tick in the viewer');
    if (await a.getByRole('button', { name: /Comment/ }).count()) throw new Error('comments shown on an official status');
    if (await a.getByRole('textbox', { name: /Add a comment/ }).count()) throw new Error('reply box shown on an official status');
    await a.getByRole('button', { name: 'React 🔥' }).click();
    await a.waitForTimeout(800);
    await a.mouse.click(330, 450); // next → the video
    await waitForSnapshot(a, /Made for South Africans/);
    await a.waitForTimeout(2500);
    await a.screenshot({ path: OUT + '/os3-video.png' });

    step('Admin sees the view');
    await adm.click('#sload');
    await adm.waitForSelector('text=/[12] views/', { timeout: 10000 });
    step('Admin deletes both; they disappear');
    for (let i = 0; i < 2; i++) { await adm.locator('#slist button.del').first().click(); await adm.waitForTimeout(800); }
    await adm.waitForSelector('text=No live statuses', { timeout: 10000 });
  } catch (e) {
    ok = false;
    console.log('FAIL', e.message);
    await a.screenshot({ path: OUT + '/os-fail.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
