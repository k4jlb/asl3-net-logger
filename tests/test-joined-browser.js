// Tests the 0.8.18 "just connected" notice in a real browser against a temp copy of the pages.
// Needs php and Playwright (Chromium). Never goes online, changes nothing on the machine.
//   node tests/test-joined-browser.js
// Takes about half a minute: it waits for the page's own 10-second refresh, like on the air.
const { chromium } = require('playwright');
const { execFileSync, spawn } = require('child_process');
const fs = require('fs'), os = require('os'), path = require('path');

const T = fs.mkdtempSync(path.join(os.tmpdir(), 'nljoin-'));
const web = path.join(T, 'root', 'net-logger'), base = path.join(T, 'base');
for (const d of [web, base + '/nets', base + '/live', base + '/lookup', T + '/sess']) fs.mkdirSync(d, { recursive: true });
const src = path.join(__dirname, '..', 'src', 'web');
for (const f of fs.readdirSync(src)) fs.copyFileSync(path.join(src, f), path.join(web, f));
const c = fs.readFileSync(web + '/common.php', 'utf8')
  .replace("const NL_BASE  = '/var/lib/net-logger';", `const NL_BASE  = '${base}';`)
  .replace("const NL_CONF  = '/etc/net-logger.conf';", `const NL_CONF  = '${T}/net-logger.conf';`)
  .replace('@VERSION@', '9.9.9');
fs.writeFileSync(web + '/common.php', c);
fs.writeFileSync(T + '/net-logger.conf', 'NODES="684973"\n');
fs.writeFileSync(base + '/access.hash', execFileSync('php', ['-r', 'echo password_hash("test-pw", PASSWORD_DEFAULT);']));
const ID = '20261217-190000', now = Math.floor(Date.now() / 1000);
fs.writeFileSync(`${base}/nets/${ID}.json`, JSON.stringify({ id: ID, name: '2 CENT NET', node: '684973', netcontrol: 'K4JLB', start: now - 600, edits: {},
  walkins: [{ call: 'K4JLB', name: 'Jerry', loc: '', note: '', via: 'RF', time: now - 500, lk: 1 }] }));
fs.writeFileSync(`${base}/nets/active`, `${ID} 684973\n`);
const ev = `${base}/live/${ID}.events`, nm = `${base}/live/${ID}.names`;
fs.writeFileSync(ev, `${now - 300} J 612345\n`);   // already linked when the page opens: no notice for it
fs.writeFileSync(nm, '612345|W7LNK\n');

const port = 18000 + Math.floor(Math.random() * 2000);
const srv = spawn('php', ['-d', `session.save_path=${T}/sess`, '-S', `127.0.0.1:${port}`, '-t', path.join(T, 'root')], { stdio: 'ignore' });
const url = `http://127.0.0.1:${port}/net-logger/`;
let fail = 0;
const ok = (good, what) => { console.log((good ? 'ok   ' : 'FAIL ') + what); if (!good) fail = 1; };

async function login(browser, width) {
  const ctx = await browser.newContext({ viewport: { width, height: 800 } });
  const p = await ctx.newPage();
  await p.goto(url);
  await p.fill('input[name=pw]', 'test-pw');
  await Promise.all([p.waitForNavigation(), p.click('button:has-text("Log in")')]);
  return p;
}
const shown = p => p.evaluate(() => { const j = document.getElementById('joined'); return j && !j.hidden ? j.textContent : ''; });
// wait (up to 15 s, the page refreshes every 10) until the notice shows
async function waitShown(p) { for (let i = 0; i < 60; i++) { const t = await shown(p); if (t) return t; await p.waitForTimeout(250); } return ''; }

