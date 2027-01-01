// Tests 0.8.3: every line of the list is one line (computer), the list slides sideways on a phone,
// and after an RF Add the page jumps to that station's line with the cursor still in the RF box.
// Needs php and Playwright (Chromium). Never goes online, changes nothing on the machine.
//   node tests/test-one-line-browser.js
const { chromium } = require('playwright');
const { execFileSync, spawn } = require('child_process');
const fs = require('fs'), os = require('os'), path = require('path');

const T = fs.mkdtempSync(path.join(os.tmpdir(), 'nloneline-'));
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
  walkins: Array.from({ length: 30 }, (_, i) => ({ call: 'KB' + (i + 10) + 'XYZ', name: 'Michael D Patterson', loc: 'Varnville, South Carolina', note: '', via: 'RF', time: now - 600, wait: i % 2 === 0, lk: 1 })) }));
fs.writeFileSync(`${base}/nets/active`, `${ID} 684973\n`);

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
(async () => {
  await new Promise(r => setTimeout(r, 600));
  const browser = await chromium.launch();
  try {
    // computer: every cell of every row is one line high (the row's height is the button's, text does not wrap)
    const p = await login(browser, 1250);
    const wrapped = await p.evaluate(() => {
      let n = 0;
      document.querySelectorAll('#live table.live tbody td').forEach(td => {
        if (td.querySelector('button, form')) return;
        if (td.classList.contains('endc')) return;   // 0.8.12: name above the call sign at the right end, two small lines on purpose
        const lh = parseFloat(getComputedStyle(td).lineHeight) || 22;
        const r = document.createRange(); r.selectNodeContents(td);
        if (td.textContent.trim() && r.getBoundingClientRect().height > lh * 1.5) n++;
      });
      return n;
    });
    ok(wrapped === 0, 'computer: no name, town or time wraps onto two lines (' + wrapped + ' wrapped)');
    const nm = await p.evaluate(() => [...new Set([...document.querySelectorAll('#live tbody tr')].map(r => { const c = getComputedStyle(r.children[3]); return c.color + ' ' + c.fontWeight; }))]);
    ok(nm.length === 1, 'names look the same on white and gray lines (' + nm.join(' / ') + ')');
    const fits = await p.evaluate(() => document.querySelector('table.live').getBoundingClientRect().right <= document.documentElement.clientWidth);
    ok(fits, 'computer: the list fits on the page');
    const btnH = await p.evaluate(() => document.querySelector('table.live button.ci small') && getComputedStyle(document.querySelector('table.live button.ci small')).display);
    ok(btnH === 'block', 'Check in button keeps "out now" underneath (same size as before)');

    const side = await p.evaluate(() => {
      const a = document.querySelector('form.box.rf').getBoundingClientRect(), b = document.querySelector('.findbox').getBoundingClientRect();
      return { same: Math.abs(a.top - b.top) < 2 && a.right <= b.left, narrow: document.querySelector('form.box.rf input[name=call]').getBoundingClientRect().width < 300 };
    });
    ok(side.same, 'computer: RF check-in on the left, Search on the right');
    ok(await p.evaluate(() => { const b = document.querySelector('.findbox').getBoundingClientRect(), t = document.querySelector('#trivbox').getBoundingClientRect(), r = document.querySelector('form.box.rf').getBoundingClientRect();
      return Math.abs(t.top - b.top) < 2 && t.left >= b.right && b.width < r.width * 0.7; }), 'computer: Trivia leaders right beside Search, Search about half as wide');
    ok(side.narrow, 'computer: the RF call sign box is not the whole page wide');

    // 0.8.31: JLB is not a call sign: not sent, the box shakes and is red, the typing stays and is marked
    let posts = 0; p.on('request', r => { if (r.method() === 'POST' && /do=walkin/.test(r.postData() || '')) posts++; });
    const rfb = 'form.box.rf input[name=call]', rows = await p.locator('#live tr[data-c]').count();
    await p.fill(rfb, 'jlb');
    await p.press(rfb, 'Enter');
    const nc = await p.evaluate(s => { const b = document.querySelector(s); return { v: b.value, sel: b.selectionEnd - b.selectionStart, foc: document.activeElement === b, an: getComputedStyle(b).animationName, red: b.classList.contains('nocall') }; }, rfb);
    ok(nc.v === 'jlb' && nc.sel === 3 && nc.foc && nc.an === 'nocall' && nc.red, 'JLB: the box shakes, turns red and keeps the typing (' + JSON.stringify(nc) + ')');
    ok(/JLB is not a full call sign/.test(await p.textContent('#syncnote')), 'JLB: a note says why');
    if (process.env.SHOT) { await p.waitForTimeout(600); await p.screenshot({ path: process.env.SHOT }); }
    await p.waitForTimeout(500);
    ok(posts === 0 && await p.locator('#live tr[data-c]').count() === rows, 'JLB: nothing is sent or added');
    await p.type(rfb, 'K');
    ok(!await p.evaluate(s => document.querySelector(s).classList.contains('nocall'), rfb), 'the red goes away when typing again');

    // 0.8.32: a portable call sign is taken, and typed again without the prefix it is the same line
    await p.fill(rfb, 'vp9/k9zzz'); await p.press(rfb, 'Enter');
    await p.waitForSelector('#live tr[data-c="VP9/K9ZZZ"]', { timeout: 8000 });
    await p.fill(rfb, 'k9zzz'); await p.press(rfb, 'Enter');
    await p.waitForFunction(() => /K9ZZZ was already checked in/.test(document.querySelector('#syncnote').textContent), null, { timeout: 8000 });
    ok(await p.locator('#live tr[data-c*="K9ZZZ"]').count() === 1, 'VP9/K9ZZZ and K9ZZZ: one line');
    await p.waitForTimeout(2200);

    // RF Add: jumps to the new line, lights it up, cursor still in the RF box
    await p.fill('form.box.rf input[name=call]', 'w1aw');
    await p.click('form.box.rf button'); await p.waitForTimeout(700);
    await p.waitForTimeout(300);
    const st = await p.evaluate(() => {
      const tr = document.querySelector('#live tr[data-c="W1AW"]'), r = tr && tr.getBoundingClientRect();
      return { lit: !!tr && tr.classList.contains('gohere'), seen: !!r && r.top >= 0 && r.bottom <= innerHeight, y: scrollY,
               focus: document.activeElement && document.activeElement.name === 'call' && !!document.activeElement.closest('form.box.rf'),
               url: location.search };
    });
    ok(st.lit, 'RF Add: the new line is lit up');
    ok(st.seen && st.y > 0, 'RF Add: the page went down to the new line');
    ok(st.focus, 'RF Add: the cursor is still in the RF box');
    ok(!st.url.includes('go='), 'RF Add: a reload does not jump again');
    await p.waitForTimeout(2300);
    ok(!(await p.evaluate(() => !!document.querySelector('#live tr.gohere'))), 'the light goes off after about 2 seconds');

    // already on the list (checked in): still jumps to its line
    await p.fill('form.box.rf input[name=call]', 'W1AW');
    await p.click('form.box.rf button'); await p.waitForTimeout(700);
    await p.waitForTimeout(300);
    ok(await p.evaluate(() => { const tr = document.querySelector('#live tr[data-c="W1AW"]'); return !!tr && tr.classList.contains('gohere'); }), 'already on the list: jumps to its line too');
    ok((await p.$$('#live tr[data-c="W1AW"]')).length === 1, 'still one line for the call sign');
    await p.context().close();

    // phone: the list slides sideways inside itself; the page does not
    const q = await login(browser, 400);
    const ph = await q.evaluate(() => {
      const t = document.querySelector('table.live');
      return { inner: t.scrollWidth > t.clientWidth, page: document.documentElement.scrollWidth <= innerWidth + 1 };
    });
    ok(ph.inner, 'phone: the list slides sideways');
    ok(ph.page, 'phone: the rest of the page stays put');
    ok(await q.evaluate(() => document.querySelector('.findbox').getBoundingClientRect().top > document.querySelector('form.box.rf').getBoundingClientRect().bottom), 'phone: Search is under RF check-in');
  } catch (e) { ok(false, 'error: ' + e.message); }
  await browser.close();
  srv.kill();
  fs.rmSync(T, { recursive: true, force: true });
  console.log(fail ? '\nSOME ONE-LINE TESTS FAILED.' : '\nAll one-line tests passed.');
  process.exit(fail);
})();
