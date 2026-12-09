// Browser E2E: Message yourself, block (blocked user can't send), report dialog.
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("await page.getByText('Connected').waitFor({ timeout: T });", "await page.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });");
eval(helpers + `
(async () => {
  const browser = await chromium.launch();
  const a = await newUser(browser, 'light'), b = await newUser(browser, 'light');
  let ok = true;
  try {
    await register(a, alice); await register(b, bob);
    step('Message yourself');
    await a.getByRole('button', { name: 'New chat' }).click();
    await a.getByRole('button', { name: /Message yourself/ }).click();
    await waitForSnapshot(a, /Notes, links and files just for you/);
    await send(a, 'Buy bread 🍞');
    await bubble(a, 'You', 'Buy bread 🍞');
    await a.screenshot({ path: OUT + '/s1-self.png' });
    await back(a);
    step('Bob messages Alice; Alice blocks Bob from his profile; Bob can no longer send');
    await b.getByRole('button', { name: 'New chat' }).click();
    await type(b, 'Search by username', alice.username);
    await b.getByText('@' + alice.username).first().click();
    await b.getByRole('button', { name: 'Message', exact: true }).click();
    await b.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    await send(b, 'hey');
    await a.getByRole('button', { name: 'New chat' }).click();
    await type(a, 'Search by username', bob.username);
    await a.getByText('@' + bob.username).first().click();
    await a.getByRole('button', { name: /^Block / }).click();
    await a.getByRole('button', { name: 'Block' }).click();
    await waitForSnapshot(a, /Unblock /);
    await a.screenshot({ path: OUT + '/s2-blocked.png' });
    await send(b, 'are you there?');
    await waitForSnapshot(b, /can.{1,3}t message this person|Couldn.{1,3}t send|Not sent|failed/i, 15000);
    await b.screenshot({ path: OUT + '/s3-bob-blocked.png' });
    step('Report dialog');
    await a.getByRole('button', { name: /^Report / }).click();
    await waitForSnapshot(a, /Harassment or bullying/);
    await a.screenshot({ path: OUT + '/s4-report.png' });
    await a.getByRole('button', { name: 'Report' }).last().click();
    await waitForSnapshot(a, /report was sent/);
  } catch (e) {
    ok = false;
    console.log('FAIL', e.message);
    for (const [n, p] of [['a', a], ['b', b]]) await p.screenshot({ path: OUT + '/safety-fail-' + n + '.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
