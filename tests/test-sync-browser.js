// Tests the helper flash in two real browsers (Jerry and a helper) against a temp copy of the pages.
// Needs php and Playwright (Chromium). Never goes online, changes nothing on the machine.
//   node tests/test-sync-browser.js
// 0.8.25: a change made on one screen reaches the other within about a second.
const { chromium } = require('playwright');
const { execFileSync, spawn } = require('child_process');
const fs = require('fs'), os = require('os'), path = require('path');

const T = fs.mkdtempSync(path.join(os.tmpdir(), 'nlsync-'));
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
// looks for up to 3 seconds for a flash or a note (they come within about a second), then tells what is there
async function afterRefresh(p) {
  await p.waitForFunction(() => document.querySelector('#live tr.synced') || !document.getElementById('syncnote').hidden, null, { timeout: 3000, polling: 50 }).catch(() => {});
  return {
    flash: await p.$$eval('#live tr.synced', t => t.map(r => r.getAttribute('data-c'))),
    note: await p.$eval('#syncnote', n => n.hidden ? '' : n.textContent),
  };
}
const row = (p, call) => p.$$eval(`#live tr[data-c="${call}"]`, t => t.length);
async function addCall(p, call) {
  await p.fill('form.rf input[name=call]', call);
  await p.click('form.rf button'); await p.waitForTimeout(700);
}

(async () => {
  await new Promise(r => setTimeout(r, 600));
  const browser = await chromium.launch();
  try {
    const jerry = await login(browser), helper = await login(browser);
    ok(!!(await jerry.$('#live')) && !!(await helper.$('#live')), 'both logged in and see the live list');
    ok((await jerry.textContent('body')).includes('Sync notices: On'), 'Sync notices switch is On');

    // 1. the helper adds a call sign: it flashes on Jerry's screen, not on the helper's
    await addCall(helper, 'K7XYZ');
    const j1 = await afterRefresh(jerry);
    ok(j1.flash.includes('K7XYZ'), 'helper adds K7XYZ: the line flashes on Jerry\'s screen');
    ok(j1.note.includes('K7XYZ was added'), 'Jerry sees "K7XYZ was added"');
    const h1 = await afterRefresh(helper);
    ok(!h1.flash.length && !h1.note, 'the helper\'s own screen shows nothing special');
    await jerry.waitForTimeout(2500);
    ok(!(await jerry.$$('#live tr.synced')).length, 'the flash goes away after about 2 seconds');

    // 2. Jerry types the same call sign: still one line; Jerry is told
    await addCall(jerry, 'k7xyz');
    ok(await row(jerry, 'K7XYZ') === 1, 'same call sign typed on the other screen: still one line');
    ok((await jerry.textContent('body')).includes('K7XYZ was already checked in'), 'Jerry is told it was already checked in');

    await jerry.waitForTimeout(6000);   // that note goes away first

    // 3. it works both ways: Jerry checks in a waiting line, it flashes on the helper's screen
    await jerry.click('#live tr[data-c="KB1WAIT"] button.ci'); await jerry.waitForTimeout(500);
    const h3 = await afterRefresh(helper);
    ok(h3.flash.includes('KB1WAIT') && h3.note.includes('KB1WAIT Wade was checked in'), 'Jerry checks in KB1WAIT: it flashes on the helper\'s screen');
    const j3 = await afterRefresh(jerry);
    ok(!j3.flash.length && !j3.note, 'Jerry\'s own screen shows nothing special');

    // 0.8.21: a trivia point from the other screen: the blue note names the station and the new score,
    // and sits in the net box, right of "Net control"
    await helper.reload(); await helper.waitForTimeout(300);
    await helper.click('#live tr[data-c="KB1WAIT"] button.tv');
    await jerry.evaluate(() => scrollTo(0, 0));
    const j5 = await afterRefresh(jerry);
    ok(j5.note.includes('KB1WAIT Wade was given a trivia point (now 1)'), 'trivia point from the helper: note says who and the score (' + j5.note + ')');
    ok(await jerry.evaluate(() => { const n = document.getElementById('syncnote'); return !!n.closest('.box.running') && getComputedStyle(n).position !== 'fixed'; }), 'blue note is in the net box');

    // 4. Sync notices turned off: changes still show up, but nothing flashes
    await Promise.all([jerry.waitForNavigation(), jerry.click('form.switch:has(input[value=sync_set]) button')]);
    ok((await jerry.textContent('body')).includes('Sync notices: Off'), 'switched off');
    await addCall(helper, 'W1AW');
    const j4 = await afterRefresh(jerry);
    ok(await row(jerry, 'W1AW') === 1 && !j4.flash.length && !j4.note, 'switched off: W1AW shows up on Jerry\'s list with no flash');
  } catch (e) { ok(false, 'browser test ran: ' + e.message); }
  await browser.close(); srv.kill();
  fs.rmSync(T, { recursive: true, force: true });
  console.log(fail ? '\nSome browser sync tests FAILED.' : '\nAll browser sync tests passed.');
  process.exit(fail);
})();
