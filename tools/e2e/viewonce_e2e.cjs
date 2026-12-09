// Browser E2E for view-once: Alice sends a view-once text; Bob opens it once; it can't be reopened.
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
eval(src.slice(0, src.indexOf('(async () => {')) + `
(async () => {
  const browser = await chromium.launch();
  const a = await newUser(browser, 'light'), b = await newUser(browser, 'dark');
  let ok = true;
  try {
    step('register two users; Alice opens a chat with Bob');
    await register(a, alice); await register(b, bob);
    await a.getByRole('button', { name: 'New chat' }).click();
    await type(a, 'Search by username', bob.username);
    await a.getByText('@' + bob.username).first().click();
    await a.getByRole('button', { name: 'Message', exact: true }).click();
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });

    step('Alice turns on view once and sends a secret');
    await a.getByRole('button', { name: 'View once: off' }).click();
    await waitForSnapshot(a, /View once: on/);
    await type(a, 'View-once message', 'the secret is 4821');
    await a.getByRole('button', { name: 'Send', exact: true }).click();
    await waitForSnapshot(a, /View-once message\\. View once/);
    const snapA = await a.locator('flt-semantics-host').ariaSnapshot();
    if (/4821/.test(snapA)) throw new Error('sender still sees the secret after sending');
    await a.screenshot({ path: OUT + '/70-viewonce-sent.png' });

    step('Bob sees "Tap to view once", not the text');
    await b.getByRole('button', { name: new RegExp('^' + alice.name) }).first().click();
    await waitForSnapshot(b, /Tap to view once/);
    if (/4821/.test(await b.locator('flt-semantics-host').ariaSnapshot())) throw new Error('secret visible before opening');
    await b.screenshot({ path: OUT + '/71-viewonce-received.png' });

    step('Bob opens it once and reads it');
    await b.getByRole('button', { name: /Tap to view once/ }).click();
    await b.getByRole('button', { name: 'Open' }).click();
    await b.getByText('the secret is 4821').waitFor({ timeout: T });
    await b.screenshot({ path: OUT + '/72-viewonce-open.png' });
    await b.getByRole('button', { name: 'Close' }).click();

    step('afterwards it shows "Opened" for both, and can\\'t be reopened');
    await waitForSnapshot(b, /View-once message\\. Opened/);
    await waitForSnapshot(a, /View-once message\\. Opened/);
    if (/4821/.test(await b.locator('flt-semantics-host').ariaSnapshot())) throw new Error('secret still visible after closing');
    await a.screenshot({ path: OUT + '/73-viewonce-opened.png' });
  } catch (e) {
    ok = false;
    console.log('FAIL', e.message);
    await a.screenshot({ path: OUT + '/vo-fail-a.png' }).catch(() => {});
    await b.screenshot({ path: OUT + '/vo-fail-b.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS: view-once steps succeeded' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
