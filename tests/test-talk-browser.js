// Tests the 0.8.22 "who is talking" marks in a real browser against a temp copy of the pages.
// Needs php and Playwright (Chromium). Never goes online, changes nothing on the machine.
//   node tests/test-talk-browser.js
const { chromium } = require('playwright');
const { execFileSync, spawn } = require('child_process');
const fs = require('fs'), os = require('os'), path = require('path');

const T = fs.mkdtempSync(path.join(os.tmpdir(), 'nltalk-'));
const web = path.join(T, 'root', 'net-logger'), base = path.join(T, 'base');
for (const d of [web, base + '/nets', base + '/live', base + '/lookup', T + '/sess']) fs.mkdirSync(d, { recursive: true });
const src = path.join(__dirname, '..', 'src', 'web');
for (const f of fs.readdirSync(src)) fs.copyFileSync(path.join(src, f), path.join(web, f));
fs.writeFileSync(web + '/common.php', fs.readFileSync(web + '/common.php', 'utf8')
  .replace("const NL_BASE  = '/var/lib/net-logger';", `const NL_BASE  = '${base}';`)
  .replace("const NL_CONF  = '/etc/net-logger.conf';", `const NL_CONF  = '${T}/net-logger.conf';`)
  .replace('@VERSION@', '9.9.9'));
fs.writeFileSync(T + '/net-logger.conf', 'NODES="684973"\nLOOKUP="off"\n');
fs.writeFileSync(base + '/access.hash', execFileSync('php', ['-r', 'echo password_hash("test-pw", PASSWORD_DEFAULT);']));
const ID = '20261218-190000', now = Math.floor(Date.now() / 1000);
const walk = [];
for (let i = 0; i < 25; i++) walk.push({ call: 'W' + (i + 1) + 'AA', name: 'Al' + String.fromCharCode(65 + i), loc: '', note: '', via: 'RF', time: now - 500 + i, lk: 1 });
fs.writeFileSync(`${base}/nets/${ID}.json`, JSON.stringify({ id: ID, name: '2 CENT NET', node: '684973', netcontrol: 'K4JLB', start: now - 600, edits: {}, walkins: walk }));
fs.writeFileSync(`${base}/nets/active`, `${ID} 684973\n`);
fs.writeFileSync(`${base}/live/${ID}.events`, `${now - 300} J 612345\n${now - 300} J 3999111\n${now - 300} J K4JLB-W\n`);
fs.writeFileSync(`${base}/live/${ID}.names`, '612345|ZZ9LNK\n3999111|KD4HZN\n');
const tk = `${base}/live/${ID}.talk`;
const talkNow = (...k) => fs.writeFileSync(tk, `${Math.floor(Date.now() / 1000)} 0${k.map(x => ' ' + x).join('')}\n`);

const port = 18000 + Math.floor(Math.random() * 2000);
const srv = spawn('php', ['-d', `session.save_path=${T}/sess`, '-S', `127.0.0.1:${port}`, '-t', path.join(T, 'root')], { stdio: 'ignore', env: { ...process.env, PHP_CLI_SERVER_WORKERS: '12' } });
const url = `http://127.0.0.1:${port}/net-logger/`;
let fail = 0;
const ok = (good, what) => { console.log((good ? 'ok   ' : 'FAIL ') + what); if (!good) fail = 1; };

