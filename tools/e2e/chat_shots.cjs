// Screenshots of the chat screen: new chat greetings, a conversation, the ⋯ menu.
const fs = require('fs');
const path = require('path');
const src = fs.readFileSync(path.join(__dirname, 'web_e2e.cjs'), 'utf8');
const helpers = src.slice(0, src.indexOf('(async () => {'))
  .replace("await page.getByText('Connected').waitFor({ timeout: T });", "await page.getByRole('button', { name: 'New chat' }).waitFor({ timeout: 30000 });")
  .replace("name: 'Alice Tester'", "name: 'Siphiwe Khumalo'").replace("name: 'Bob Tester'", "name: 'Lerato Nkosi'");
eval(helpers + `
(async () => {
  const browser = await chromium.launch();
  const sc = process.env.SCHEME || 'light';
  const a = await newUser(browser, sc), b = await newUser(browser, sc);
  try {
    await register(a, alice); await register(b, bob);
    await a.getByRole('button', { name: 'New chat' }).click();
    await type(a, 'Search by username', bob.username);
    await a.getByText('@' + bob.username).first().click();
    await a.getByRole('button', { name: 'Message', exact: true }).click();
    await a.waitForTimeout(1500);
    await a.screenshot({ path: OUT + '/c1-new.png' });
    await a.getByRole('button', { name: /^Send Howzit/ }).click();
    await a.waitForTimeout(1000);
    await b.getByRole('button', { name: new RegExp('^' + alice.name + '\\\\. Message request') }).click();
    await b.getByRole('button', { name: 'Accept' }).click();
    await b.getByRole('button', { name: 'Accept' }).waitFor({ state: 'detached', timeout: T });
    await send(b, 'Heyy 😄 long time! How was the exam?');
    await b.waitForTimeout(600);
    await send(a, 'Passed! 🎉 Braai on Saturday to celebrate?');
    await a.waitForTimeout(600);
    await send(b, 'Say less 🔥 I’ll bring the music');
    await a.waitForTimeout(1500);
    await a.screenshot({ path: OUT + '/c2-chat.png' });
    await a.getByRole('button', { name: 'More options' }).click({ force: true });
    await a.waitForTimeout(800);
    await a.screenshot({ path: OUT + '/c3-menu.png' });
    console.log('OK');
  } catch (e) {
    console.log('ERR', e.message);
    await a.screenshot({ path: OUT + '/c-fail.png' }).catch(() => {});
  }
  await browser.close();
})();
`);
