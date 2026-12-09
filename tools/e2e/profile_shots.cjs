// Screenshots of the redesigned profile / group screens. Usage: SCHEME=light|dark node tools/e2e/profile_shots.cjs outDir
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("await page.getByText('Connected').waitFor({ timeout: T });", "await page.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });")
  .replace("name: 'Alice Tester'", "name: 'Siphiwe Khumalo'").replace("name: 'Bob Tester'", "name: 'Lerato Nkosi'").replace("name: 'Carol Tester'", "name: 'Sipho Dlamini'");
eval(helpers + `
(async () => {
  const browser = await chromium.launch();
  const sc = process.env.SCHEME || 'light';
  const a = await newUser(browser, sc), b = await newUser(browser, sc), c = await newUser(browser, sc);
  try {
    await register(a, alice); await register(b, bob); await register(c, carol);
    // Lerato sets a thought (bio)
    await b.getByRole('button', { name: 'My profile' }).click();
    await b.waitForTimeout(800);
    await b.getByRole('button', { name: /Add a thought/ }).click();
    await type(b, 'About', 'Living my best life ✨ Res 4 forever');
    await b.getByRole('button', { name: 'Save' }).click();
    await b.waitForTimeout(800);
    await b.goto(APP); await b.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await b.waitForTimeout(800);
    // Siphiwe: own profile (no thought yet)
    await a.getByRole('button', { name: 'My profile' }).click();
    await a.waitForTimeout(1200);
    await a.screenshot({ path: OUT + '/h1-me.png' });
    await a.goto(APP); await a.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await a.waitForTimeout(600);
    // group with both
    await a.getByRole('button', { name: 'New group' }).click();
    await type(a, 'Group name', 'Social Club 🎓');
    for (const u of [bob, carol]) {
      await type(a, 'Search by username', u.username);
      await a.getByRole('checkbox', { name: new RegExp(u.name) }).first().click();
      await waitForSnapshot(a, new RegExp('Remove ' + u.name));
    }
    await a.getByRole('button', { name: 'Create' }).click();
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    for (const p of [b]) {
      await p.getByRole('button', { name: /Social Club.*Group invitation/ }).waitFor({ timeout: T });
      await openChat(p, /^Social Club/);
      await p.getByRole('button', { name: 'Join group' }).click();
      await p.getByRole('button', { name: 'Join group' }).waitFor({ state: 'detached', timeout: T });
    }
    await a.getByRole('button', { name: 'More options' }).click({ force: true }); await a.getByText('Group info', { exact: true }).click();
    await a.waitForTimeout(1500);
    await a.screenshot({ path: OUT + '/h2-group.png' });
    await back(a); await a.waitForTimeout(600); await back(a); await a.waitForTimeout(600);
    // contact profile of Lerato
    await a.getByRole('button', { name: 'New chat' }).click();
    await type(a, 'Search by username', bob.username);
    await a.getByText('@' + bob.username).first().click();
    await a.waitForTimeout(1500);
    await a.screenshot({ path: OUT + '/h3-contact.png' });
    console.log('OK');
  } catch (e) {
    console.log('ERR', e.message);
    for (const [n, p] of [['a', a], ['b', b]]) await p.screenshot({ path: OUT + '/h-fail-' + n + '.png' }).catch(() => {});
  }
  await browser.close();
})();
`);
