// Tests the 0.8.24 page fixes in a real browser against a temp copy of the pages: the phone's list stays
// slid sideways, the page follows a new line when its name comes in, and the "Not updating" note.
// Needs php and Playwright (Chromium). Never goes online, changes nothing on the machine. About 45 seconds.
//   node tests/test-0824-browser.js            (add a folder name to save pictures there)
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
const ID = '20261217-190000', now = Math.floor(Date.now() / 1000), file = `${base}/nets/${ID}.json`, shots = process.argv[2];
fs.writeFileSync(file, JSON.stringify({ id: ID, name: '2 CENT NET', node: '684973', netcontrol: 'K4JLB', start: now - 600, edits: {},
  walkins: Array.from({ length: 30 }, (_, i) => ({ call: 'KB' + (i + 10) + 'XYZ'.slice(i % 2), name: 'Mike Patterson', loc: 'Varnville, SC', note: '', via: 'RF', time: now - 600, lk: 1 })) }));
fs.writeFileSync(`${base}/nets/active`, `${ID} 684973\n`);
const port = 18000 + Math.floor(Math.random() * 2000);
const srv = spawn('php', ['-d', `session.save_path=${T}/sess`, '-S', `127.0.0.1:${port}`, '-t', path.join(T, 'root')], { stdio: 'ignore', env: { ...process.env, PHP_CLI_SERVER_WORKERS: '12' } });
const url = `http://127.0.0.1:${port}/net-logger/`;
let fail = 0;
const ok = (good, what) => { console.log((good ? 'ok   ' : 'FAIL ') + what); if (!good) fail = 1; };
async function login(browser, width) {
  const p = await (await browser.newContext({ viewport: { width, height: 800 } })).newPage();
  p.on('pageerror', e => ok(false, 'page error: ' + e.message));
  await p.goto(url); await p.fill('input[name=pw]', 'test-pw');
  await Promise.all([p.waitForNavigation(), p.click('button:has-text("Log in")')]);
  return p;
}
const slid = p => p.evaluate(() => document.querySelector('table.live').scrollLeft);
const slide = p => p.evaluate(() => { document.querySelector('table.live').scrollLeft = 300; });
const table = p => p.waitForResponse(async r => r.url().includes('part=sync') && r.ok() && (await r.text()).includes('"full"'), { timeout: 25000 }).then(() => p.waitForTimeout(300));
const note = p => p.$eval('#offnote', n => n.hidden ? '' : n.textContent);
// adds a call sign, gives its line a name (as the online lookup would) and says where the line is after the refresh
async function add(p, call, touch) {
  await p.fill('form.box.rf input[name=call]', call);
  await p.click('form.box.rf button'); await p.waitForTimeout(700);
  await p.waitForTimeout(500);
  if (touch) await p.keyboard.press('K');
  const n = JSON.parse(fs.readFileSync(file)); n.walkins.find(w => w.call === call).name = 'Aaron ' + call; n.sv++; fs.writeFileSync(file, JSON.stringify(n));
  const y = await p.evaluate(() => scrollY); await table(p);
  return p.evaluate(([c, y]) => { const r = document.querySelector(`#live tr[data-c="${c}"]`), b = r.getBoundingClientRect(); return { line: r.rowIndex, seen: b.top >= 0 && b.bottom <= innerHeight, lit: r.classList.contains('gohere'), moved: scrollY !== y }; }, [call, y]);
}
(async () => {
  await new Promise(r => setTimeout(r, 600));
  const browser = await chromium.launch();
  try {
    const ph = await login(browser, 390), pc = await login(browser, 1300);
    await slide(ph);
    await ph.evaluate(() => document.querySelector('button.tv').click()); await table(ph);
    ok(await slid(ph) === 300, 'phone: the list stays slid after a trivia tap');
    await table(ph);
    ok(await slid(ph) === 300, 'phone: the list stays slid after the next list');

    const a = await add(pc, 'W1NEW', false);
    ok(a.line === 1 && a.seen && a.lit, 'new call sign gets its name and moves to line 1: the page follows and lights it');
    const b = await add(pc, 'W2NEW', true);
    ok(b.line === 2 && !b.moved, 'someone is typing the next call sign: the page does not move');

    ok(await note(pc) === '' && await note(ph) === '', 'node answers: no "Not updating" note');
    await ph.evaluate(() => scrollTo(0, 900));
    for (const p of [pc, ph]) await p.route('**/*part=*', r => r.abort());
    await pc.waitForTimeout(8000);
    ok(await note(pc) === '', 'one missed answer: no note yet');
    await pc.waitForTimeout(17000);
    ok(/^Not updating: this page cannot reach the node\. The list is from .+\. It keeps trying\.$/.test(await note(pc)), 'no answer for 15 seconds: ' + await note(pc));
    ok(await ph.$eval('#offnote', n => { const b = n.getBoundingClientRect(); return !n.hidden && b.top >= 0 && b.bottom < innerHeight && b.left >= 0 && b.right <= innerWidth; }), 'phone, scrolled down: the note is on the screen');
    if (shots) { await pc.evaluate(() => scrollTo(0, 0)); await pc.waitForTimeout(200); await pc.screenshot({ path: shots + '/0.8.24-not-updating-computer.png' }); await ph.screenshot({ path: shots + '/0.8.24-not-updating-phone.png' }); }
    await pc.unroute('**/*part=*'); await table(pc);
    ok(await note(pc) === '', 'the node answers again: the note goes away');
  } finally { await browser.close(); srv.kill(); fs.rmSync(T, { recursive: true, force: true }); }
  console.log(fail ? 'Some 0.8.24 browser tests FAILED.' : 'All 0.8.24 browser tests passed.');
  process.exit(fail);
})().catch(e => { console.error(e); srv.kill(); process.exit(1); });
