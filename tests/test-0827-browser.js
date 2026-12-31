// Tests 0.8.27 in real browsers (net control and a helper) against a temp copy of the pages: taps show at once,
// are sent in order, survive a bad connection, count once, and never land on another line or in another net.
// Needs php and Playwright (Chromium). Never goes online, changes nothing on the machine.
//   node tests/test-0827-browser.js          (all parts, about a minute)
//   node tests/test-0827-browser.js chaos    (one part)
const { chromium } = require('playwright');
const { execFileSync, spawn } = require('child_process');
const fs = require('fs'), os = require('os'), path = require('path');

const T = fs.mkdtempSync(path.join(os.tmpdir(), 'nl0827-'));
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
const C = i => 'KB1' + String.fromCharCode(65 + i) + 'X';   // the pretend stations
const ID = '20261210-190000', now = Math.floor(Date.now() / 1000);
fs.writeFileSync(`${base}/nets/${ID}.json`, JSON.stringify({ id: ID, name: 'Sync Net', node: '684973', netcontrol: 'K4JLB', start: now - 600, edits: {},
  walkins: Array.from({ length: 24 }, (_, i) => ({ call: C(i), name: 'Name' + String(i).padStart(2, '0'), loc: 'Here', note: '', via: 'RF', time: now - 600, wait: true, lk: 1 })) }));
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

