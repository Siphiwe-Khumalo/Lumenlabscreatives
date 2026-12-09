// End-to-end test: two real browser users against a real pingod + PostgreSQL.
//
// Prerequisites (see README "End-to-end test"):
//   tools/dev-postgres.sh start
//   tools/dev-server.sh                                   # API on :8080
//   (cd apps/mobile && flutter build web --release --no-web-resources-cdn \
//      --dart-define=PINGO_API_URL=http://localhost:8080 --dart-define=PINGO_E2E=true)
//   python3 -m http.server 5000 --bind 127.0.0.1 -d apps/mobile/build/web
//   node tools/e2e/web_e2e.cjs [screenshotDir]
//
// PINGO_E2E=true makes the app build its semantics tree up front, so the test finds widgets by
// accessible role and label (the same tree screen readers use) rather than by pixel position.
const { chromium } = require('playwright');
const path = require('path');
const fs = require('fs');

const APP = process.env.PINGO_WEB_URL || 'http://localhost:5000';
const OUT = process.argv[2] || path.join(__dirname, 'out');
fs.mkdirSync(OUT, { recursive: true });
const FIXTURES = fs.mkdtempSync(path.join(require('os').tmpdir(), 'pingo-e2e-')); // generated test files
const suffix = Date.now().toString(36).slice(-6);
const alice = { username: `alice_${suffix}`, name: 'Alice Tester', password: 'correct horse battery' };
const bob = { username: `bob_${suffix}`, name: 'Bob Tester', password: 'another long password' };
const carol = { username: `carol_${suffix}`, name: 'Carol Tester', password: 'third long password!' };
const T = 20000;

// Waits until the page's accessibility tree contains a pattern (for text Flutter splits across nodes).
async function waitForSnapshot(page, re, timeout = T) {
  const end = Date.now() + timeout;
  let snap = '';
  while (Date.now() < end) {
    snap = await page.locator('flt-semantics-host').ariaSnapshot().catch(() => '');
    if (re.test(snap)) return;
    await page.waitForTimeout(200);
  }
  if (process.env.E2E_DEBUG) console.log(snap);
  throw new Error(`timed out waiting for ${re}`);
}

function step(msg) { console.log(`• ${msg}`); }

async function newUser(browser, colorScheme) {
  // E2E_VIDEO=<dir> records each user's session as a .webm (for demos).
  const video = process.env.E2E_VIDEO ? { recordVideo: { dir: process.env.E2E_VIDEO, size: { width: 420, height: 860 } } } : {};
  const ctx = await browser.newContext({ viewport: { width: 420, height: 860 }, deviceScaleFactor: 2, colorScheme, ...video });
  await ctx.grantPermissions(['microphone'], { origin: APP });
  const page = await ctx.newPage();
  page.on('pageerror', (e) => console.log(`  [pageerror] ${e.message}`));
  page.on('console', (m) => { if (/call /.test(m.text())) console.log('  [console] ' + m.text()); });
  await page.goto(APP);
  await page.getByRole('button', { name: 'Create account' }).waitFor({ timeout: 30000 });
  return page;
}

// Flutter web only accepts input in the field that currently has engine focus, so click, wait
// for focus to land, type, and confirm the field holds the value before moving on.
async function type(page, label, value) {
  const box = page.locator('flt-semantics-host').getByRole('textbox', { name: label }).first();
  for (let attempt = 0; attempt < 5; attempt++) {
    await box.click();
    await page.waitForTimeout(150);
    await box.fill(value);
    await page.waitForTimeout(150);
    if ((await box.inputValue().catch(() => '')) === value) return;
  }
  throw new Error(`could not type into "${label}"`);
}