(async () => {
  await new Promise(r => setTimeout(r, 600));
  const browser = await chromium.launch();
  try {
    const ctx = await browser.newContext({ viewport: { width: 1440, height: 700 } });
    const p = await ctx.newPage();
    await p.goto(url); await p.fill('input[name=pw]', 'test-pw');
    await Promise.all([p.waitForNavigation(), p.click('button:has-text("Log in")')]);
    const bar = () => p.evaluate(() => { const b = document.getElementById('talknow'); return b && !b.hidden ? b.textContent : ''; });
    const row = c => p.evaluate(c => { const tr = document.querySelector(`#live tr[data-c="${c}"]`); return tr ? tr.className + (tr.querySelector('.talktag') ? ' TAG' : '') : ''; }, c);
    const inView = c => p.evaluate(c => { const r = document.querySelector(`#live tr[data-c="${c}"]`).getBoundingClientRect(); return r.top >= 0 && r.bottom <= innerHeight; }, c);
    await p.waitForTimeout(1500);
    ok(await bar() === '', 'nobody talking: no bar');

    // a station linked straight to the node keys up; nobody touched the page for 5 seconds
    await p.waitForTimeout(4000);
    ok(!(await inView('ZZ9LNK')), 'their line is off the screen to start with');
    talkNow('612345');
    await p.waitForTimeout(2200);
    ok(/talking.*TAG/.test(await row('ZZ9LNK')), 'their line is green with a Talking tag');
    ok(await inView('ZZ9LNK'), 'page went to their line (nobody touching it)');
    ok(!/talking/.test(await row('KD4HZN')), 'another linked station not talking: no mark');
    ok(await bar() === '', '0.8.23: no green bar at the top');
    const keep1 = setInterval(() => talkNow('612345'), 1000);
    ok(await p.evaluate(() => { const td = document.querySelector('#live tr[data-c="ZZ9LNK"] td:nth-child(3)'); return getComputedStyle(td).backgroundColor === 'rgb(189, 236, 204)'; }), 'green at first');
    await p.waitForTimeout(5500); clearInterval(keep1);
    ok(!/talking/.test(await row('ZZ9LNK')), 'still talking, but after 5 seconds (and the fade) the green is gone');

    // unkeys: marks go away
    talkNow(); await p.waitForTimeout(2200);
    ok(!/talking/.test(await row('ZZ9LNK')), 'unkeyed: no green line');

    // the page was just touched: mark shown, but the page does not move
    await p.evaluate(() => scrollTo(0, 0)); await p.mouse.click(5, 300);
    talkNow('3999111'); await p.waitForTimeout(2000);
    ok(/talking/.test(await row('KD4HZN')), 'EchoLink station talking: their line is green');
    ok(await p.evaluate(() => scrollY) === 0, 'page touched in the last 5 seconds: it does not move');

    // the list redraws when something changes: the mark stays on
    const keep = setInterval(() => talkNow('3999111'), 1000);
    const nf = fs.readdirSync(base + '/nets').filter(f => /^[0-9-]+\.json$/.test(f))[0], nj = JSON.parse(fs.readFileSync(`${base}/nets/${nf}`)); nj.sv = (nj.sv || 0) + 1;
    setTimeout(() => fs.writeFileSync(`${base}/nets/${nf}`, JSON.stringify(nj)), 300);
    await p.waitForResponse(async r => r.url().includes('part=sync') && r.ok() && (await r.text()).includes('"full"'), { timeout: 25000 }); await p.waitForTimeout(300);
    clearInterval(keep);
    ok(/talking.*TAG/.test(await row('KD4HZN')), 'mark kept after the list redraws');

    // the logger stopped (old answer): nobody shown
    fs.writeFileSync(tk, `${Math.floor(Date.now() / 1000) - 60} 0 3999111\n`); await p.waitForTimeout(2200);
    ok(!/talking/.test(await row('KD4HZN')), 'old answer (logger stopped): nobody shown');

    // switched off: marks still shown, no jump
    await p.click('#tgobtn');
    ok(/Go to who is talking: Off/.test(await p.textContent('.box.settings')), 'switch turns off');
    talkNow(); await p.waitForTimeout(1500); await p.evaluate(() => scrollTo(0, 0)); await p.waitForTimeout(5500);
    talkNow('612345'); await p.waitForTimeout(2200);
    ok(/talking/.test(await row('ZZ9LNK')) && await p.evaluate(() => scrollY) === 0, 'switched off: line green, page does not move');
    await p.reload(); await p.waitForTimeout(300);
    ok(/Go to who is talking: Off/.test(await p.textContent('.box.settings')), 'switch kept after reload');

    // 0.8.30: net control's own line goes green, but the page stays where it is (the switch is on again)
    await p.click('#tgobtn'); talkNow(); await p.waitForTimeout(1500); await p.evaluate(() => scrollTo(0, 0)); await p.waitForTimeout(5500);
    ok(!(await inView('K4JLB')), 'net control\'s line is off the screen');
    talkNow('K4JLB-W'); await p.waitForTimeout(2200);
    ok(/talking/.test(await row('K4JLB')) && await p.evaluate(() => scrollY) === 0, 'net control keys up: line green, page does not move');
    talkNow('K4JLB-W', '612345'); await p.waitForTimeout(2200);
    ok(await inView('ZZ9LNK'), 'someone else keys up: the page still goes to them');
    const nc = o => execFileSync('php', ['-r', 'include $argv[1]; echo nl_nc_call(json_decode($argv[2], true));', web + '/common.php', JSON.stringify(o)]).toString();
    fs.writeFileSync(base + '/lookup/astdb.txt', '684972|K4JLB|Hub|Town\n');
    ok(nc({ netcontrol: 'JERRY K4JLB' }) === 'K4JLB' && nc({ netcontrol: '', node: '684972' }) === 'K4JLB' && nc({ netcontrol: '', node: '5' }) === '', 'net control left empty: the node\'s own call sign');

    // not logged in: the talk answer is not given
    const ctx2 = await browser.newContext(); const q = await ctx2.newPage();
    const res = await q.goto(url + '?part=talk');
    ok(!/"k"/.test(await res.text()), 'not logged in: nothing about who is talking');
  } catch (e) { console.log('FAIL ' + e.message); fail = 1; }
  await browser.close(); srv.kill(); fs.rmSync(T, { recursive: true, force: true });
  console.log(fail ? '\nSome talking tests FAILED.' : '\nAll talking tests passed.');
  process.exit(fail);
})();
