// Browser E2E for 1.4.0: group invite link, 3-person group call (real WebRTC mesh with fake
// camera/mic), recent calls, and Pip (server pointed at a local fake of the Anthropic API).
// Usage: node tools/e2e/group_e2e.cjs [outDir]   (server on :8080, web on :5000)
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("grantPermissions(['microphone']", "grantPermissions(['microphone', 'camera', 'clipboard-read', 'clipboard-write']");
eval(helpers + `
(async () => {
  const browser = await chromium.launch({ args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream'] });
  const a = await newUser(browser, 'light'), b = await newUser(browser, 'dark'), c = await newUser(browser, 'light');
  let ok = true;
  const snap = (p) => p.locator('flt-semantics-host').ariaSnapshot();
  try {
    await register(a, alice); await register(b, bob); await register(c, carol);
    const title = 'Crew ' + suffix;
    step('Alice creates a group with Bob; Bob joins');
    await a.getByRole('button', { name: 'New group' }).click();
    await type(a, 'Group name', title);
    await type(a, 'Search by username', bob.username);
    await a.getByRole('checkbox', { name: new RegExp(bob.name) }).first().click();
    await waitForSnapshot(a, new RegExp('Remove ' + bob.name));
    await a.getByRole('button', { name: 'Create' }).click();
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    await b.getByRole('button', { name: new RegExp('^' + esc(title) + '\\\\. Group invitation') }).waitFor({ timeout: T });
    await openChat(b, new RegExp('^' + esc(title) + '\\\\.'));
    await b.getByRole('button', { name: 'Join group' }).click();
    await b.getByRole('button', { name: 'Join group' }).waitFor({ state: 'detached', timeout: T });

    step('Alice shares the invite link; Carol joins with it');
    await a.getByRole('button', { name: 'More options' }).click({ force: true }); await a.getByText('Group info', { exact: true }).click();
    await a.getByRole('button', { name: /Invite with a link/ }).click();
    await a.getByRole('button', { name: 'Copy link' }).click();
    await a.waitForTimeout(800);
    const link = await a.evaluate(() => navigator.clipboard.readText());
    if (!/\\/g\\/[A-Za-z0-9_-]{20,}$/.test(link)) throw new Error('bad link ' + link);
    console.log('  link', link.replace(/g\\/.*/, 'g/…'));
    await a.screenshot({ path: OUT + '/80-invite-link.png' });
    await a.keyboard.press('Escape'); await a.waitForTimeout(500);
    await back(a);
    await c.getByRole('button', { name: 'New group' }).click();
    await c.getByRole('button', { name: /Join with a link/ }).click();
    await c.waitForTimeout(1500);
    if (await c.getByRole('button', { name: 'Continue' }).count()) {  // (it auto-fills from the clipboard when it can)
      await type(c, 'Group link', link);
      await c.getByRole('button', { name: 'Continue' }).click();
    }
    await waitForSnapshot(c, new RegExp(esc(title) + '[\\\\s\\\\S]*2 members'));
    await c.screenshot({ path: OUT + '/81-join-preview.png' });
    await c.getByRole('button', { name: 'Join group' }).click();
    await c.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    await waitForSnapshot(a, /joined using the invite link/);

    step('Alice starts a group voice call; Bob and Carol join; everyone connects (mesh)');
    await a.getByRole('button', { name: 'Voice call' }).click();
    await waitForSnapshot(a, /Ringing everyone/);
    for (const p of [b, c]) await waitForSnapshot(p, /is calling the group/);
    await b.screenshot({ path: OUT + '/82-group-incoming.png' });
    await b.getByRole('button', { name: 'Join' }).click();
    await c.getByRole('button', { name: 'Join' }).click();
    for (const p of [a, b, c]) await waitForSnapshot(p, /3 people/, 30000);
    // Each browser ends up with 2 connected peer connections (one to each other person).
    await a.waitForTimeout(4000);
    for (const [n, p] of [['a', a], ['b', b], ['c', c]]) {
      const s = await snap(p);
      if (/connecting…/.test(s)) throw new Error(n + ' still has a peer connecting');
    }
    await a.screenshot({ path: OUT + '/83-group-call-a.png' });
    await c.screenshot({ path: OUT + '/84-group-call-c.png' });

    step('Bob leaves: the call goes on for Alice and Carol; then Alice leaves and it ends');
    await b.getByRole('button', { name: 'Leave' }).click();
    for (const p of [a, c]) await waitForSnapshot(p, /2 people/, 15000);
    await a.getByRole('button', { name: 'Leave' }).click();
    await waitForSnapshot(c, /Call ended|Close/, 15000);
    await a.waitForTimeout(2500);
    await waitForSnapshot(a, /Group call · 0:/);

    step('Recent calls shows the group call');
    await back(a);
    await a.getByRole('button', { name: /^Calls/ }).click();
    await waitForSnapshot(a, new RegExp(esc(title) + '[\\\\s\\\\S]*group call'));
    await a.screenshot({ path: OUT + '/85-recent-calls.png' });

    step('Pip answers (via the real Claude SDK path, fake Anthropic server)');
    await a.getByRole('button', { name: /^All/ }).click();
    await a.getByRole('button', { name: /Pip/ }).first().click();
    await waitForSnapshot(a, /left today/);
    await type(a, 'Message Pip', 'Write a birthday message for my sister');
    await a.getByRole('button', { name: 'Send', exact: true }).click();
    await waitForSnapshot(a, /Pip \\(fake\\) heard: Write a birthday message for my sister/);
    await waitForSnapshot(a, /49 left today/);
    await a.screenshot({ path: OUT + '/86-pip.png' });
  } catch (e) {
    ok = false;
    console.log('FAIL', e.message);
    for (const [n, p] of [['a', a], ['b', b], ['c', c]]) await p.screenshot({ path: OUT + '/group-fail-' + n + '.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS: group/invite/call/Pip steps succeeded' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
