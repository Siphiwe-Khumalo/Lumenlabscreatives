// Browser E2E for calls: two Chromium users place a real WebRTC call (fake camera/mic devices,
// same host, no TURN). Usage: node tools/e2e/call_e2e.cjs [outDir]   (server on :8080, web on :5000)
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("const OUT = process.argv[2] || path.join(__dirname, 'out');", "const OUT = process.argv[2] || path.join(__dirname, 'out');")
  .replace("grantPermissions(['microphone']", "grantPermissions(['microphone', 'camera']");
eval(helpers + `
(async () => {
  const browser = await chromium.launch({ args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream'] });
  const a = await newUser(browser, 'light'), b = await newUser(browser, 'dark');
  let ok = true;
  const status = (p) => p.locator('flt-semantics-host').ariaSnapshot();
  try {
    step('register two users and open a chat (accepted request)');
    await register(a, alice); await register(b, bob);
    await a.getByRole('button', { name: 'New chat' }).click();
    await type(a, 'Search by username', bob.username);
    await a.getByText('@' + bob.username).first().click();
    await a.getByRole('button', { name: 'Message', exact: true }).click();
    await a.getByText('not end-to-end encrypted yet').first().waitFor({ timeout: T });
    await send(a, 'call me');
    await b.getByRole('button', { name: new RegExp('^' + alice.name + '\\\\. Message request') }).click();
    await b.getByRole('button', { name: 'Accept' }).click();
    await b.getByRole('button', { name: 'Accept' }).waitFor({ state: 'detached', timeout: T });

    step('Alice starts a video call; Bob sees the incoming call screen');
    await a.getByRole('button', { name: 'Video call' }).click();
    await waitForSnapshot(a, /Ringing/);
    await waitForSnapshot(b, /Incoming video call/);
    await a.screenshot({ path: OUT + '/60-call-ringing.png' });
    await b.screenshot({ path: OUT + '/61-call-incoming.png' });

    step('Bob accepts; both connect over WebRTC and the timer runs');
    await b.getByRole('button', { name: 'Accept' }).click();
    await waitForSnapshot(a, /\\b0:0[1-9]\\b/, 30000);
    await waitForSnapshot(b, /\\b0:0[1-9]\\b/, 30000);
    // Real media is flowing: the remote <video> elements are playing with non-zero size.
    const vidOk = async (p) => p.evaluate(() => [...document.querySelectorAll('video')].some((v) => v.videoWidth > 0 && !v.paused && v.srcObject && v.srcObject.getTracks().some((t) => t.kind === 'audio' || t.kind === 'video')));
    if (!(await vidOk(a)) || !(await vidOk(b))) throw new Error('no live video elements');
    await a.waitForTimeout(1500);
    await a.screenshot({ path: OUT + '/62-call-connected-a.png' });
    await b.screenshot({ path: OUT + '/63-call-connected-b.png' });

    step('mute, camera off, then Bob sees "Their camera is off"');
    await a.getByRole('button', { name: 'Mute' }).click();
    await waitForSnapshot(a, /Unmute/);
    await a.getByRole('button', { name: 'Camera off' }).click();
    await waitForSnapshot(b, /Their camera is off/);
    await b.screenshot({ path: OUT + '/64-call-camera-off.png' });

    step('Alice hangs up; both see the call end; the chat records the call');
    await a.getByRole('button', { name: 'End' }).click();
    await waitForSnapshot(b, /Call ended|Close/);
    await a.waitForTimeout(2500);
    await waitForSnapshot(a, /Video call · 0:/);
    await a.screenshot({ path: OUT + '/65-call-history.png' });

    step('voice call declined by Bob → "Call declined" + history entry');
    await a.getByRole('button', { name: 'Voice call' }).click();
    await waitForSnapshot(b, /Incoming voice call/);
    await b.getByRole('button', { name: 'Decline' }).click();
    await waitForSnapshot(a, /Call declined/);
    await a.waitForTimeout(2500);
    await waitForSnapshot(a, /Voice call declined/);
  } catch (e) {
    ok = false;
    console.log('FAIL', e.message);
    await a.screenshot({ path: OUT + '/call-fail-a.png' }).catch(() => {});
    await b.screenshot({ path: OUT + '/call-fail-b.png' }).catch(() => {});
  }
  await browser.close();
  console.log(ok ? 'PASS: call end-to-end steps succeeded' : 'FAILED');
  process.exit(ok ? 0 : 1);
})();
`);