async function register(page, u) {
  await page.getByRole('button', { name: 'Create account' }).click();
  await type(page, 'Email', `${u.username}@example.test`);
  await type(page, 'Username', u.username);
  await type(page, 'Display name', u.name);
  await type(page, 'Password', u.password);
  // Wait for the debounced availability check before submitting.
  await waitForSnapshot(page, /find you Available/);
  await page.getByRole('button', { name: 'Create account' }).click();
  await verifyEmail(page, `${u.username}@example.test`);
  await page.getByText('Connected').waitFor({ timeout: T });
}

async function send(page, text) {
  await type(page, 'Message', text);
  await page.getByRole('button', { name: 'Send', exact: true }).click();
}

// (The aria snapshot is YAML, so an apostrophe may appear doubled.)
const esc = (t) => t.replace(/[.*+?^${}()|[\]\\]/g, '\\$&').replace(/'/g, "'{1,2}");
// A message bubble's accessible label is "<You|They> said: <text>. <time>[. <delivery state>]".
const bubble = (page, who, text, state = '') =>
  waitForSnapshot(page, new RegExp(`${who} said: ${esc(text)}\\. [^\\n]*${state}`));

// Opens the message actions (right-click = desktop equivalent of long-press) on a bubble.
async function actions(page, re) {
  await page.locator('flt-semantics-host').getByRole('group', { name: re }).first().click({ button: 'right' });
  await page.waitForTimeout(400);
}

async function openChat(page, re) {
  await page.getByRole('button', { name: re }).first().click();
  await page.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
}

async function back(page) {
  await page.getByRole('button', { name: 'Back' }).first().click();
  await page.waitForTimeout(400);
}

// Picks a file through the browser's file chooser (used by image_picker/file_picker on the web).
async function choose(page, menuItem, file) {
  await page.getByRole('button', { name: 'Attach' }).click();
  const [chooser] = await Promise.all([page.waitForEvent('filechooser', { timeout: T }), page.getByRole('button', { name: new RegExp(`^${menuItem}`) }).click()]);
  await chooser.setFiles(file);
}

// A 64x48 PNG (solid teal) generated in-process: no binary fixtures in the repo.
function pngFile() {
  const zlib = require('zlib');
  const w = 64, h = 48;
  const raw = Buffer.alloc((w * 3 + 1) * h);
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) raw.set([20, 160 + (y % 40), 150], y * (w * 3 + 1) + 1 + x * 3);
  const crc = (buf) => { let c = ~0; for (const b of buf) { c ^= b; for (let k = 0; k < 8; k++) c = (c >>> 1) ^ (0xedb88320 & -(c & 1)); } return ~c >>> 0; };
  const chunk = (type, data) => { const len = Buffer.alloc(4); len.writeUInt32BE(data.length); const td = Buffer.concat([Buffer.from(type), data]); const c = Buffer.alloc(4); c.writeUInt32BE(crc(td)); return Buffer.concat([len, td, c]); };
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr.set([8, 2, 0, 0, 0], 8);
  const file = path.join(FIXTURES, 'photo.png');
  fs.writeFileSync(file, Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]));
  return file;
}


// Reads the sign-up code from the local server's in-memory mailbox (dev-only endpoint) and enters it.
async function verifyEmail(page, email) {
  await page.getByText('Check your email').first().waitFor({ timeout: 20000 });
  let code = '';
  for (let i = 0; i < 20 && !code; i++) {
    const r = await fetch('http://localhost:8080/v1/dev/mail?to=' + encodeURIComponent(email));
    if (r.ok) code = ((await r.json()).text.match(/\b\d{6}\b/) || [''])[0];
    if (!code) await new Promise((res) => setTimeout(res, 250));
  }
  if (!code) throw new Error('no verification email for ' + email);
  const box = page.locator('flt-semantics-host').getByRole('textbox', { name: 'Verification code' }).first();
  for (let i = 0; i < 5; i++) { await box.click(); await page.waitForTimeout(150); await box.fill(code); await page.waitForTimeout(150); if ((await box.inputValue().catch(() => '')) === code) break; }
  await page.getByRole('button', { name: 'Verify and continue' }).click();
}

