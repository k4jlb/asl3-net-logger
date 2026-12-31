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
fs.writeFileSync(T + '/net-logger.conf', 'NODES="684973"\nLOOKUP="off"\n');
fs.writeFileSync(base + '/access.hash', execFileSync('php', ['-r', 'echo password_hash("test-pw", PASSWORD_DEFAULT);']));
const ID = '20261217-190000', now = Math.floor(Date.now() / 1000);
fs.writeFileSync(`${base}/nets/${ID}.json`, JSON.stringify({ id: ID, name: '2 CENT NET', node: '684973', netcontrol: 'K4JLB', start: now - 600, edits: {},
  walkins: [{ call: 'K4JLB', name: 'Jerry', loc: '', note: '', via: 'RF', time: now - 500, lk: 1 }] }));
fs.writeFileSync(`${base}/nets/active`, `${ID} 684973\n`);
const ev = `${base}/live/${ID}.events`, nm = `${base}/live/${ID}.names`;
fs.writeFileSync(ev, `${now - 300} J 612345\n`);   // already linked when the page opens: no notice for it
fs.writeFileSync(nm, '612345|W7LNK\n');

const port = 18000 + Math.floor(Math.random() * 2000);
const srv = spawn('php', ['-d', `session.save_path=${T}/sess`, '-S', `127.0.0.1:${port}`, '-t', path.join(T, 'root')], { stdio: 'ignore', env: { ...process.env, PHP_CLI_SERVER_WORKERS: '12' } });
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
const shown = p => p.evaluate(() => { const j = document.getElementById('joined'); return j && !j.hidden ? [...j.children].map(s => s.firstChild.textContent.replace(/^Line [0-9]+ /, '')).join('') : ''; });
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
    await p.click('form.box.rf button'); await p.waitForTimeout(700);
    await p.waitForTimeout(500);
    ok(await shown(p) === '', 'RF Add: no notice');

    // an EchoLink station connects
    fs.appendFileSync(ev, `${Math.floor(Date.now() / 1000)} J 3999111\n`);
    fs.appendFileSync(nm, '3999111|KD4HZN\n');
    const [t, tp] = await Promise.all([waitShown(p), waitShown(ph)]);
    if (process.env.SHOTS) { await p.screenshot({ path: process.env.SHOTS + '/joined-computer.png' }); await ph.evaluate(() => scrollTo(0, 0)); await ph.screenshot({ path: process.env.SHOTS + '/joined-phone.png' }); }
    ok(/KD4HZN.*just connected to the 2 CENT NET.*EchoLink/.test(t), 'EchoLink station connects: notice names it (' + t + ')');
    // 0.8.23: in the net box, right of the net's line; the net box stays on the screen when scrolled
    const pos = await p.evaluate(() => { const j = document.getElementById('joined').getBoundingClientRect(), s = document.querySelector('.box.running').getBoundingClientRect(), e = document.querySelector('button.end').getBoundingClientRect();
      return j.top >= s.top && j.bottom <= s.bottom && j.right <= s.right && e.bottom <= s.top && j.left > s.left + s.width / 4 ? true : JSON.stringify([j, s, e].map(r => [r.left, r.top, r.right, r.bottom].map(Math.round))); });
    ok(pos === true, 'computer: notice sits in the net box, End Net is on the settings line above it' + (pos === true ? '' : ' ' + pos));
    await p.evaluate(() => scrollTo(0, 120)); await p.waitForTimeout(150);
    ok(await p.evaluate(() => { const r = document.getElementById('joined').getBoundingClientRect(); return r.top >= 0 && r.bottom <= innerHeight && getComputedStyle(document.getElementById('joined')).position !== 'fixed'; }), 'scrolled a little: the net box and notice stay on the screen');
    await p.evaluate(() => scrollTo(0, 0));
    ok(await p.evaluate(() => { const tr = document.querySelector('#live tr[data-c="KD4HZN"]'); return !!tr && !tr.classList.contains('isci'); }), 'their line is on the list, not checked in (Check in still needed)');
    // 0.8.21: their line stays in its place in the list: bright yellow 5 seconds, then pale yellow until Check in
    const row = () => p.evaluate(() => { const tr = document.querySelector('#live tr[data-c="KD4HZN"]'); return tr ? tr.className : ''; });
    ok(/justin.*flash/.test(await row()), 'new station: their line is bright yellow (' + await row() + ')');
    ok(await p.evaluate(() => document.querySelector('#live tbody tr').getAttribute('data-c') !== 'KD4HZN'), 'their line is not moved to the top (list order kept)');
    ok(await p.evaluate(() => !!document.querySelector('#joined button.go')), 'notice has a Show line button');
    ok(await p.evaluate(() => { const n = document.querySelector('#joined .ln'), tr = document.querySelector('#live tr[data-c="KD4HZN"]'); return !!n && n.textContent === 'Line ' + tr.cells[0].textContent.trim(); }), 'notice shows the line number they are on');
    await p.evaluate(() => scrollTo(0, 0));
    await p.click('#joined button.go'); await p.waitForTimeout(900);
    ok(await p.evaluate(() => { const r = document.querySelector('#live tr[data-c="KD4HZN"]').getBoundingClientRect(); return r.top >= 0 && r.bottom <= innerHeight; }), 'Show line: the page goes to their line');
    await p.evaluate(() => { document.body.style.paddingBottom = '3000px'; scrollTo(0, 2000); }); await p.waitForTimeout(200);
    ok(await p.evaluate(() => { const j = document.getElementById('joined'), r = j.getBoundingClientRect(); return getComputedStyle(j.closest('.notes')).position === 'fixed' && r.top >= 0 && r.top < 40; }), 'scrolled down: notice floats at the top of the screen');
    await p.evaluate(() => scrollTo(0, 0)); await p.waitForTimeout(200);
    ok(await p.evaluate(() => !document.querySelector('.box.running .notes').classList.contains('float')), 'back at the top: notice in its usual place');
    await p.waitForTimeout(2000); ok(await shown(p) !== '', 'notice still up after 3 seconds'); await p.waitForTimeout(2300);
    ok(await shown(p) === '', 'notice gone after 5 seconds');
    // 0.8.29: the yellow and the tag fade away after 5 seconds (Show line above started them again)
    await p.waitForTimeout(1700);
    const look = () => p.evaluate(() => { const tr = document.querySelector('#live tr[data-c="KD4HZN"]'); return [tr.classList.contains('flash'), getComputedStyle(tr.querySelector('.justtag')).display, getComputedStyle(tr.cells[3]).boxShadow].join(' '); });
    ok(await look() === 'false none none', 'after 5 seconds and the fade: no yellow and no tag on their line (' + await look() + ')');
    await p.click('#live tr:not([data-c="KD4HZN"]) button.tv'); await p.waitForTimeout(500);   // the list is redrawn
    ok(await look() === 'false none none', 'a redraw does not bring the yellow back');
    // your own trivia tap says so at the top at once, and the list does not move
    ok(/was given a trivia point \(now 1\)/.test(await p.textContent('#syncnote')), 'your own trivia tap: note at the top (' + await p.textContent('#syncnote') + ')');
    // tapping the blue button again and again: one box, with the seconds really left, still one point
    const boxes = () => p.evaluate(() => [...document.querySelectorAll('#syncnote .sn')].map(x => x.textContent));
    for (let i = 0; i < 4; i++) { await p.click('#live tr[data-c="K4JLB"] button.tv'); await p.waitForTimeout(120); }
    const secs = x => parseInt((x[0] || '').replace(/^.*once\. ([0-9]+) seconds? left\.$/, '$1'), 10);
    const b1 = await boxes(); await p.waitForTimeout(1500); const b2 = await boxes();
    ok(b1.length === 1 && b2.length === 1 && secs(b1) > 8 && secs(b1) <= 15 && secs(b2) < secs(b1), 'four more taps on the blue button: one box, and the seconds count down (' + b1.join(' | ') + ' / ' + b2.join(' | ') + ')');
    ok(await p.textContent('#live tr[data-c="K4JLB"] button.tv b') === '1', 'and still 1 point');
    await p.waitForTimeout(6000);
    const at = () => p.evaluate(() => Math.round(document.querySelector('#live table').getBoundingClientRect().top + scrollY));
    const top0 = await at(), quick = await p.evaluate(() => { const b = [...document.querySelectorAll('#live button.tv:not(.recent)')][0]; b.click(); const n = document.getElementById('syncnote'); return !n.hidden && /trivia point/.test(n.textContent); });
    ok(quick, 'the note is there in the same instant as the tap');
    ok(await at() === top0, 'the list does not move when a note shows');
    // yellow and blue together, on a computer and on a phone scrolled down: never over each other
    await p.waitForTimeout(6200);
    await ph.evaluate(() => { document.body.style.paddingBottom = '3000px'; scrollTo(0, 2000); });
    fs.appendFileSync(ev, `${Math.floor(Date.now() / 1000)} J 3999112\n`); fs.appendFileSync(nm, '3999112|KD4BTH\n');
    await waitShown(ph); await ph.evaluate(() => document.querySelector('#live button.tvm:not(:disabled)').click()); await p.waitForTimeout(500);
    // 0.8.29: on a computer two at once stand side by side in the net box, over the net's name, and cover nothing under it
    const inBox = q => q.evaluate(() => { const r = [...document.querySelectorAll('#syncnote .sn, #joined')].map(x => x.getBoundingClientRect()), low = document.querySelector('.pair').getBoundingClientRect().top; return r.length >= 2 && r.every(x => x.height > 10 && x.bottom <= low) && r.every((x, i) => r.every((y, j) => i === j || x.right <= y.left || y.right <= x.left)); });
    ok(await inBox(p), 'computer: yellow and blue at once stand side by side, Trivia leaders and Chat stay free');
    const apart = q => q.evaluate(() => { const y = document.getElementById('joined').getBoundingClientRect(), b = document.getElementById('syncnote').getBoundingClientRect(); return y.height > 10 && b.height > 10 && b.top >= y.bottom && y.top >= 0 && b.bottom < innerHeight; });
    ok(await apart(ph), 'phone scrolled down: yellow and blue notes at the same time do not cover each other');
    ok(await at() === top0, 'two notes at once: the list still does not move');
    await ph.evaluate(() => { document.body.style.paddingBottom = ''; scrollTo(0, 0); });

    // tapping Check in ends the yellow at once, also when they came on a moment ago
    await p.evaluate(() => { const b = document.querySelector('#joined button.go'); if (b) b.click(); });
    await p.click('#live tr[data-c="KD4HZN"] button.ci'); await p.waitForTimeout(500);
    await p.waitForTimeout(300);
    ok(await p.evaluate(() => { const tr = document.querySelector('#live tr[data-c="KD4HZN"]'); return !!tr && !tr.classList.contains('flash') && getComputedStyle(tr.cells[3]).boxShadow === 'none' && tr.classList.contains('isci'); }), 'after Check in: line no longer yellow, checked in');

    // 0.8.19: two stations close together: stacked, each keeps its own 5 seconds (this screen refreshes every second)
    const ctx = await browser.newContext({ viewport: { width: 1440, height: 800 } });
    await ctx.addInitScript(() => { const si = window.setInterval; window.setInterval = (f, ms, ...a) => si(f, ms === 10000 ? 1000 : ms, ...a); });
    const q = await ctx.newPage();
    await q.goto(url); await q.fill('input[name=pw]', 'test-pw');
    await Promise.all([q.waitForNavigation(), q.click('button:has-text("Log in")')]);
    await q.waitForTimeout(1500);
    const lines = () => q.evaluate(() => [...document.querySelectorAll('#joined > span')].map(x => x.querySelector('b').textContent).join(' '));
    fs.appendFileSync(ev, `${Math.floor(Date.now() / 1000)} J 3888222\n`); fs.appendFileSync(nm, '3888222|KJ4ABC\n');
    await waitShown(q);
    await q.waitForTimeout(1500);
    fs.appendFileSync(ev, `${Math.floor(Date.now() / 1000)} J 2345\n`); fs.appendFileSync(nm, '2345|N4NEW\n');
    let two = '';
    for (let i = 0; i < 20 && !/KJ4ABC N4NEW/.test(two); i++) { await q.waitForTimeout(250); two = await lines(); }
    if (process.env.SHOTS) await q.screenshot({ path: process.env.SHOTS + '/joined-two.png', clip: { x: 0, y: 0, width: 1440, height: 260 } });
    ok(/KJ4ABC N4NEW/.test(two), 'two connect close together: both shown (' + two + ')');
    ok(await q.evaluate(() => { const s = document.querySelectorAll('#joined > span'); return s.length === 2 && (s[1].getBoundingClientRect().left >= s[0].getBoundingClientRect().right || s[1].getBoundingClientRect().top >= s[0].getBoundingClientRect().bottom - 1); }), 'they do not cover each other');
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
    await r.click('form.box.rf button'); await r.waitForTimeout(700);   // RF Add reloads the page
    await r.waitForTimeout(400);
    ok(/KK4RLD just connected/.test(await shown(r)), 'connected just before an RF Add: notice shows after the reload');
    await r.waitForTimeout(5300);
    await r.reload(); await r.waitForTimeout(400);
    ok(await shown(r) === '', 'reload again: not announced a second time');
    fs.appendFileSync(ev, `${Math.floor(Date.now() / 1000)} J 2468\n`); fs.appendFileSync(nm, '2468|W4CHK\n');
    await r.click('#live tr[data-c="N4AA"] button.ci'); await r.waitForTimeout(500);   // tap Out on a line
    await r.waitForTimeout(400);
    ok(/W4CHK just connected/.test(await shown(r)), 'connected just before a tap on Out: notice shows after the reload');

    // 0.8.29: a call sign that already has another link on (W7LNK's node 612345) comes on with a phone app, leaves, and comes on again
    const T = () => Math.floor(Date.now() / 1000);
    for (const n of ['first', 'second']) {
      fs.appendFileSync(ev, `${T()} J W7LNK-W\n`); await q.waitForTimeout(1000);
      ok(/W7LNK/.test(await shown(q)) && await q.evaluate(() => document.querySelector('#live tr[data-c="W7LNK"]').classList.contains('flash')), n + ' time on with a second link: notice at the top and yellow line');
      await q.waitForTimeout(5500);
      fs.appendFileSync(ev, `${T()} L W7LNK-W\n`); await q.waitForTimeout(1200);
      ok(await shown(q) === '', 'when that link leaves: no notice');
      ok(await q.evaluate(() => { const r = document.querySelector('#live tr[data-c="W7LNK"]'); return r.cells[5].textContent === '612345' && /^Check in/.test(r.cells[1].textContent.trim()); }), 'and "web" is off the line; still on with the other node, so not Left');
    }
    // 0.8.29: every link gone: a red Left, checked in or not; back on = back to normal; a tap still checks them in
    const btn = c => q.evaluate(c => { const b = document.querySelector('#live tr[data-c="' + c + '"] button.ci'); return b.textContent + ' ' + getComputedStyle(b).backgroundColor; }, c);
    fs.appendFileSync(ev, `${T()} L 612345\n${T()} L 3999111\n`); await q.waitForTimeout(1200);
    ok(await btn('W7LNK') === 'Lefttap = check in rgb(176, 48, 48)', 'left, was not checked in: red Left (' + await btn('W7LNK') + ')');
    ok(await btn('KD4HZN') === 'Left\u2713 checked in rgb(176, 48, 48)', 'left, was checked in: red Left (' + await btn('KD4HZN') + ')');
    const calls = () => q.evaluate(() => [...document.querySelectorAll('#live tr[data-c]')].map(r => r.dataset.c));
    const low = await calls(), gone = await q.evaluate(() => [...document.querySelectorAll('#live tr[data-c]')].map(r => r.querySelector('button.gone') ? 'x' : '-').join(''));
    ok(low.includes('W7LNK') && low.includes('KD4HZN') && /^-+x+$/.test(gone), 'who has left is still on the list, at the bottom (' + gone + ')');
    const cnt = () => q.evaluate(() => document.querySelector('#live .count b').textContent);
    const c0 = await cnt();
    fs.appendFileSync(ev, `${T()} J 3999111\n`); await q.waitForTimeout(1200);
    ok(/^\u2713 In/.test(await btn('KD4HZN')) && await cnt() === c0, 'back on: the green check again, counted all along');
    ok((await calls()).indexOf('KD4HZN') < (await calls()).indexOf('W7LNK'), 'and back in their place, above who has left');
    ok(/KD4HZN/.test(await shown(q)) && await q.evaluate(() => { const r = document.querySelector('#live tr[data-c="KD4HZN"]'); return r.classList.contains('flash') && /Just in(?!:)/.test(r.textContent); }), 'a checked-in station that left and comes back: a new arrival again, notice and yellow line');
    // checked out while linked, then gone (ChatGPT's finding): Left too, at the bottom; back on = Out again
    await q.click('#live tr[data-c="KD4HZN"] button.ci'); await q.waitForTimeout(700);
    ok(/^Out/.test(await btn('KD4HZN')), 'checked out while still linked: Out');
    fs.appendFileSync(ev, `${T()} L 3999111\n`); await q.waitForTimeout(1200);
    ok(await btn('KD4HZN') === 'Leftchecked out rgb(176, 48, 48)' && (await calls()).pop() === 'KD4HZN', 'then the link is gone: red Left, at the very bottom (' + await btn('KD4HZN') + ')');
    await q.waitForTimeout(4500); fs.appendFileSync(ev, `${T()} J 3999111\n`); await q.waitForTimeout(1200);
    ok(/^Out/.test(await btn('KD4HZN')) && /KD4HZN/.test(await shown(q)), 'back on: Out again as it was, with the notice');
    await q.click('#live tr[data-c="W7LNK"] button.ci'); await q.waitForTimeout(700);
    ok(/checked in/.test(await btn('W7LNK')) && +await cnt() === +c0 + 1, 'tapping Left checks them in (' + await btn('W7LNK') + ')');
    // 0.8.30: checked in, one node on all along, then the phone app comes on too: notice and yellow all the same (Jerry's live test)
    fs.appendFileSync(ev, `${T()} J 612345\n`); await q.waitForTimeout(8000);
    ok(/^\u2713/.test(await btn('W7LNK')) && await shown(q) === '', 'checked in, on with one node, notice over');
    fs.appendFileSync(ev, `${T()} J W7LNK-W\n`); await q.waitForTimeout(1000);
    ok(/W7LNK.*just connected.*web/.test(await shown(q)) && await q.evaluate(() => document.querySelector('#live tr[data-c="W7LNK"]').classList.contains('flash')) && /^\u2713/.test(await btn('W7LNK')), 'checked in and on already, a second connection comes on: notice and yellow line, still checked in');
    await q.waitForTimeout(5500);
    fs.appendFileSync(ev, `${T()} J 3666777\n`); fs.appendFileSync(nm, '3666777|KF4NOW\n'); await q.waitForTimeout(900);
    const fl = () => q.evaluate(() => document.querySelector('#live tr[data-c="KF4NOW"]').classList.contains('flash'));
    const f0 = await fl(); await q.click('#live tr[data-c="KF4NOW"] button.ci'); await q.waitForTimeout(900);
    ok(f0 && !await fl(), 'checked in while still yellow: the yellow ends, also after the list is redrawn');
    await q.waitForTimeout(5000);
    // the page is behind another window: the notice waits until someone looks
    const hide = h => q.evaluate(h => { Object.defineProperty(document, 'hidden', { value: h, configurable: true }); document.dispatchEvent(new Event('visibilitychange')); }, h);
    await hide(true); fs.appendFileSync(ev, `${T()} J 3777888\n`); fs.appendFileSync(nm, '3777888|KE4HID\n'); await q.waitForTimeout(7000);
    ok(await shown(q) === '', 'page not in front: the notice is not used up');
    await hide(false); await q.waitForTimeout(100);
    ok(/KE4HID just connected/.test(await shown(q)), 'page in front again: the notice shows');
  } catch (e) { console.log('FAIL ' + e.message); fail = 1; }
  await browser.close(); srv.kill(); fs.rmSync(T, { recursive: true, force: true });
  console.log(fail ? '\nSome notice tests FAILED.' : '\nAll notice tests passed.');
  process.exit(fail);
})();
