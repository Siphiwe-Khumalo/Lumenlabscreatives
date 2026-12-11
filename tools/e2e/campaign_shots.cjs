// Campaign screenshots: a lively chat list, a one-to-one chat and a group, from real app screens.
// node tools/e2e/campaign_shots.cjs outDir
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("await page.getByText('Connected').waitFor({ timeout: T });", "await page.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });")
  .replace("name: 'Alice Tester'", "name: 'Thando Mokoena'").replace("name: 'Bob Tester'", "name: 'Lerato Nkosi'").replace("name: 'Carol Tester'", "name: 'Sipho Dlamini'");
eval(helpers + `
const dave = { username: 'ayesha_' + suffix, name: 'Ayesha Patel', password: 'fourth long password' };
(async () => {
  const browser = await chromium.launch();
  const [a, b, c, d] = [await newUser(browser, 'light'), await newUser(browser, 'light'), await newUser(browser, 'light'), await newUser(browser, 'light')];
  let ok = true;
  const say = async (p, text) => { await send(p, text); await p.waitForTimeout(450); };
  try {
    await register(a, alice); await register(b, bob); await register(c, carol); await register(d, dave);
    step('Friends message Thando');
    for (const [p, msg] of [[c, 'Sharp! Did you see the Amapiano Friday lineup? 🎶'], [d, 'Thanks for the recipe, the bunny chow was a hit 😍'], [b, 'Are you coming to the braai on Saturday? 🔥']]) {
      await p.getByRole('button', { name: 'New chat' }).click();
      await type(p, 'Search by username', alice.username);
      await p.getByText('@' + alice.username).first().click();
      await p.getByRole('button', { name: 'Message', exact: true }).click();
      await p.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
      await say(p, msg);
      if (p !== b) await back(p);
    }
    for (const peer of [carol, dave]) {
      await openChat(a, new RegExp('^' + peer.name + '\\\\.'));
      await a.getByRole('button', { name: 'Accept' }).click().catch(() => {});
      await a.waitForTimeout(500);
      await back(a);
    }
    step('A lively one-to-one chat');
    await openChat(a, new RegExp('^' + bob.name + '\\\\.'));
    await a.getByRole('button', { name: 'Accept' }).click().catch(() => {});
    await a.waitForTimeout(500);
    await say(a, 'Obviously! I’m bringing the boerewors 😂');
    await say(b, 'Yoh, legend. Bring your speaker too 🎶');
    await say(a, 'Sharp sharp. Should I invite Sipho and Ayesha?');
    await say(b, 'Yes!! The more the merrier 🙌');
    await say(a, 'Done. See you at 2 ☀️');
    await a.waitForTimeout(1200);
    await a.mouse.move(2, 2);
    await a.screenshot({ path: OUT + '/k2-chat.png' });
    await back(a);
    step('Group');
    await a.getByRole('button', { name: 'New group' }).click();
    await type(a, 'Group name', 'Saturday braai 🔥');
    for (const u of [bob, carol, dave]) {
      await type(a, 'Search by username', u.username);
      await a.getByRole('checkbox', { name: new RegExp(u.name) }).first().click();
      await waitForSnapshot(a, new RegExp('Remove ' + u.name));
    }
    await a.getByRole('button', { name: 'Create' }).click();
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    await say(a, 'Welcome to the braai crew! 🎉');
    for (const [p, msg] of [[c, 'I’ll bring the pap and chakalaka 🙌'], [d, 'Count me in. Bringing dessert 🍰'], [b, 'This is going to be a vibe!']]) {
      await p.goto(APP); await p.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
      await openChat(p, /^Saturday braai/);
      await p.getByRole('button', { name: 'Join group' }).click();
      await p.getByRole('button', { name: 'Join group' }).waitFor({ state: 'detached', timeout: T });
      await say(p, msg);
    }
    await a.waitForTimeout(1500);
    await a.mouse.move(2, 2);
    await a.screenshot({ path: OUT + '/k3-group.png' });
    await back(a);
    step('Story + chat list');
    await c.goto(APP); await c.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await c.getByRole('button', { name: /Create a story/ }).click();
    await c.waitForTimeout(800);
    await type(c, 'Type a status', 'Saturday braai loading… 🔥🍖');
    await c.getByRole('button', { name: 'Post status' }).click();
    await c.waitForTimeout(1500);
    await a.goto(APP); await a.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await a.waitForTimeout(2500);
    await a.mouse.move(2, 2);
    await a.screenshot({ path: OUT + '/k1-chats.png' });
  } catch (e) {
    ok = false;
    console.log('FAIL', e.message);
    for (const [n, p] of [['a', a], ['b', b], ['c', c], ['d', d]]) await p.screenshot({ path: OUT + '/k-fail-' + n + '.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
