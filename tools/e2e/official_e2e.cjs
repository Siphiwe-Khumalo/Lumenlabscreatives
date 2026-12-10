// Browser E2E: official Pingo account (welcome post, admin page posts, app shows it).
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
    step('Official Pingo chat is pinned with the welcome post');
    await waitForSnapshot(a, /Welcome to Pingo|What.s happening boards/);
    await a.screenshot({ path: OUT + '/o1-chats.png' });
    step('Operator posts from the admin page');
    const adm = await (await browser.newContext({ viewport: { width: 420, height: 900 } })).newPage();
    await adm.goto('http://localhost:8080/admin/announce');
    await adm.fill('#tok', process.env.ADMIN_TOKEN);
    await adm.fill('#title', 'New: What’s happening boards 🎉');
    await adm.fill('#body', 'Every community now has a board for news, events and things for sale.');
    await adm.setInputFiles('#file', process.env.BANNER);
    await adm.waitForSelector('text=Picture ready', { timeout: 10000 });
    await adm.selectOption('#ba', 'open:communities');
    await adm.fill('#bl', 'Open Communities');
    adm.on('dialog', (d) => d.accept());
    await adm.click('#send');
    await adm.waitForSelector('text=Sent ✓', { timeout: 10000 });
    await adm.screenshot({ path: OUT + '/o0-admin.png', fullPage: true });
    step('The app shows it');
    await a.goto(APP); await a.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await waitForSnapshot(a, /What.s happening boards/);
    await a.getByText(/What.s happening boards/).first().click();
    await waitForSnapshot(a, /Only Pingo can send messages/);
    await a.waitForTimeout(800);
    await a.screenshot({ path: OUT + '/o2-official.png' });
    await a.getByRole('button', { name: 'About this account' }).click();
    await waitForSnapshot(a, /Notifications/);
    await a.waitForTimeout(600);
    await a.screenshot({ path: OUT + '/o3-info.png' });
    await back(a);
    await a.getByRole('button', { name: 'Open Communities' }).last().click();
    await waitForSnapshot(a, /Find public communities/);
  } catch (e) {
    ok = false;
    console.log('FAIL', e.message);
    await a.screenshot({ path: OUT + '/o-fail.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
