// Screenshots: chat list with story cards, a chat, outgoing call screen. SCHEME=light|dark node tools/e2e/ui_shots.cjs outDir
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("await page.getByText('Connected').waitFor({ timeout: T });", "await page.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });")
  .replace("grantPermissions(['microphone']", "grantPermissions(['microphone', 'camera']")
  .replace("name: 'Alice Tester'", "name: 'Siphiwe Khumalo'").replace("name: 'Bob Tester'", "name: 'Lerato Nkosi'").replace("name: 'Carol Tester'", "name: 'Sipho Dlamini'");
eval(helpers + `
(async () => {
  const browser = await chromium.launch({ args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream'] });
  const sc = process.env.SCHEME || 'light';
  const a = await newUser(browser, sc), b = await newUser(browser, sc), c = await newUser(browser, sc);
  try {
    await register(a, alice); await register(b, bob); await register(c, carol);
    for (const [p, peer] of [[b, alice], [c, alice]]) {
      await p.getByRole('button', { name: 'New chat' }).click();
      await type(p, 'Search by username', peer.username);
      await p.getByText('@' + peer.username).first().click();
      await p.getByRole('button', { name: 'Message', exact: true }).click();
      await p.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
      await send(p, p === b ? 'Are you coming to the braai later? 🔥' : 'Yoh bro, check my story 😂');
      await p.waitForTimeout(500);
      await back(p);
    }
    // Siphiwe accepts both requests
    for (const peer of [bob, carol]) {
      await openChat(a, new RegExp('^' + peer.name + '\\\\.'));
      await a.getByRole('button', { name: 'Accept' }).click().catch(() => {});
      await a.waitForTimeout(600);
      await back(a);
    }
    // Lerato and Sipho post text stories (audience: contacts) — via the Add story card.
    for (const [p, text] of [[b, 'Res 4 braai tonight 🔥🍖'], [c, 'Exams done. Holiday mode ON 🏖️']]) {
      await p.getByRole('button', { name: /Create a story/ }).click();
      await p.waitForTimeout(800);
      await type(p, 'Type a status', text);
      await p.getByRole('button', { name: 'Post status' }).click();
      await p.waitForTimeout(1500);
    }
    await a.goto(APP);
    await a.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await a.waitForTimeout(2500);
    await a.screenshot({ path: OUT + '/u1-chats.png' });
    await openChat(a, new RegExp('^' + bob.name + '\\\\.'));
    await send(a, 'Ja I’m coming! I’ll bring the meat 🙌');
    await a.waitForTimeout(800);
    await a.screenshot({ path: OUT + '/u2-chat.png' });
    await a.getByRole('button', { name: 'Voice call' }).click();
    await a.waitForTimeout(2500);
    await a.screenshot({ path: OUT + '/u3-call.png' });
    await b.waitForTimeout(500);
    await b.screenshot({ path: OUT + '/u4-incoming.png' });
    console.log('OK');
  } catch (e) {
    console.log('ERR', e.message);
    for (const [n, p] of [['a', a], ['b', b]]) await p.screenshot({ path: OUT + '/u-fail-' + n + '.png' }).catch(() => {});
  }
  await browser.close();
})();
`);
