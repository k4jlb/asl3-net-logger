// Tests the start page (0.8.1): End Net shows the roster with a Start page button, and coming back
// to the roster after 15 minutes or more away opens the start page instead.
// Needs php and Playwright (Chromium). Never goes online, changes nothing on the machine.
//   node tests/test-start-page-browser.js
const { chromium } = require('playwright');
const { execFileSync, spawn } = require('child_process');
const fs = require('fs'), os = require('os'), path = require('path');

const T = fs.mkdtempSync(path.join(os.tmpdir(), 'nlstart-'));
const web = path.join(T, 'root', 'net-logger'), base = path.join(T, 'base');
for (const d of [web, base + '/nets', base + '/live', base + '/lookup', T + '/sess']) fs.mkdirSync(d, { recursive: true });
const src = path.join(__dirname, '..', 'src', 'web');
for (const f of fs.readdirSync(src)) fs.copyFileSync(path.join(src, f), path.join(web, f));
const c = fs.readFileSync(web + '/common.php', 'utf8')
  .replace("const NL_BASE  = '/var/lib/net-logger';", `const NL_BASE  = '${base}';`)
  .replace("const NL_CONF  = '/etc/net-logger.conf';", `const NL_CONF  = '${T}/net-logger.conf';`)
  .replace('@VERSION@', '9.9.9');
fs.writeFileSync(web + '/common.php', c);
fs.writeFileSync(T + '/net-logger.conf', 'NODES="684973"\nLOOKUP="off"\n');
fs.writeFileSync(base + '/access.hash', execFileSync('php', ['-r', 'echo password_hash("test-pw", PASSWORD_DEFAULT);']));
const ID = '20261210-190000', now = Math.floor(Date.now() / 1000);
fs.writeFileSync(`${base}/nets/${ID}.json`, JSON.stringify({ id: ID, name: 'Sync Net', node: '684973', netcontrol: 'K4JLB', start: now - 600, edits: {},
  walkins: [{ call: 'KB1WAIT', name: 'Wade', loc: 'Here', note: '', via: 'RF', time: now - 600, wait: true, lk: 1 }] }));
fs.writeFileSync(`${base}/nets/active`, `${ID} 684973\n`);

const port = 18000 + Math.floor(Math.random() * 2000);
const srv = spawn('php', ['-d', `session.save_path=${T}/sess`, '-S', `127.0.0.1:${port}`, '-t', path.join(T, 'root')], { stdio: 'ignore', env: { ...process.env, PHP_CLI_SERVER_WORKERS: '12' } });
const url = `http://127.0.0.1:${port}/net-logger/`;
let fail = 0;
const ok = (good, what) => { console.log((good ? 'ok   ' : 'FAIL ') + what); if (!good) fail = 1; };

async function login(browser) {
  const ctx = await browser.newContext({ viewport: { width: 400, height: 800 } });   // phone size
  const p = await ctx.newPage();
  await p.goto(url);
  await p.fill('input[name=pw]', 'test-pw');
  await Promise.all([p.waitForNavigation(), p.click('button:has-text("Log in")')]);
  return p;
}
(async () => {
  await new Promise(r => setTimeout(r, 600));
  const browser = await chromium.launch();
  try {
    const p = await login(browser);
    ok(!!(await p.$('#live')), 'logged in, net running');
    p.on('dialog', d => d.accept());
    await Promise.all([p.waitForNavigation(), p.click('button.end')]);
    ok(p.url().includes('roster.php'), 'End Net shows the roster');
    ok((await p.$$('a.home')).length === 2, 'Start page button at the top and the bottom');
    const rosterUrl = p.url();

    await p.reload();
    ok(p.url().includes('roster.php'), 'reload right away: roster stays');

    // left the roster 20 minutes ago (set after the page's own stamp when it is hidden), then reopened
    await p.evaluate(() => {
      const old = () => localStorage.setItem('nlRosterSeen', String(Date.now() - 20 * 60 * 1000));
      window.addEventListener('pagehide', old); document.addEventListener('visibilitychange', old); window.addEventListener('unload', old);
    });
    await p.reload();
    await p.waitForLoadState('load');
    ok(!p.url().includes('roster.php') && !!(await p.$('button.start')), 'reopened after 20 minutes away: start page');

    await p.goto(rosterUrl);
    ok(p.url().includes('roster.php'), 'roster opened on purpose: shows');
    // away 20 minutes with the tab in the background, then brought back to the screen
    await Promise.all([p.waitForNavigation(), p.evaluate(() => {
      let vs = 'hidden';
      Object.defineProperty(document, 'visibilityState', { get: () => vs, configurable: true });
      document.dispatchEvent(new Event('visibilitychange'));
      const real = Date.now; Date.now = () => real() + 20 * 60 * 1000;
      vs = 'visible';
      document.dispatchEvent(new Event('visibilitychange'));
    })]);
    ok(!p.url().includes('roster.php'), 'tab back on screen after 20 minutes: start page');

    await p.goto(rosterUrl);
    await Promise.all([p.waitForNavigation(), p.click('a.home >> nth=0')]);
    ok(!p.url().includes('roster.php') && !!(await p.$('button.start')), 'Start page button goes to the start page, still logged in');
  } catch (e) { ok(false, 'error: ' + e.message); }
  await browser.close();
  srv.kill();
  fs.rmSync(T, { recursive: true, force: true });
  console.log(fail ? '\nSOME START PAGE TESTS FAILED.' : '\nAll start page tests passed.');
  process.exit(fail);
})();