(async () => {
  await new Promise(r => setTimeout(r, 600));
  const browser = await chromium.launch();
  try {
    const p = await login(browser, 1440), ph = await login(browser, 390);
    ok(await shown(p) === '', 'page opens: no notice for stations already linked');
    // RF Add: no notice (net control checked them in by hand)
    await p.fill('form.box.rf input[name=call]', 'w1aw');
    await Promise.all([p.waitForNavigation(), p.click('form.box.rf button')]);
    await p.waitForTimeout(500);
    ok(await shown(p) === '', 'RF Add: no notice');

    // an EchoLink station connects
    fs.appendFileSync(ev, `${Math.floor(Date.now() / 1000)} J 3999111\n`);
    fs.appendFileSync(nm, '3999111|KD4HZN\n');
    const [t, tp] = await Promise.all([waitShown(p), waitShown(ph)]);
    if (process.env.SHOTS) { await p.screenshot({ path: process.env.SHOTS + '/joined-computer.png' }); await ph.evaluate(() => scrollTo(0, 0)); await ph.screenshot({ path: process.env.SHOTS + '/joined-phone.png' }); }
    ok(/KD4HZN.*just connected to the 2 CENT NET.*EchoLink/.test(t), 'EchoLink station connects: notice names it (' + t + ')');
    const pos = await p.evaluate(() => { const j = document.getElementById('joined').getBoundingClientRect(), s = document.querySelector('.box.settings').getBoundingClientRect(), e = document.querySelector('button.end').getBoundingClientRect();
      return j.top >= s.top && j.bottom <= s.bottom && j.left > s.left + s.width / 3 && j.top > e.bottom ? true : JSON.stringify([j, s, e].map(r => [r.left, r.top, r.right, r.bottom].map(Math.round))); });
    ok(pos === true, 'computer: notice sits in the blank space under End Net' + (pos === true ? '' : ' ' + pos));
    ok(await p.evaluate(() => { const tr = document.querySelector('#live tr[data-c="KD4HZN"]'); return !!tr && !tr.classList.contains('isci'); }), 'their line is on the list, not checked in (Check in still needed)');
    // 0.8.21: their line is at the top of the list, bright for 5 seconds, then pale yellow until Check in
    const top = () => p.evaluate(() => { const tr = document.querySelector('#live tbody tr'); return tr ? tr.getAttribute('data-c') + ' ' + tr.className : ''; });
    ok(/^KD4HZN .*justin.*flash/.test(await top()), 'new station: first line of the list, bright yellow (' + await top() + ')');
    await p.waitForTimeout(3300); ok(await shown(p) !== '', 'notice still up after 3 seconds'); await p.waitForTimeout(2000);
    ok(await shown(p) === '', 'notice gone after 5 seconds');
    await p.waitForTimeout(500);
    const t2 = await top();
    ok(/^KD4HZN .*justin/.test(t2) && !/flash/.test(t2), 'after 5 seconds: still on top, pale yellow (' + t2 + ')');
    ok(await p.evaluate(() => /Just in: tap Check in/.test(document.querySelector('#live tbody tr').textContent)), 'tag says Just in: tap Check in');

    ok(/KD4HZN/.test(tp), 'phone: notice shows too');
    ok(await ph.evaluate(() => { const j = document.getElementById('joined').getBoundingClientRect(); return j.right <= innerWidth + 1 && j.left >= 0; }), 'phone: notice fits the screen');

    // tapping Check in puts the line back in its place (no longer yellow)
    await Promise.all([p.waitForNavigation(), p.click('#live tr[data-c="KD4HZN"] button.ci')]);
    await p.waitForTimeout(300);
    ok(await p.evaluate(() => { const tr = document.querySelector('#live tr[data-c="KD4HZN"]'); return !!tr && !tr.classList.contains('justin') && tr.classList.contains('isci'); }), 'after Check in: line no longer yellow, checked in');

    // 0.8.19: two stations close together: stacked, each keeps its own 5 seconds (this screen refreshes every second)
    const ctx = await browser.newContext({ viewport: { width: 1440, height: 800 } });
    await ctx.addInitScript(() => { const si = window.setInterval; window.setInterval = (f, ms, ...a) => si(f, ms === 10000 ? 1000 : ms, ...a); });
    const q = await ctx.newPage();
    await q.goto(url); await q.fill('input[name=pw]', 'test-pw');
    await Promise.all([q.waitForNavigation(), q.click('button:has-text("Log in")')]);
    await q.waitForTimeout(1500);
    const lines = () => q.evaluate(() => [...document.querySelectorAll('#joined span')].map(x => x.querySelector('b').textContent).join(' '));
    fs.appendFileSync(ev, `${Math.floor(Date.now() / 1000)} J 3888222\n`); fs.appendFileSync(nm, '3888222|KJ4ABC\n');
    await waitShown(q);
    await q.waitForTimeout(1500);
    fs.appendFileSync(ev, `${Math.floor(Date.now() / 1000)} J 2345\n`); fs.appendFileSync(nm, '2345|N4NEW\n');
    let two = '';
    for (let i = 0; i < 20 && !/KJ4ABC N4NEW/.test(two); i++) { await q.waitForTimeout(250); two = await lines(); }
    if (process.env.SHOTS) await q.screenshot({ path: process.env.SHOTS + '/joined-two.png', clip: { x: 0, y: 0, width: 1440, height: 260 } });
    ok(/KJ4ABC N4NEW/.test(two), 'two connect close together: both shown, one under the other (' + two + ')');
    ok(await q.evaluate(() => { const s = document.querySelectorAll('#joined span'); return s.length === 2 && s[1].getBoundingClientRect().top >= s[0].getBoundingClientRect().bottom - 1; }), 'second line is under the first');
    ok(/AllStar 2345/.test(await shown(q)), 'AllStar station: notice says AllStar and the node');
    await q.waitForTimeout(3200);
    const left = await lines();
    ok(left === 'N4NEW', 'first one goes after its 5 seconds, the second stays its full 5 (' + left + ')');
    await q.waitForTimeout(2500);
    ok(await shown(q) === '', 'all gone after their 5 seconds');
    // a node with no call sign known (not in any node list): "A station ... (AllStar 7777)", never a blank
    fs.appendFileSync(ev, `${Math.floor(Date.now() / 1000)} J 7777\n`);
    const t3 = await waitShown(q);
    ok(/^A station just connected to the 2 CENT NET \(AllStar 7777\)$/.test(t3), 'no call sign known: says "A station" and the node (' + t3 + ')');

    // 0.8.20: a station that connects just before the page reloads (Add, Check in, Out) still gets its notice
    // after the reload, once. This screen's own 10-second refresh is switched off, so only the reload can see it.
    const ctx2 = await browser.newContext({ viewport: { width: 1440, height: 800 } });
    await ctx2.addInitScript(() => { const si = window.setInterval; window.setInterval = (f, ms, ...a) => ms === 10000 ? 0 : si(f, ms, ...a); });
    const r = await ctx2.newPage();
    await r.goto(url); await r.fill('input[name=pw]', 'test-pw');
    await Promise.all([r.waitForNavigation(), r.click('button:has-text("Log in")')]);
    await r.waitForTimeout(6000);   // the earlier notices are over
    ok(await shown(r) === '', 'page opened fresh: no notice for stations that connected before');
    fs.appendFileSync(ev, `${Math.floor(Date.now() / 1000)} J 3555666\n`); fs.appendFileSync(nm, '3555666|KK4RLD\n');
    await r.fill('form.box.rf input[name=call]', 'n4aa');
    await Promise.all([r.waitForNavigation(), r.click('form.box.rf button')]);   // RF Add reloads the page
    await r.waitForTimeout(400);
    ok(/KK4RLD just connected/.test(await shown(r)), 'connected just before an RF Add: notice shows after the reload');
    await r.waitForTimeout(5300);
    await r.reload(); await r.waitForTimeout(400);
    ok(await shown(r) === '', 'reload again: not announced a second time');
    fs.appendFileSync(ev, `${Math.floor(Date.now() / 1000)} J 2468\n`); fs.appendFileSync(nm, '2468|W4CHK\n');
    await Promise.all([r.waitForNavigation(), r.click('#live tr[data-c="N4AA"] button.ci')]);   // tap Out on a line
    await r.waitForTimeout(400);
    ok(/W4CHK just connected/.test(await shown(r)), 'connected just before a tap on Out: notice shows after the reload');
  } catch (e) { console.log('FAIL ' + e.message); fail = 1; }
  await browser.close(); srv.kill(); fs.rmSync(T, { recursive: true, force: true });
  console.log(fail ? '\nSome notice tests FAILED.' : '\nAll notice tests passed.');
  process.exit(fail);
})();
