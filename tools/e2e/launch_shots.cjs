// Launch week: posts the official "Welcome to Pingo" announcement through the admin page, checks the app shows it,
// and captures the real app screens used in the intro video.
// ADMIN_TOKEN=... BANNER=marketing/launch-week/welcome-banner.jpg node tools/e2e/launch_shots.cjs outDir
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
  const a = await newUser(browser, 'light'), b = await newUser(browser, 'light'), c = await newUser(browser, 'light');
  let ok = true;
  try {
    await register(a, alice); await register(b, bob); await register(c, carol);
    step('Operator posts the welcome announcement from the admin page');
    const adm = await (await browser.newContext({ viewport: { width: 420, height: 900 } })).newPage();
    await adm.goto('http://localhost:8080/admin/announce');
    await adm.fill('#tok', process.env.ADMIN_TOKEN);
    await adm.fill('#title', fs.readFileSync(process.env.POST_DIR + '/title.txt', 'utf8').trim());
    await adm.fill('#body', fs.readFileSync(process.env.POST_DIR + '/body.txt', 'utf8').trim());
    await adm.setInputFiles('#file', process.env.BANNER);
    await adm.waitForSelector('text=Picture ready', { timeout: 10000 });
    await adm.selectOption('#ba', 'open:new_chat');
    await adm.fill('#bl', 'Find your people');
    adm.on('dialog', (d) => d.accept());
    await adm.click('#send');
    await adm.waitForSelector('text=Sent ✓', { timeout: 10000 });
    await adm.screenshot({ path: OUT + '/l0-admin.png', fullPage: true });

    step('Friends message Siphiwe');
    for (const [p, peer, msg] of [[b, alice, 'Are you coming to the braai later? 🔥'], [c, alice, 'Yoh bro, check my story 😂']]) {
      await p.getByRole('button', { name: 'New chat' }).click();
      await type(p, 'Search by username', peer.username);
      await p.getByText('@' + peer.username).first().click();
      await p.getByRole('button', { name: 'Message', exact: true }).click();
      await p.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
      await send(p, msg);
      await p.waitForTimeout(500);
      await back(p);
    }
    for (const peer of [bob, carol]) {
      await openChat(a, new RegExp('^' + peer.name + '\\\\.'));
      await a.getByRole('button', { name: 'Accept' }).click().catch(() => {});
      await a.waitForTimeout(600);
      await back(a);
    }
    step('Stories');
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
    await a.mouse.move(2, 2); await a.screenshot({ path: OUT + '/l1-chats.png' });

    step('Welcome post shows in the official chat');
    await a.getByText(/Welcome to Pingo!/).first().click();
    await waitForSnapshot(a, /Only Pingo can send messages/);
    await a.waitForTimeout(1500);
    await a.mouse.move(2, 2); await a.screenshot({ path: OUT + '/l2-official.png' });
    await a.mouse.wheel(0, 500); await a.waitForTimeout(800);
    await a.mouse.move(2, 2); await a.screenshot({ path: OUT + '/l2b-official-body.png' });
    await a.getByRole('button', { name: 'Find your people' }).last().click();
    await waitForSnapshot(a, /Search by username/);
    await a.goto(APP); await a.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });

    step('Chat');
    await openChat(a, new RegExp('^' + bob.name + '\\\\.'));
    await send(a, 'Ja I’m coming! I’ll bring the meat 🙌');
    await b.waitForTimeout(400);
    await a.waitForTimeout(1000);
    await a.mouse.move(2, 2); await a.screenshot({ path: OUT + '/l3-chat.png' });
    step('Call');
    await a.getByRole('button', { name: 'Voice call' }).click();
    await a.waitForTimeout(2500);
    await a.mouse.move(2, 2); await a.screenshot({ path: OUT + '/l4-call.png' });
    await b.waitForTimeout(300);
    await b.screenshot({ path: OUT + '/l5-incoming.png' });
    await a.goto(APP); await a.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await a.waitForTimeout(1500);

    step('Story viewer');
    await a.getByRole('button', { name: new RegExp('^' + bob.name + ', new story') }).click();
    await a.waitForTimeout(1200);
    await a.mouse.move(2, 2); await a.screenshot({ path: OUT + '/l6-story.png' });
    await a.goto(APP); await a.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });

    step('Community board');
    await a.getByRole('button', { name: 'Communities' }).click();
    await a.getByRole('button', { name: 'Create community' }).click();
    await type(a, 'Name', 'Soweto Creatives');
    await type(a, 'Handle', 'sowetocreatives' + String(Date.now()).slice(-5));
    await a.getByRole('button', { name: 'Create' }).click();
    await a.waitForTimeout(1500);
    await a.mouse.move(2, 2); await a.screenshot({ path: OUT + '/l7-community.png' });
    await a.getByRole('button', { name: /What.s happening/ }).first().click();
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    await type(a, 'Share what’s happening…', 'Open mic Friday at the hub 🎤 Pull up!'); await a.getByRole('button', { name: 'Send', exact: true }).click();
    await a.waitForTimeout(1200);
    await a.mouse.move(2, 2); await a.screenshot({ path: OUT + '/l8-board.png' });
    await a.goto(APP); await a.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });

    step('Appearance');
    await a.getByRole('button', { name: 'My profile' }).click();
    await a.waitForTimeout(1200);
    await a.mouse.move(2, 2); await a.screenshot({ path: OUT + '/l9-me.png' });
    await a.getByText('Appearance').first().click();
    await a.waitForTimeout(1200);
    await a.mouse.move(2, 2); await a.screenshot({ path: OUT + '/l10-appearance.png' });
  } catch (e) {
    ok = false;
    console.log('FAIL', e.message);
    for (const [n, p] of [['a', a], ['b', b]]) await p.screenshot({ path: OUT + '/l-fail-' + n + '.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