const L = i => `#live tr[data-c="${C(i)}"] `;
const NF = `${base}/nets/${ID}.json`, net = () => JSON.parse(fs.readFileSync(NF));
const line = c => Object.values(net().walkins).filter(w => w.call === c);
const st = i => { const w = line(C(i))[0]; return !w ? 'gone' : w.wait ? 'waiting' : w.out ? 'out' : 'in'; };
const until = async (f, ms = 5000) => { const e = Date.now() + ms; while (Date.now() < e) { if (await f()) return true; await new Promise(r => setTimeout(r, 40)); } return false; };
const sees = (p, sel, ms = 5000) => p.waitForSelector(sel, { timeout: ms, state: 'attached' }).then(() => true, () => false);
const note = p => p.$eval('#syncnote', n => n.hidden ? '' : n.textContent);
const isTap = r => r.method() === 'POST';
const add = async (p, c) => { await p.fill('form.rf input[name=call]', c); await p.press('form.rf input[name=call]', 'Enter'); };
async function slow(p) {   // like a helper far away: 250 ms each way round, a slow line
  const c = await p.context().newCDPSession(p); await c.send('Network.enable');
  await c.send('Network.emulateNetworkConditions', { offline: false, latency: 250, downloadThroughput: 190000, uploadThroughput: 95000 });
}
const parts = {
  async quick(a, b) {
    await slow(b);
    let reload = 0; b.on('framenavigated', () => reload++);
    const pt = async i => { const x = await (await b.$(L(i) + 'button.ci')).boundingBox(); return [x.x + 15, x.y + 8]; };
    await b.$eval(L(1), e => e.scrollIntoView({ block: 'center' }));
    const p0 = await pt(0), p1 = await pt(1);
    const t = Date.now(); await b.mouse.click(...p0); await b.mouse.click(...p1);
    ok(await sees(b, L(1) + 'button.ci.yes', 100), `slow line: two quick taps, both buttons turn at once (${Date.now() - t} ms)`);
    ok(await sees(a, L(1) + 'button.ci.yes', 3000) && st(0) === 'in' && st(1) === 'in', `both are saved and on the other screen (${Date.now() - t} ms)`);
    await b.dblclick(L(2) + 'button.ci'); await b.waitForTimeout(1500);
    ok(st(2) === 'in', 'nervous double tap on Check in: checked in, not out again');
    await b.click(L(3) + 'button.ci'); await b.waitForTimeout(600); await b.click(L(3) + 'button.ci');
    ok(await until(() => st(3) === 'out') && await sees(b, L(3) + 'button.ci.out'), 'Check in, then Out right after: out');
    await b.click('form.rf input[name=call]'); await b.keyboard.type('W1AAA'); await b.keyboard.press('Enter'); await b.keyboard.type('W2BBB', { delay: 60 });
    await until(() => line('W1AAA').length); await b.waitForTimeout(700);
    ok(await b.inputValue('form.rf input[name=call]') === 'W2BBB', 'the next call sign typed right after Add is all there');
    await b.keyboard.press('Enter'); ok(await sees(a, '#live tr[data-c="W2BBB"]'), 'and it is added too');
    ok(reload === 0, 'no page reload in all of this');
  },
  async speed(a, b) {
    await slow(b); await b.waitForTimeout(800);
    const go = async (from, to, i) => { await from.waitForTimeout(700); const t = Date.now(); await from.click(L(i) + 'button.ci'); await sees(to, L(i) + 'button.ci.yes'); return Date.now() - t; };
    const x = [], y = []; for (let i = 0; i < 5; i++) { x.push(await go(a, b, i)); y.push(await go(b, a, i + 5)); }
    ok(Math.max(...x) < 1300, 'net control taps, helper on a slow line sees it after (ms): ' + x.join(' '));
    ok(Math.max(...y) < 1300, 'helper on a slow line taps, net control sees it after (ms): ' + y.join(' '));
    const t = Date.now(); fs.appendFileSync(`${base}/live/${ID}.events`, `${Math.floor(t / 1000)} J 3123456\n`);
    ok(await sees(b, '#live tr[data-k="3123456"]', 3000), `a station links in: on the helper's screen after ${Date.now() - t} ms`);
  },
  async same(a, b) {
    await Promise.all([a.click(L(4) + 'button.ci'), b.click(L(4) + 'button.ci')]); await a.waitForTimeout(900);
    ok(st(4) === 'in' && await sees(a, L(4) + 'button.ci.yes') && await sees(b, L(4) + 'button.ci.yes'), 'both tap Check in at the same moment: checked in once, on both screens');
    await Promise.all([a.click(L(4) + 'button.tv'), b.click(L(4) + 'button.tv')]); await a.waitForTimeout(900);
    ok(net().trivia[C(4)] === 1 && await a.textContent(L(4) + 'button.tv b') === '1' && await b.textContent(L(4) + 'button.tv b') === '1', 'both give the trivia point: 1 point, both screens show 1');
    await a.click(L(10) + 'button.ci'); await sees(b, L(10) + 'button.ci.yes'); await b.click(L(10) + 'button.ci'); await b.waitForTimeout(500);
    ok(st(10) === 'in' && /KB1KX was just changed on the other screen/.test(await note(b)), 'helper taps Check in a moment too late (the button just turned): not checked out by accident');
    await b.waitForTimeout(1300); await b.click(L(10) + 'button.ci'); ok(await until(() => st(10) === 'out'), 'a real tap on it a little later works');
    await Promise.all([add(a, 'W5SAM'), add(b, 'W5SAM')]); await a.waitForTimeout(900);
    ok(line('W5SAM').length === 1 && (await a.$$('#live tr[data-c="W5SAM"]')).length === 1, 'both add the same call sign: one line');
    ok(/W5SAM was already checked in/.test(await note(a) + await note(b)), 'the second one is told so');
  },
  async lost(a, b) {
    await b.context().setOffline(true);
    await b.click(L(0) + 'button.ci'); await b.click(L(1) + 'button.ci'); await add(b, 'W3OFF');
    ok(await sees(b, L(1) + 'button.ci.yes', 200), 'internet down: the taps still show on the button');
    await b.waitForTimeout(4500);
    ok(/3 taps are waiting/.test(await b.$eval('#waitnote', n => n.hidden ? '' : n.textContent)), 'the page says 3 taps are waiting');
    ok(!!(await b.$('#live')) && st(0) === 'waiting', 'the page is still there, nothing saved yet');
    await b.context().setOffline(false);
    ok(await until(() => st(0) === 'in' && st(1) === 'in' && line('W3OFF').length === 1, 7000), 'internet back: all three are sent by themselves');
    await b.waitForTimeout(1300); ok(await b.$eval('#waitnote', n => n.hidden), 'the note goes away');
    // the node saves the tap, but the answer never arrives
    let n = 0; await b.route('**/*', async r => { if (isTap(r.request()) && n++ === 0) { await r.fetch(); return r.abort(); } return r.continue(); });
    await b.evaluate(s => { window.most = 0; window.w = setInterval(() => { const e = document.querySelector(s); if (e) window.most = Math.max(window.most, +e.textContent); }, 10); }, L(0) + 'button.tv b');
    await b.click(L(0) + 'button.tv'); await until(() => n >= 2); await b.waitForTimeout(600);
    ok(n >= 2 && net().trivia[C(0)] === 1 && await b.textContent(L(0) + 'button.tv b') === '1', 'saved but the answer got lost: sent again, still 1 point');
    ok(await b.evaluate(() => window.most) === 1, 'and the button never showed 2');
    // a request that hangs for ever
    await b.unroute('**/*'); let hung = 0; await b.route('**/*part=sync*', r => hung++ ? r.continue() : undefined);
    const t = Date.now(); await until(() => hung > 0, 7000); await a.click(L(6) + 'button.ci');
    ok(await sees(b, L(6) + 'button.ci.yes', 16000), `a request got stuck: given up, screen is right again after ${((Date.now() - t) / 1000).toFixed(0)} s`);
    await a.click(L(7) + 'button.ci'); ok(await sees(b, L(7) + 'button.ci.yes', 1500), 'and the next change is fast again');
  },
  async chaos(a, b) {   // one in three requests lost on the way there, one in five answers lost on the way back
    for (const p of [a, b]) await p.route('**/*', async r => { const x = Math.random(); if (x < .33) return r.abort(); if (x < .5 && isTap(r.request())) { await r.fetch().catch(() => {}); return r.abort(); } return r.continue(); });
    for (let i = 0; i < 6; i++) { await a.click(L(i) + 'button.ci'); await b.click(L(i + 6) + 'button.ci'); }
    await add(a, 'W1AAA'); await add(b, 'W2BBB');
    for (let i = 0; i < 3; i++) await a.click(L(i) + 'button.ci');
    const left = p => p.evaluate(() => Object.keys(sessionStorage).filter(k => k.startsWith('nlQ')).length);
    ok(await until(async () => !(await left(a)) && !(await left(b)), 40000), 'very bad connection: every tap gets through');
    const got = Array.from({ length: 12 }, (_, i) => st(i)).join(' '), want = 'out out out ' + Array(9).fill('in').join(' ');
    ok(got === want && line('W1AAA').length === 1 && line('W2BBB').length === 1, 'every line is what was tapped, in the right order (' + got + ')');
    for (const p of [a, b]) await p.unroute('**/*'); await a.waitForTimeout(6000);
    const face = p => p.$$eval('#live tr[data-c]', t => t.map(r => r.getAttribute('data-c') + r.querySelector('button.ci').className).join());
    ok(await face(a) === await face(b), 'both screens show the same');
  },
  async stale(a, b) {
    // helper's screen is behind: net control deletes a line meanwhile
    await b.route('**/*part=sync*', r => r.abort()); await b.waitForTimeout(5300);
    a.once('dialog', d => d.accept()); await a.click(L(0) + '[data-edit]'); await a.click('#delbtn'); await until(() => st(0) === 'gone');
    await b.click(L(4) + 'button.ci'); await until(() => st(4) === 'in');
    ok(st(4) === 'in' && st(5) === 'waiting', 'a line was deleted, helper taps on the old list: the right station is checked in');
    await b.click(L(0) + 'button.ci'); await b.waitForTimeout(600);
    ok(/KB1AX: that line was changed or deleted/.test(await note(b)), 'helper taps the deleted line: told so, nobody else is touched');
    await b.unroute('**/*part=sync*'); await sees(a, L(4) + 'button.ci.yes'); await until(async () => !(await b.$(L(0))), 7000);
    // the list is redrawn while the button is held down
    await b.$eval(L(8), e => e.scrollIntoView({ block: 'center' })); const x = await (await b.$(L(8) + 'button.ci')).boundingBox();
    await b.mouse.move(x.x + 15, x.y + 8); await b.mouse.down(); await a.click(L(9) + 'button.ci'); await until(() => st(9) === 'in'); await b.waitForTimeout(700);
    const early = !!(await b.$(L(9) + 'button.ci.yes')); await b.mouse.up();
    ok(await until(() => st(8) === 'in') && !early, 'a change comes in while the finger is down: the tap still counts');
    ok(await sees(b, L(9) + 'button.ci.yes', 1000), 'and the change shows right after');
    // sorted another way while the helper's screen is behind
    await b.route('**/*part=sync*', r => r.abort());
    const s = JSON.parse(fs.existsSync(base + '/nets/settings.json') ? fs.readFileSync(base + '/nets/settings.json') : '{}'); s.sort = 'time'; fs.writeFileSync(base + '/nets/settings.json', JSON.stringify(s));
    await b.click(L(12) + 'button.ci'); ok(await until(() => st(12) === 'in') && st(11) === 'waiting' && st(13) === 'waiting', 'list sorted another way meanwhile: the right station');
  },
  async asleep(a, b) {
    await b.context().setOffline(true); await b.waitForTimeout(300);
    const n = net(); n.chg = []; for (let i = 0; i < 60; i++) { n.rev = (n.rev || 0) + 1; n.chg.push([n.rev, 'zzzzzzzz99', C(i % 20), 'in']); } n.chg = n.chg.slice(-40);
    for (let i = 0; i < 20; i++) { delete n.walkins[i].wait; } n.sv = (n.sv || 0) + 60; fs.writeFileSync(NF, JSON.stringify(n));
    await b.waitForTimeout(2000); const t = Date.now(); await b.context().setOffline(false);
    ok(await sees(b, L(19) + 'button.ci.yes', 3000), `60 changes while the phone was away: the list is right ${Date.now() - t} ms after it is back`);
    ok((await b.$$('#syncnote .sn')).length <= 3, 'and not more than 3 notes');
    ok((await b.$$('#live tr[data-c] button.ci.yes')).length === (await a.$$('#live tr[data-c] button.ci.yes')).length, 'both screens show the same');
  },
  async ended(a, b) {
    await b.context().setOffline(true); await b.click(L(3) + 'button.ci'); await b.waitForTimeout(300);
    a.on('dialog', d => d.accept()); await Promise.all([a.waitForNavigation(), a.click('button.end')]);
    ok(a.url().includes('roster.php'), 'End Net: the roster opens');
    const n2 = '20261211-190000', x = net(); fs.writeFileSync(`${base}/nets/${n2}.json`, JSON.stringify({ ...x, id: n2, name: 'Next Net', end: undefined, summary: undefined })); fs.writeFileSync(`${base}/nets/active`, `${n2} 684973\n`);
    await b.context().setOffline(false);
    ok(await until(async () => /That net has ended\. This tap was still waiting and not used: KB1DX/.test(await b.textContent('body').catch(() => '')), 8000), 'net ended while a tap was waiting: the page says it was not used');
    const y = JSON.parse(fs.readFileSync(`${base}/nets/${n2}.json`));
    ok(st(3) === 'waiting' && y.walkins[3].wait === true, 'neither the old net nor the new one was changed');
  },
  async reload(a, b) {
    await b.route('**/*', r => isTap(r.request()) ? r.abort() : r.continue()); await b.click(L(5) + 'button.ci'); await b.waitForTimeout(300);
    await b.reload(); ok(await sees(b, L(5) + 'button.ci.yes', 1500) && st(5) === 'waiting', 'page reloaded with a tap still waiting: the tap is kept');
    await b.unroute('**/*'); ok(await until(() => st(5) === 'in', 7000), 'and sent');
    a.once('dialog', d => d.accept()); await a.click(L(2) + '[data-edit]'); await a.fill('#ed input[name=name]', 'Fixed'); await a.click('#regbtn');
    ok(await sees(b, `#live tr[data-c="${C(2)}"] td.endc small:text-is("Fixed")`), 'Edit: the new name is on the other screen');
    ok(/KB1CX is on My regulars now/.test(await note(a)) && /KB1CX Fixed/.test(fs.readFileSync(base + '/nets/regulars.txt', 'utf8')), 'Add to My regulars still works');
  },
};
if (!process.argv[2]) {   // every part has its own pretend net, 4 at a time
  srv.kill(); fs.rmSync(T, { recursive: true, force: true });
  const names = Object.keys(parts), out = {}; let bad = 0;
  const next = () => { const n = names.shift(); if (!n) return Promise.resolve(); return new Promise(r => { let o = ''; const c = spawn(process.execPath, [...process.execArgv, __filename, n]); c.stdout.on('data', d => o += d); c.stderr.on('data', d => o += d); c.on('close', x => { if (x) bad = 1; console.log(o.trim()); r(); }); }).then(next); };
  Promise.all([next(), next(), next(), next()]).then(() => { console.log(bad ? '\nSome 0.8.27 browser tests FAILED.' : '\nAll 0.8.27 browser tests passed.'); process.exit(bad); });
} else (async () => {
  await new Promise(r => setTimeout(r, 600));
  const browser = await chromium.launch(); const errs = [];
  try {
    const a = await login(browser), b = await login(browser); for (const p of [a, b]) p.on('pageerror', e => errs.push(e.message));
    await parts[process.argv[2]](a, b);
    ok(!errs.length, process.argv[2] + ': no script errors on the pages ' + errs.join('; '));
  } catch (e) { ok(false, process.argv[2] + ' ran: ' + e.message.slice(0, 400)); }
  await browser.close(); srv.kill(); fs.rmSync(T, { recursive: true, force: true });
  process.exit(fail);
})();
