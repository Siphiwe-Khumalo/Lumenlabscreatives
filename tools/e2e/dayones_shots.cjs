// Day Ones + Drop later: privacy tiles, picker, composer chips, the drop sheet, and a friend's view.
// node tools/e2e/dayones_shots.cjs outDir
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("await page.getByText('Connected').waitFor({ timeout: T });", "await page.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });")
  .replace("name: 'Alice Tester'", "name: 'Siphiwe Khumalo'").replace("name: 'Bob Tester'", "name: 'Ronnie Mokoena'").replace("name: 'Carol Tester'", "name: 'Phiwokuhle Zulu'");
eval(helpers + `
(async () => {
  const browser = await chromium.launch();
  const a = await newUser(browser, 'light'), b = await newUser(browser, 'light'), c = await newUser(browser, 'light');
  let ok = true;
  const shot = async (p, n) => { await p.mouse.move(2, 2); await p.waitForTimeout(900); await p.screenshot({ path: OUT + '/d-' + n + '.png' }); };
  try {
    await register(a, alice); await register(b, bob); await register(c, carol);
    for (const [p, msg] of [[b, 'Day one since primary 😂'], [c, 'Sharp sharp']]) {
      await p.getByRole('button', { name: 'New chat' }).click();
      await type(p, 'Search by username', alice.username);
      await p.getByText('@' + alice.username).first().click();
      await p.getByRole('button', { name: 'Message', exact: true }).click();
      await p.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
      await send(p, msg); await p.waitForTimeout(400); await back(p);
    }
    for (const peer of [bob, carol]) {
      await openChat(a, new RegExp('^' + peer.name + '[.]'));
      await a.getByRole('button', { name: 'Accept' }).click().catch(() => {});
      await a.waitForTimeout(400); await back(a);
    }
    step('Privacy tiles');
    await a.getByRole('button', { name: 'Status' }).click();
    await a.getByRole('button', { name: 'Who sees my status' }).click();
    await waitForSnapshot(a, /Day Ones/);
    await shot(a, '1-tiles');
    step('Pick Day Ones');
    await a.getByRole('button', { name: /^Day Ones/ }).click();
    await waitForSnapshot(a, /My Day Ones/);
    await a.getByRole('checkbox', { name: new RegExp(bob.name) }).click();
    await shot(a, '2-picker');
    await a.getByRole('button', { name: 'Done' }).click();
    await waitForSnapshot(a, /Day Ones. .*Selected/);
    await shot(a, '3-tiles-dayones');
    await back(a);
    step('Composer chips + Drop later');
    await a.goto(APP); await a.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await a.getByRole('button', { name: /Create a story/ }).click();
    await a.waitForTimeout(900);
    await type(a, 'Type a status', 'Braai at mine Saturday. Day Ones only 🔥');
    await waitForSnapshot(a, /Day Ones/);
    await shot(a, '4-composer');
    await a.getByRole('button', { name: 'Drop later' }).click();
    await waitForSnapshot(a, /Tonight at 00:00/);
    await shot(a, '5-drop-sheet');
    await a.keyboard.press('Escape');
    await a.waitForTimeout(500);
    await a.getByRole('button', { name: 'Post status' }).click();
    await a.waitForTimeout(1500);
    step("Ronnie (a Day One) sees it");
    await b.goto(APP); await b.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await b.waitForTimeout(2000);
    await shot(b, '6-friend-chats');
    await b.getByRole('button', { name: new RegExp('^' + alice.name + ', new story') }).click();
    await waitForSnapshot(b, /Day Ones/);
    await shot(b, '7-friend-viewer');
    step('Phiwokuhle (not a Day One) does not');
    await c.goto(APP); await c.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await c.waitForTimeout(2000);
    if (await c.getByRole('button', { name: new RegExp('^' + alice.name + ', new story') }).count()) throw new Error('non-Day-One sees the story');
  } catch (e) {
    ok = false; console.log('FAIL', e.message);
    for (const [n, p] of [['a', a], ['b', b]]) await p.screenshot({ path: OUT + '/d-fail-' + n + '.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
