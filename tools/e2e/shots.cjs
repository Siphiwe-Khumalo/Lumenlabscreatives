// Screenshots of the main screens (for UI review). Usage: node tools/e2e/shots.cjs outDir
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("await page.getByText('Connected').waitFor({ timeout: T });", "await page.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });");
eval(helpers + `
(async () => {
  const browser = await chromium.launch();
  const a = await newUser(browser, process.env.SCHEME || 'light'), b = await newUser(browser, 'light');
  try {
    await register(a, alice); await register(b, bob);
    await a.getByRole('button', { name: 'New chat' }).click();
    await type(a, 'Search by username', bob.username);
    await a.getByText('@' + bob.username).first().click();
    await a.screenshot({ path: OUT + '/s1-profile.png' });
    await a.getByRole('button', { name: 'Message', exact: true }).click();
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    await send(a, 'Hey! How was the trip? 😄');
    await a.waitForTimeout(800);
    await a.screenshot({ path: OUT + '/s2-chat.png' });
    await a.getByRole('button', { name: 'Emoji, GIFs and stickers' }).click();
    await a.waitForTimeout(1500);
    await a.screenshot({ path: OUT + '/s3-emoji.png' });
    await a.mouse.click(200, 150); await a.waitForTimeout(600);
    await a.getByRole('button', { name: 'Voice call' }).click();
    await a.waitForTimeout(2000);
    await a.screenshot({ path: OUT + '/s4-call.png' });
    await a.getByRole('button', { name: 'End' }).click().catch(() => {});
    await a.waitForTimeout(2500);
    await back(a);
    await a.waitForTimeout(800);
    await a.screenshot({ path: OUT + '/s5-chats.png' });
    await a.getByRole('button', { name: /^Calls/ }).click();
    await a.waitForTimeout(1000);
    await a.screenshot({ path: OUT + '/s6-calls.png' });
  } catch (e) { console.log('ERR', e.message); }
  await browser.close();
})();
`);
