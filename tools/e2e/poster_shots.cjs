// Screenshots for the WhatsApp-status poster (demo accounts, local fake AI server).
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("await page.getByText('Connected').waitFor({ timeout: T });", "await page.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });")
  .replace("grantPermissions(['microphone']", "grantPermissions(['microphone', 'camera']")
  .replace("name: 'Alice Tester'", "name: 'Thandi Mokoena'").replace("name: 'Bob Tester'", "name: 'Sipho Dlamini'").replace("name: 'Carol Tester'", "name: 'Lerato Nkosi'");
eval(helpers + `
(async () => {
  const browser = await chromium.launch({ args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream'] });
  const a = await newUser(browser, 'light'), b = await newUser(browser, 'light'), c = await newUser(browser, 'light');
  try {
    await register(a, alice); await register(b, bob); await register(c, carol);
    const title = 'Res Squad';
    await a.getByRole('button', { name: 'New group' }).click();
    await type(a, 'Group name', title);
    for (const u of [bob, carol]) {
      await type(a, 'Search by username', u.username);
      await a.getByRole('checkbox', { name: new RegExp(u.name) }).first().click();
      await waitForSnapshot(a, new RegExp('Remove ' + u.name));
    }
    await a.getByRole('button', { name: 'Create' }).click();
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    for (const p of [b, c]) {
      await p.getByRole('button', { name: new RegExp('^' + title + '\\\\. Group invitation') }).waitFor({ timeout: T });
      await openChat(p, new RegExp('^' + title + '\\\\.'));
      await p.getByRole('button', { name: 'Join group' }).click();
      await p.getByRole('button', { name: 'Join group' }).waitFor({ state: 'detached', timeout: T });
    }
    await send(b, "Who's coming to the braai on Saturday? 🔥");
    await a.waitForTimeout(700);
    await send(c, 'Me!! I’ll bring the music 🎶');
    await a.waitForTimeout(700);
    await send(a, 'Count me in 🙌 I’ll sort the drinks');
    await a.waitForTimeout(1500);
    await a.screenshot({ path: OUT + '/p-chat.png' });
    // group call
    await a.getByRole('button', { name: 'Voice call' }).click();
    for (const p of [b, c]) await waitForSnapshot(p, /is calling the group/);
    await b.getByRole('button', { name: 'Join' }).click();
    await c.getByRole('button', { name: 'Join' }).click();
    await waitForSnapshot(a, /3 people/, 30000);
    await a.waitForTimeout(4000);
    await a.screenshot({ path: OUT + '/p-call.png' });
    await a.getByRole('button', { name: 'Leave' }).click();
    await b.getByRole('button', { name: 'Leave' }).click().catch(() => {});
    await a.waitForTimeout(3000);
    await back(a);
    await a.waitForTimeout(1000);
    await a.screenshot({ path: OUT + '/p-home.png' });
    await a.getByRole('button', { name: /Pip/ }).first().click();
    await waitForSnapshot(a, /left today/);
    await type(a, 'Message Pip', 'Write a short birthday message for my sister');
    await a.getByRole('button', { name: 'Send', exact: true }).click();
    await waitForSnapshot(a, /Happy birthday, sis/);
    await a.waitForTimeout(800);
    await a.screenshot({ path: OUT + '/p-pip.png' });
    console.log('OK');
  } catch (e) {
    console.log('ERR', e.message);
    await a.screenshot({ path: OUT + '/p-fail.png' }).catch(() => {});
  }
  await browser.close();
})();
`);
