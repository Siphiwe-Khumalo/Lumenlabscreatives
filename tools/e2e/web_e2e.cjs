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
const suffix = Date.now().toString(36).slice(-6);
const alice = { username: `alice_${suffix}`, name: 'Alice Tester', password: 'correct horse battery' };
const bob = { username: `bob_${suffix}`, name: 'Bob Tester', password: 'another long password' };
const T = 20000;

// Waits until the page's accessibility tree contains a pattern (for text Flutter splits across nodes).
async function waitForSnapshot(page, re, timeout = T) {
  const end = Date.now() + timeout;
  while (Date.now() < end) {
    if (re.test(await page.locator('flt-semantics-host').ariaSnapshot().catch(() => ''))) return;
    await page.waitForTimeout(200);
  }
  throw new Error(`timed out waiting for ${re}`);
}

function step(msg) { console.log(`• ${msg}`); }

async function newUser(browser, colorScheme) {
  const ctx = await browser.newContext({ viewport: { width: 420, height: 860 }, deviceScaleFactor: 2, colorScheme });
  const page = await ctx.newPage();
  page.on('pageerror', (e) => console.log(`  [pageerror] ${e.message}`));
  await page.goto(APP);
  await page.getByRole('button', { name: 'Create account' }).waitFor({ timeout: 30000 });
  return page;
}

// Flutter web only accepts input in the field that currently has engine focus, so click, wait
// for focus to land, type, and confirm the field holds the value before moving on.
async function type(page, label, value) {
  const box = page.getByRole('textbox', { name: label });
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
  await type(page, 'Username', u.username);
  await type(page, 'Display name', u.name);
  await type(page, 'Password', u.password);
  // Wait for the debounced availability check before submitting.
  await waitForSnapshot(page, /find you Available/);
  await page.getByRole('button', { name: 'Create account' }).click();
  await page.getByText('Chats').first().waitFor({ timeout: T });
  await page.getByText('Connected').waitFor({ timeout: T });
}

async function send(page, text) {
  await type(page, 'Message', text);
  await page.getByRole('button', { name: 'Send' }).click();
}

const esc = (t) => t.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
// A message bubble's accessible label is "<You|They> said: <text>. <time>[. <delivery state>]".
const bubble = (page, who, text, state = '') =>
  waitForSnapshot(page, new RegExp(`${who} said: ${esc(text)}\\. [^\\n]*${state}`));

(async () => {
  const browser = await chromium.launch();
  let failed = false;
  const [a, b] = [await newUser(browser, 'light'), await newUser(browser, 'dark')];
  try {
    step(`register @${alice.username} (light theme) and @${bob.username} (dark theme)`);
    await register(a, alice);
    await register(b, bob);
    await a.screenshot({ path: path.join(OUT, '01-alice-empty-chats-light.png') });

    step('Alice searches for Bob by username and opens a direct chat');
    await a.getByRole('button', { name: 'New chat' }).click();
    await type(a, 'Search by username', bob.username);
    await a.getByText(`@${bob.username}`).first().click();
    await a.getByRole('button', { name: 'Message' }).click();
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });

    step('Alice sends a message; it reaches "Sent" (server-acknowledged)');
    const hello = `Hi Bob, it's Alice ${suffix}`;
    await send(a, hello);
    await bubble(a, 'You', hello, '(Sent|Delivered)');

    step('Bob receives it in real time as a message request, without reloading');
    await b.getByText('Request').waitFor({ timeout: T });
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
    await bubble(b, 'You', reply, 'Delivered');
    await a.screenshot({ path: path.join(OUT, '03-alice-chat-light.png') });
    await b.screenshot({ path: path.join(OUT, '04-bob-chat-dark.png') });

    step('history persists: Bob reloads the page, stays signed in, and sees both messages');
    await b.reload();
    await b.getByText('Chats').first().waitFor({ timeout: 30000 });
    await b.getByRole('button', { name: new RegExp(`^${alice.name}\\.`) }).click();
    await bubble(b, 'They', hello);
    await bubble(b, 'You', reply);

    step('Bob logs out and logs back in with his password');
    await b.goBack().catch(() => {});
    await b.getByRole('button', { name: 'My profile' }).click();
    await b.getByRole('button', { name: 'Log out' }).click();
    await b.getByRole('button', { name: 'I already have an account' }).click();
    await type(b, 'Username', bob.username);
    await type(b, 'Password', bob.password);
    await b.getByRole('button', { name: 'Log in' }).click();
    await b.getByRole('button', { name: new RegExp(`^${alice.name}\\.`) }).waitFor({ timeout: T });

    console.log('\nPASS: all end-to-end steps succeeded');
  } catch (e) {
    failed = true;
    console.log(`\nFAIL: ${e.message.split('\n')[0]}`);
    await a.screenshot({ path: path.join(OUT, 'fail-alice.png') }).catch(() => {});
    await b.screenshot({ path: path.join(OUT, 'fail-bob.png') }).catch(() => {});
  } finally {
    await browser.close();
  }
  process.exit(failed ? 1 : 0);
})();
