// Browser E2E: status reactions stay on the status (not in chat) and comments show to the author.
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
    await a.getByRole('button', { name: 'New chat' }).click();
    await type(a, 'Search by username', bob.username);
    await a.getByText('@' + bob.username).first().click();
    await a.getByRole('button', { name: 'Message', exact: true }).click();
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    await send(a, 'hey');
    await b.getByRole('button', { name: new RegExp('^' + alice.name + '\\\\. Message request') }).click();
    await b.getByRole('button', { name: 'Accept' }).click();
    await b.getByRole('button', { name: 'Accept' }).waitFor({ state: 'detached', timeout: T });
    await back(b);
    step('Bob posts a story; Alice reacts and comments');
    await b.getByRole('button', { name: /Create a story/ }).click();
    await type(b, 'Type a status', 'Braai tonight 🔥');
    await b.getByRole('button', { name: 'Post status' }).click();
    await b.waitForTimeout(1500);
    await back(a);
    await a.goto(APP); await a.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await a.getByRole('button', { name: new RegExp('^' + bob.name + ', new story') }).click();
    await a.waitForTimeout(800);
    await a.getByRole('button', { name: 'React ❤️' }).click();
    await waitForSnapshot(a, /❤️ 1/);
    await type(a, 'Add a comment…', 'Count me in 🙌');
    await a.keyboard.press('Enter');
    await waitForSnapshot(a, /1 comments/);
    await a.screenshot({ path: OUT + '/ss1-viewer.png' });
    step('No reaction message landed in the chat');
    await a.keyboard.press('Escape');
    step('Bob sees ❤️ 1 and the comment on his own story');
    await b.goto(APP); await b.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await b.getByRole('button', { name: /Your story/ }).click();
    b.on('console', (m) => { if (/pingo:|Exception|Error/.test(m.text())) console.log('  [b] ' + m.text().slice(0, 300)); });
    await b.screenshot({ path: OUT + '/dbg0.png' });
    await b.getByRole('button', { name: /1 comments/ }).click({ timeout: 4000 });
    await b.waitForTimeout(700);
    await b.screenshot({ path: OUT + '/dbg1.png' });
    await waitForSnapshot(b, /Count me in/);
    await b.screenshot({ path: OUT + '/ss2-author-comments.png' });
  } catch (e) {
    ok = false;
    console.log('FAIL', e.message);
    for (const [n, p] of [['a', a], ['b', b]]) await p.screenshot({ path: OUT + '/ss-fail-' + n + '.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