(async () => {
  const browser = await chromium.launch({ slowMo: Number(process.env.E2E_SLOWMO || 0), args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream'] });
  let failed = false;
  const [a, b, c] = [await newUser(browser, 'light'), await newUser(browser, 'dark'), await newUser(browser, 'light')];
  try {
    step(`register @${alice.username} (light theme) and @${bob.username} (dark theme)`);
    await register(a, alice);
    await register(b, bob);
    await a.screenshot({ path: path.join(OUT, '01-alice-empty-chats-light.png') });

    step('Alice searches for Bob by username and opens a direct chat');
    await a.getByRole('button', { name: 'New chat' }).click();
    await type(a, 'Search by username', bob.username);
    await a.getByText(`@${bob.username}`).first().click();
    await a.getByRole('button', { name: 'Message', exact: true }).click();
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });

    step('Alice sends a message; it reaches "Sent" (server-acknowledged)');
    const hello = `Hi Bob, it's Alice ${suffix}`;
    await send(a, hello);
    await bubble(a, 'You', hello, '(Sent|Delivered)');

    step('Bob receives it in real time as a message request, without reloading');
    await b.getByRole('button', { name: new RegExp(`^${alice.name}\\. Message request`) }).waitFor({ timeout: T });
    await b.screenshot({ path: path.join(OUT, '02-bob-request-dark.png') });
    await b.getByRole('button', { name: new RegExp(`^${alice.name}\\. Message request`) }).click();
    await bubble(b, 'They', hello);

    step('Bob\'s device acknowledged receipt, so Alice sees "Delivered"');
    await bubble(a, 'You', hello, 'Delivered');

    step('Bob accepts the request and replies; Alice receives the reply live');
    await b.getByRole('button', { name: 'Accept' }).click();
    await b.getByRole('button', { name: 'Accept' }).waitFor({ state: 'detached', timeout: T });
    const reply = `Hey Alice! Bob here ${suffix}`;
    await send(b, reply);
    await bubble(a, 'They', reply);
    await bubble(b, 'You', reply, '(Delivered|Read)'); // Alice has the chat open, so it is read at once
    await a.screenshot({ path: path.join(OUT, '03-alice-chat-light.png') });
    await b.screenshot({ path: path.join(OUT, '04-bob-chat-dark.png') });

    step('history persists: Bob reloads the page, stays signed in, and sees both messages');
    await b.reload();
    await b.getByText('Connected').first().waitFor({ timeout: 30000 });
    await b.getByRole('button', { name: new RegExp(`^${alice.name}\\.`) }).click();
    await bubble(b, 'They', hello);
    await bubble(b, 'You', reply);

    step('Bob logs out and logs back in with his password');
    await b.goBack().catch(() => {});
    await b.getByRole('button', { name: 'My profile' }).click();
    for (let i = 0; i < 6 && !(await b.getByRole('button', { name: 'Log out' }).count()); i++) {
      await b.mouse.move(200, 500);
      await b.mouse.wheel(0, 800); // the button is further down the (lazily built) profile page
      await b.waitForTimeout(300);
    }
    await b.getByRole('button', { name: 'Log out' }).click();
    await b.getByRole('button', { name: 'I already have an account' }).click();
    await type(b, 'Username', bob.username);
    await type(b, 'Password', bob.password);
    await b.getByRole('button', { name: 'Log in' }).click();
    await b.getByRole('button', { name: new RegExp(`^${alice.name}\\.`) }).waitFor({ timeout: T });

    // ---------------- Phase 3: groups and the complete messaging experience ----------------
    await register(c, carol);
    const title = `Trip ${suffix}`;
    step(`Alice creates the group "${title}" and invites Bob and Carol`);
    await a.goto(APP);
    await a.getByRole('button', { name: 'New group' }).waitFor({ timeout: 30000 });
    await a.getByRole('button', { name: 'New group' }).click();
    await type(a, 'Group name', title);
    for (const u of [bob, carol]) {
      await type(a, 'Search by username', u.username);
      await a.getByRole('checkbox', { name: new RegExp(u.name) }).first().click();
      await waitForSnapshot(a, new RegExp(`Remove ${u.name}`));
    }
    await a.getByRole('button', { name: 'Create' }).click();
    await waitForSnapshot(a, new RegExp(`${esc(title)}`));
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    await waitForSnapshot(a, /You created/);

    step('Bob and Carol receive the invitation live and join');
    for (const p of [b, c]) {
      await p.getByRole('button', { name: new RegExp(`^${esc(title)}\\. Group invitation`) }).waitFor({ timeout: T });
      await openChat(p, new RegExp(`^${esc(title)}\\.`));
      await p.getByRole('button', { name: 'Join group' }).click();
      await p.getByRole('button', { name: 'Join group' }).waitFor({ state: 'detached', timeout: T });
    }
    await waitForSnapshot(a, /3 members/);
    await b.screenshot({ path: path.join(OUT, '05-bob-group-joined-dark.png') });

    step('Alice posts in the group; Bob and Carol see it attributed to Alice');
    const plan = `Meet at the trailhead at 7 ${suffix}`;
    await send(a, plan);
    await bubble(b, 'Alice', plan);
    await bubble(c, 'Alice', plan);

    step('privacy default: read receipts are off for new accounts, so Alice\'s message stays "Delivered" (never "Read")');
    await bubble(a, 'You', plan, 'Delivered');
    await a.waitForTimeout(1500);
    if (/Read/.test((await a.locator('flt-semantics-host').ariaSnapshot()).split('\n').filter((l) => l.includes(plan)).join(''))) throw new Error('read receipt leaked');

    step('typing indicator: Bob types (without sending) and Alice sees it; it clears when he stops');
    await type(b, 'Message', 'thinking');
    await waitForSnapshot(a, /Bob is typing/);
    await b.getByRole('textbox', { name: 'Message' }).fill('');
    await waitForSnapshot(a, /3 members/, 15000);

    step('reply: Bob replies to Alice\'s message; the quote shows on every device');
    await actions(b, new RegExp(`Alice said: ${esc(plan)}`));
    await b.getByRole('button', { name: 'Reply' }).click();
    await waitForSnapshot(b, /Replying to Alice/);
    const answer = `I'll bring snacks ${suffix}`;
    await send(b, answer);
    await waitForSnapshot(a, new RegExp(`Bob said: ${esc(answer)}\\. [^\\n]*Reply to You`));
    await waitForSnapshot(c, new RegExp(`Bob said: ${esc(answer)}\\. [^\\n]*Reply to Alice`));

    step('reaction: Carol reacts 👍 to Alice\'s message; Alice sees the count live');
    await actions(c, new RegExp(`Alice said: ${esc(plan)}`));
    await c.getByRole('button', { name: 'React 👍' }).click();
    await waitForSnapshot(a, new RegExp(`You said: ${esc(plan)}\\. [^\\n]*Reactions: 👍 1`));

    step('edit: Alice edits her message; others see the new text marked as edited');
    await actions(a, new RegExp(`You said: ${esc(plan)}`));
    await a.getByRole('button', { name: 'Edit' }).click();
    const edited = `Meet at the trailhead at 8 ${suffix}`;
    await type(a, 'Message', edited);
    await a.getByRole('button', { name: 'Save edit' }).click();
    await waitForSnapshot(b, new RegExp(`Alice said: ${esc(edited)}\\. [^\\n]*Edited`));

    step('delete: Alice sends and deletes a message; it is removed for everyone');
    const oops = `wrong chat ${suffix}`;
    await send(a, oops);
    await bubble(b, 'Alice', oops);
    await actions(a, new RegExp(`You said: ${esc(oops)}`));
    await a.getByRole('button', { name: 'Delete for everyone' }).click();
    await a.getByRole('button', { name: 'Delete' }).click();
    await waitForSnapshot(b, /Alice said: This message was deleted/);
    if (/wrong chat/.test(await b.locator('flt-semantics-host').ariaSnapshot())) throw new Error('deleted text still visible to Bob');

    step('photo: Alice sends an image; the server validates and re-encodes it; Bob sees it');
    await choose(a, 'Photo HD', pngFile());
    await bubble(a, 'You', '📷 Photo', '(Sent|Delivered|Read)');
    await bubble(b, 'Alice', '📷 Photo');
    await b.getByRole('button', { name: 'Photo' }).first().waitFor({ timeout: T });

    step('document: Bob sends a text document; Alice sees name and size');
    const doc = path.join(FIXTURES, 'packing-list.txt');
    fs.writeFileSync(doc, 'tent\nwater\nsnacks\n');
    await choose(b, 'Document', doc);
    await waitForSnapshot(a, /Document packing-list\.txt/);

    step('voice note: Carol records ~2 s with the (fake) microphone and sends it');
    await c.getByRole('button', { name: 'Record voice message' }).click();
    await waitForSnapshot(c, /Recording voice message/);
    await c.waitForTimeout(2200);
    await c.getByRole('button', { name: 'Send voice message' }).click();
    await bubble(a, 'Carol', '🎤 Voice message');
    await a.getByRole('button', { name: 'Play voice message' }).first().waitFor({ timeout: T });
    await a.screenshot({ path: path.join(OUT, '06-alice-group-light.png') });
    await b.screenshot({ path: path.join(OUT, '07-bob-group-dark.png') });

    step('search: Bob searches the group for "snacks" and jumps to the result');
    await b.getByRole('button', { name: 'More options' }).click({ force: true }); await b.getByText('Search in chat', { exact: true }).click(); // list content scrolls under the glass app bar
    await type(b, 'Search messages', 'snacks');
    await waitForSnapshot(b, /1 result/);
    await b.screenshot({ path: path.join(OUT, '08-bob-search-dark.png') });
    await b.getByText(new RegExp(`bring snacks`)).first().click();
    await bubble(b, 'You', answer);

    step('admin: Alice removes Carol; Carol loses access live');
    await a.getByRole('button', { name: 'More options' }).click({ force: true }); await a.getByText('Group info', { exact: true }).click(); // list content scrolls under the glass app bar
    await a.getByText(carol.name).first().click();
    await a.getByRole('button', { name: 'Remove from group' }).click();
    await waitForSnapshot(c, /no longer a member/);
    await waitForSnapshot(a, /2 members/);
    await back(a);
    await waitForSnapshot(a, /You removed Carol/);
    await waitForSnapshot(b, /Alice removed Carol/);

    step('1:1 still works after all of the above: Bob messages Alice directly');
    await b.goto(APP);
    await openChat(b, new RegExp(`^${alice.name}\\.`));
    const still = `Still here ${suffix}`;
    await send(b, still);
    await a.goto(APP);
    await openChat(a, new RegExp(`^${bob.name}\\.`));
    await bubble(a, 'They', still);

    console.log('\nPASS: all end-to-end steps succeeded');
  } catch (e) {
    failed = true;
    console.log(`\nFAIL: ${process.env.E2E_DEBUG ? e.message : e.message.split('\n')[0]}`);
    if (process.env.E2E_DEBUG) for (const p of [a, b, c]) console.log(await p.locator('flt-semantics-host').ariaSnapshot().catch(() => ''));
    await a.screenshot({ path: path.join(OUT, 'fail-alice.png') }).catch(() => {});
    await b.screenshot({ path: path.join(OUT, 'fail-bob.png') }).catch(() => {});
    await c.screenshot({ path: path.join(OUT, 'fail-carol.png') }).catch(() => {});
  } finally {
    for (const p of [a, b, c]) await p.context().close().catch(() => {}); // flushes videos
    await browser.close();
  }
  process.exit(failed ? 1 : 0);
})();
