// Screenshots of the Chats home in the teal accent (light + dark) for the glass refinement.
// node tools/e2e/glass_shots.cjs outDir prefix
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("await page.getByText('Connected').waitFor({ timeout: T });", "await page.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });")
  .replace("name: 'Alice Tester'", "name: 'Siphiwe Khumalo'").replace("name: 'Bob Tester'", "name: 'Ronnie Mokoena'").replace("name: 'Carol Tester'", "name: 'Phiwokuhle Zulu'");
eval(helpers + `
const PREFIX = process.argv[3] || 'g';
(async () => {
  const browser = await chromium.launch();
  const a = await newUser(browser, 'light'), b = await newUser(browser, 'light'), c = await newUser(browser, 'light');
  let ok = true;
  try {
    await register(a, alice); await register(b, bob); await register(c, carol);
    for (const [p, msg] of [[b, 'Sharp! Are we still on for Saturday? 🔥'], [c, 'Stiiiiii 😂 send me the pics']]) {
      await p.getByRole('button', { name: 'New chat' }).click();
      await type(p, 'Search by username', alice.username);
      await p.getByText('@' + alice.username).first().click();
      await p.getByRole('button', { name: 'Message', exact: true }).click();
      await p.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
      await send(p, msg); await p.waitForTimeout(400); await back(p);
    }
    for (const peer of [bob, carol]) {
      await openChat(a, new RegExp('^' + peer.name + '\\\\.'));
      await a.getByRole('button', { name: 'Accept' }).click().catch(() => {});
      await a.waitForTimeout(400); await back(a);
    }
    for (const [p, text] of [[b, '2AM and the cats outside start sounding possessed 😭'], [c, 'Holiday mode ON 🏖️']]) {
      await p.getByRole('button', { name: /Create a story/ }).click();
      await p.waitForTimeout(700);
      await type(p, 'Type a status', text);
      await p.getByRole('button', { name: 'Post status' }).click();
      await p.waitForTimeout(1200);
    }
    // Teal accent, like the founder's phone.
    await a.getByRole('button', { name: 'My profile' }).click();
    await a.getByText('Appearance').first().click();
    await a.getByRole('button', { name: 'Accent Teal' }).first().click();
    await a.waitForTimeout(500);
    await a.goto(APP); await a.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await a.waitForTimeout(2500); await a.mouse.move(2, 2);
    // Long-press menu: pin Ronnie, mute Phiwokuhle for 8 hours.
    const longPress = async (re) => {
      const loc = a.getByRole('button', { name: re });
      console.log('longpress', re, await loc.count(), JSON.stringify(await loc.first().boundingBox()), (await loc.first().getAttribute('aria-label') || '').slice(0, 60));
      const box = await loc.first().boundingBox();
      await a.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
      await a.mouse.down(); await a.waitForTimeout(900); await a.mouse.up();
      await a.waitForTimeout(700);
    };
    await longPress(new RegExp('^' + bob.name + '[.]'));
    await a.screenshot({ path: OUT + '/' + PREFIX + '-sheet.png' });
    await a.getByRole('button', { name: 'Pin chat' }).click();
    await a.waitForTimeout(900);
    await longPress(new RegExp('^' + carol.name + '[.]'));
    await a.getByRole('button', { name: 'Mute notifications' }).click();
    await a.waitForTimeout(600);
    await a.getByRole('button', { name: '8 hours' }).click();
    await a.waitForTimeout(1500); await a.mouse.move(2, 2);
    await a.screenshot({ path: OUT + '/' + PREFIX + '-light.png' });
    await a.emulateMedia({ colorScheme: 'dark' });
    await a.waitForTimeout(1500);
    await a.screenshot({ path: OUT + '/' + PREFIX + '-dark.png' });
  } catch (e) {
    ok = false; console.log('FAIL', e.message);
    await a.screenshot({ path: OUT + '/' + PREFIX + '-fail.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
