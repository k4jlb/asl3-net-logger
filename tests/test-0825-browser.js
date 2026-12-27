// Tests 0.8.25 in two real browsers: every change shows on the other screen within 2 seconds, and a check-out
// shows no note there.
// Needs php and Playwright (Chromium). Never goes online, changes nothing on the machine.
//   node tests/test-0825-browser.js
const { chromium } = require('playwright');
const { execFileSync, spawn } = require('child_process');
const fs = require('fs'), os = require('os'), path = require('path');

const T = fs.mkdtempSync(path.join(os.tmpdir(), 'nl0825-'));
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
const srv = spawn('php', ['-d', `session.save_path=${T}/sess`, '-S', `127.0.0.1:${port}`, '-t', path.join(T, 'root')], { stdio: 'ignore' });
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
const L = '#live tr[data-c="KB1WAIT"] ';
(async () => {
  await new Promise(r => setTimeout(r, 600));
  const browser = await chromium.launch();
  try {
    const a = await login(browser), b = await login(browser);
    let tables = 0; b.on('request', r => { if (r.url().includes('part=table')) tables++; });
    // does something on screen A and waits for it on screen B (2 seconds at most; before 0.8.25 it took up to 10)
    async function shows(what, act, cond) {
      await a.waitForTimeout(400);
      const t = Date.now(); await act();
      const good = await b.waitForFunction(cond, null, { timeout: 2000, polling: 50 }).then(() => true, () => false);
      ok(good, `${what}: on the other screen after ${((Date.now() - t) / 1000).toFixed(1)} s`);
      return b.$eval('#syncnote', n => n.hidden ? '' : n.textContent);
    }
    const tap = () => Promise.all([a.waitForNavigation(), a.click(L + 'button.ci')]);
    const has = s => `!!document.querySelector('${L}${s}')`;
    const green = await b.$eval(L + 'button.ci', e => getComputedStyle(e).backgroundColor);
    let n = await shows('check in', tap, has('button.ci.yes'));
    ok(n.includes('KB1WAIT Wade was checked in'), 'check in: the note is there');
    const color = t => b.$$eval('#syncnote .sn', (x, t) => x.filter(e => e.textContent.includes(t)).map(e => getComputedStyle(e).backgroundColor).join(), t);
    ok(await color('was checked in') === green, 'check in: the note is the same green as the Check in button');
    n = await shows('trivia point', () => a.click(L + 'button.tv'), `(document.querySelector('${L}button.tv b') || {}).textContent === '1'`);
    ok(n.includes('was given a trivia point (now 1)'), 'trivia point: the note is there');
    ok(await color('trivia point') === 'rgb(21, 101, 192)', 'trivia point: the note is blue');
    ok(n.includes('was checked in'), 'the check-in note just before it is still there beside it');
    if (process.env.SHOT) { await b.screenshot({ path: process.env.SHOT + '-phone.png' }); await b.setViewportSize({ width: 1280, height: 620 }); await b.screenshot({ path: process.env.SHOT + '-computer.png' }); await b.setViewportSize({ width: 400, height: 800 }); }
    await b.waitForTimeout(6300);   // let that note go away first
    n = await shows('check out', tap, has('button.ci.out'));
    ok(n === '', 'check out: no blue note (' + n + ')');
    ok(!!(await b.$('#live tr.synced[data-c="KB1WAIT"]')), 'check out: the line itself has the short blue outline');
    n = await shows('back in', tap, has('button.ci.yes'));
    ok(n.includes('was checked in'), 'back in: the note is there');
    await shows('name fixed with Edit', async () => {
      await a.click(L + '[data-edit]'); await a.fill('#ed input[name=name]', 'Walter');
      await Promise.all([a.waitForNavigation(), a.click('#ed button:has-text("Save")')]);
    }, `document.querySelector('${L}td.endc small').textContent === 'Walter'`);

    // while the Edit box is open on screen B the list waits, then catches up right after it is closed
    await b.click(L + '[data-edit]'); await tap(); await b.waitForTimeout(2500);
    ok(!(await b.$(L + 'button.ci.out')), 'Edit box open: the list is left alone');
    await b.evaluate(() => document.getElementById('ed').close());
    ok(await b.waitForFunction(has('button.ci.out'), null, { timeout: 2000 }).then(() => true, () => false), 'Edit box closed: the list catches up');

    // nothing changes: no extra list requests, only the usual one every 10 seconds
    await b.waitForTimeout(500); tables = 0; await b.waitForTimeout(6000);
    ok(tables <= 1, 'no change: no extra list requests (' + tables + ' in 6 seconds)');
  } catch (e) { ok(false, 'browser test ran: ' + e.message); }
  await browser.close(); srv.kill();
  fs.rmSync(T, { recursive: true, force: true });
  console.log(fail ? '\nSome 0.8.25 browser tests FAILED.' : '\nAll 0.8.25 browser tests passed.');
  process.exit(fail);
})();
