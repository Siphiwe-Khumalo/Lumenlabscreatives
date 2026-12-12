// Video stories play inline: autoplay in the viewer, progress follows the clip, advance at the end.
// node tools/e2e/video_story_e2e.cjs outDir path/to/clip.mp4
const fs = require('fs');
const path = require('path');
const CLIP = process.argv[3];
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("await page.getByText('Connected').waitFor({ timeout: T });", "await page.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });")
  .replace("name: 'Alice Tester'", "name: 'Siphiwe Khumalo'").replace("name: 'Bob Tester'", "name: 'Nosipho Dlamini'");
eval(helpers + `
(async () => {
  const browser = await chromium.launch({ args: ['--autoplay-policy=no-user-gesture-required'] });
  const a = await newUser(browser, 'light'), b = await newUser(browser, 'light');
  let ok = true;
  const shot = async (p, n) => { await p.screenshot({ path: OUT + '/v-' + n + '.png' }); };
  const video = (p) => p.evaluate(() => {
    const all = [...document.querySelectorAll('video')];
    const v = all.find(x => x.readyState > 0) || all[0];
    return v ? { t: v.currentTime, paused: v.paused, d: v.duration, n: all.length } : null;
  });
  try {
    await register(a, alice); await register(b, bob);
    await b.getByRole('button', { name: 'New chat' }).click();
    await type(b, 'Search by username', alice.username);
    await b.getByText('@' + alice.username).first().click();
    await b.getByRole('button', { name: 'Message', exact: true }).click();
    await b.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    await send(b, 'Post your story 👀'); await b.waitForTimeout(400); await back(b);
    await openChat(a, new RegExp('^' + bob.name + '[.]'));
    await a.getByRole('button', { name: 'Accept' }).click().catch(() => {});
    await a.waitForTimeout(400); await back(a);

    step('Siphiwe posts a video story');
    await a.getByRole('button', { name: /Create a story/ }).click();
    await a.waitForTimeout(900);
    const chooser = a.waitForEvent('filechooser');
    await a.getByRole('button', { name: 'Add video' }).click();
    await (await chooser).setFiles(CLIP);
    await waitForSnapshot(a, /Video ready/);
    await a.getByRole('button', { name: 'Post status' }).click();
    await a.waitForTimeout(4000);

    step('Nosipho opens it: it should play by itself');
    await b.goto(APP); await b.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });
    await b.waitForTimeout(2500);
    await b.getByRole('button', { name: new RegExp('^' + alice.name + ', new story') }).click();
    let v = null;
    for (let k = 0; k < 30; k++) { await b.waitForTimeout(500); v = await video(b); if (v && v.t > 0.8) break; }
    await shot(b, '1-playing');
    console.log('video state', JSON.stringify(v));
    if (!v || v.t <= 0.8 || v.paused) throw new Error('video story did not autoplay: ' + JSON.stringify(v));

    step('Long-press pauses');
    const box = { x: 200, y: 450 };
    await b.mouse.move(box.x, box.y); await b.mouse.down(); await b.waitForTimeout(1200);
    const held = await video(b);
    await b.waitForTimeout(800);
    const held2 = await video(b);
    await b.mouse.up();
    console.log('held', JSON.stringify(held), JSON.stringify(held2));
    if (!held2.paused || Math.abs(held2.t - held.t) > 0.05) throw new Error('long-press did not pause the video');

    step('Advances / closes after the clip ends');
    await b.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 15000 });
    await shot(b, '2-closed-after-end');
  } catch (e) {
    ok = false; console.log('FAIL', e.message);
    for (const [n, p] of [['a', a], ['b', b]]) await p.screenshot({ path: OUT + '/v-fail-' + n + '.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
