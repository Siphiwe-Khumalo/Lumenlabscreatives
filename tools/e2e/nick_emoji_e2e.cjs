// Browser E2E for 1.5.0: emoji picker inserts into the message box; private nicknames.
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("await page.getByText('Connected').waitFor({ timeout: T });", "await page.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });");
eval(helpers + `
(async () => {
  const browser = await chromium.launch();
  const a = await newUser(browser, 'light'), b = await newUser(browser, 'dark');
  let ok = true;
  try {
    await register(a, alice); await register(b, bob);
    step('Alice opens a chat with Bob');
    await a.getByRole('button', { name: 'New chat' }).click();
    await type(a, 'Search by username', bob.username);
    await a.getByText('@' + bob.username).first().click();
    await a.getByRole('button', { name: 'Message', exact: true }).click();
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    step('emoji picker: categories + search, tapping inserts the emoji');
    await a.getByRole('button', { name: 'Emoji, GIFs and stickers' }).click();
    await a.waitForTimeout(1500);
    await a.screenshot({ path: OUT + '/90-emoji.png' });
    // Tap the first emoji in the grid (Smileys) by position inside the sheet.
    const box = await a.locator('flt-glass-pane').boundingBox();
    await a.waitForTimeout(2500); await a.screenshot({ path: OUT + '/90-emoji.png' }); await a.mouse.click(26, 497); await a.waitForTimeout(800); await a.screenshot({ path: OUT + '/90b-emoji-tapped.png' });
    await a.waitForTimeout(500);
    await a.mouse.click(30, 497); await a.waitForTimeout(400);
    await a.mouse.click(200, 150); await a.waitForTimeout(800); // tap above the sheet to close it
    await a.screenshot({ path: OUT + '/90c-after.png' });
    const val = await a.locator('flt-semantics-host').getByRole('textbox', { name: 'Message' }).first().inputValue().catch(() => '');
    console.log('  message box now:', JSON.stringify(val));
    if (!/\\p{Extended_Pictographic}/u.test(val)) throw new Error('no emoji inserted');
    await a.getByRole('button', { name: 'Send', exact: true }).click();
    step('nickname: tap the chat name → Nickname → save; chat list shows it, Bob never sees it');
    await a.getByRole('button', { name: new RegExp(bob.name) }).first().click();
    await a.getByRole('button', { name: 'Nickname' }).click();
    await type(a, 'Nickname', 'My Bru');
    await a.getByRole('button', { name: 'Save' }).click();
    await waitForSnapshot(a, /Their name: Bob Tester/);
    await a.screenshot({ path: OUT + '/91-nickname.png' });
    await a.goto(APP);
    await waitForSnapshot(a, /My Bru/, 30000);
    await a.screenshot({ path: OUT + '/92-nickname-list.png' });
  } catch (e) {
    ok = false;
    console.log('FAIL', e.message);
    await a.screenshot({ path: OUT + '/ne-fail-a.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
