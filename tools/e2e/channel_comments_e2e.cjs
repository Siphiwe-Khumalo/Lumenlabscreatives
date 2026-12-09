// Browser E2E: comment on a channel post.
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
  const name = 'Res News ' + suffix;
  try {
    await register(a, alice); await register(b, bob);
    step('Alice creates a public community and posts an announcement');
    await a.getByRole('button', { name: 'Communities' }).click();
    await a.getByRole('button', { name: 'Create community' }).click();
    await type(a, 'Name', name);
    await type(a, 'Handle', 'resnews' + suffix);
    await a.getByRole('button', { name: 'Create' }).click();
    await a.waitForTimeout(1500);
    await a.getByRole('button', { name: /^announcements/i }).first().click();
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    await send(a, 'Water off on Friday 💧');
    await waitForSnapshot(a, /Comment on this post/);
    step('Bob finds it, joins and comments');
    await b.getByRole('button', { name: 'Communities' }).click();
    await type(b, process.env.SEARCH_LABEL || 'Search communities', name);
    await b.waitForTimeout(1500);
    await b.getByRole('button', { name: new RegExp(name) }).first().click();
    await b.getByRole('button', { name: /Join community/ }).click();
    await b.waitForTimeout(1200);
    await b.getByRole('button', { name: /^announcements/i }).first().click();
    await b.getByRole('button', { name: 'Comment on this post' }).click();
    await type(b, 'Write a comment…', 'Thanks for the heads up 🙏');
    await b.getByRole('button', { name: 'Post comment' }).click();
    await waitForSnapshot(b, /Thanks for the heads up/);
    await b.screenshot({ path: OUT + '/cc1-comments.png' });
    await b.mouse.click(200, 150);
    await waitForSnapshot(b, /1 comments?/);
    await b.screenshot({ path: OUT + '/cc2-channel.png' });
  } catch (e) {
    ok = false;
    console.log('FAIL', e.message);
    for (const [n, p] of [['a', a], ['b', b]]) await p.screenshot({ path: OUT + '/cc-fail-' + n + '.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
