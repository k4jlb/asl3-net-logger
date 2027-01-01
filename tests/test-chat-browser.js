// Tests the Chat box (0.8.28) with two real browsers, a computer and a phone.
// Needs php and Playwright (Chromium). Never goes online, changes nothing on the machine.
//   node tests/test-chat-browser.js        (SHOT=/some/folder/name also saves pictures)
const { chromium } = require('playwright');
const { execFileSync, spawn } = require('child_process');
const fs = require('fs'), os = require('os'), path = require('path');
const T = fs.mkdtempSync(path.join(os.tmpdir(), 'nlchat-'));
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
const ID = '20261210-190000', now = Math.floor(Date.now() / 1000), netf = `${base}/nets/${ID}.json`, chatf = `${base}/nets/${ID}.chat`;
fs.writeFileSync(netf, JSON.stringify({ id: ID, name: 'Chat Net', node: '684973', netcontrol: 'K4JLB', start: now - 600, edits: {},
  walkins: Array.from({ length: 25 }, (_, i) => ({ call: 'KB1W' + String.fromCharCode(65 + i, 65), name: 'Wade ' + i, loc: 'Here', note: '', via: 'RF', time: now - 600, wait: true, lk: 1 })) }));
fs.writeFileSync(`${base}/nets/active`, `${ID} 684973\n`);
const port = 18000 + Math.floor(Math.random() * 2000);
const srv = spawn('php', ['-d', `session.save_path=${T}/sess`, '-S', `127.0.0.1:${port}`, '-t', path.join(T, 'root')], { stdio: 'ignore', env: { ...process.env, PHP_CLI_SERVER_WORKERS: '6' }, detached: true });
const url = `http://127.0.0.1:${port}/net-logger/`;
let fail = 0;
const ok = (good, what) => { console.log((good ? 'ok   ' : 'FAIL ') + what); if (!good) fail = 1; };
const errs = [];
async function login(browser, w, h) {
  const p = await (await browser.newContext({ viewport: { width: w, height: h } })).newPage();
  p.on('pageerror', e => errs.push(e.message)); p.on('dialog', d => d.accept());
  await p.goto(url); await p.fill('input[name=pw]', 'test-pw');
  await Promise.all([p.waitForNavigation(), p.click('button:has-text("Log in")')]);
  return p;
}
const till = (p, f, a, ms = 3000) => p.waitForFunction(f, a, { timeout: ms, polling: 50 }).then(() => true, () => false);
const has = (p, t, ms) => till(p, t => [...document.querySelectorAll('#chatmsgs p')].some(x => x.textContent.includes(t)), t, ms);
const say = async (p, t) => { await p.fill('#chatin', t); await p.press('#chatin', 'Enter'); };
const count = (p, t) => p.$$eval('#chatmsgs p', (x, t) => x.filter(e => e.textContent.includes(t)).length, t);
(async () => {
  await new Promise(r => setTimeout(r, 600));
  const browser = await chromium.launch(process.env.CHROME ? { executablePath: process.env.CHROME } : {});
  try {
    const a = await login(browser, 1280, 760);
    ok(await till(a, () => document.getElementById('chaton').textContent === 'Only this screen on'), 'alone: "Only this screen on"');
    const b = await login(browser, 390, 844);
    ok(await till(a, () => document.getElementById('chaton').textContent === '2 screens on') && await till(b, () => document.getElementById('chaton').textContent === '2 screens on'), 'both screens say "2 screens on"');
    const sv = JSON.parse(fs.readFileSync(netf)).sv || 0;
    await say(a, 'Jerry'); await say(b, 'Bubba');
    ok(await a.textContent('#chatwho') === 'Jerry' && !fs.existsSync(chatf), 'the name is asked first and is not sent as a message');
    let t = Date.now(); await say(a, 'Can you take the trivia tonight?');
    ok(await has(b, 'Jerry Can you take the trivia'), `message on the other screen after ${((Date.now() - t) / 1000).toFixed(1)} s, with the name`);
    ok(!!(await b.$('#chatmsgs p.new')), 'the very first message is highlighted too');
    await say(b, "Sure, I've got it."); ok(await has(a, "Bubba Sure, I've got it."), 'answer comes back');
    ok(await till(a, () => !!document.querySelector('#chatmsgs p.new')), 'a new message is highlighted');
    // 0.8.30: the other end in purple, the box flashes, Clear
    const col = (p, s) => p.$eval(s, e => getComputedStyle(e).color), cls = p => p.$eval('#chat', e => e.className);
    ok(await col(a, '#chatmsgs p:not(.me)') === 'rgb(74, 29, 128)' && await col(a, '#chatmsgs p.me') === 'rgb(16, 19, 26)', 'the other end writes in purple, your own is dark');
    ok(/ring/.test(await cls(a)) && await a.$eval('#chat', e => e.getAnimations().length > 0), 'a message came in: the box flashes');
    if (process.env.SHOT) await a.waitForTimeout(400);
    if (process.env.SHOT) for (const [p, n] of [[a, 'computer'], [b, 'phone']]) await p.screenshot({ path: `${process.env.SHOT}-${n}.png` });
    await a.click('#chatin'); ok(!/ring|unread/.test(await cls(a)), 'a tap in the box stops the flash');
    await say(a, 'my own'); await has(b, 'my own'); ok(!/ring|unread/.test(await cls(a)), 'your own message does not flash');
    await a.click('#chatclr');
    ok(await a.$$eval('#chatmsgs p', x => x.length) === 0 && !(await a.isVisible('#chatclr')) && await count(b, 'my own') === 1, 'Clear: empty here, still on the other screen');
    await a.reload(); await a.waitForTimeout(1500); ok(await a.$$eval('#chatmsgs p', x => x.length) === 0, 'still clear after a reload');
    await say(b, 'after the clear'); ok(await has(a, 'after the clear') && /unread/.test(await cls(a)) && await a.isVisible('#chatclr'), 'the next message shows and flashes');
    await say(a, '<img src=x onerror=alert(1)> & "x"'); ok(await has(b, '<img src=x onerror=alert(1)> & "x"') && !(await b.$('#chatmsgs img')), 'HTML in a message is only text');
    ok(await count(a, '<img') === 1, 'the sender sees it once');
    await b.evaluate(() => scrollTo(0, document.body.scrollHeight));
    await say(a, 'Earl leaves early'); ok(await till(b, () => (document.getElementById('chatpop') || {}).textContent === 'Jerry: Earl leaves early'), 'phone scrolled down: the message pops up at the top');
    if (process.env.SHOT) await b.screenshot({ path: `${process.env.SHOT}-phone-popup.png` });
    await b.click('#chatpop button'); ok(await till(b, () => { const r = document.getElementById('chat').getBoundingClientRect(); return r.top >= 0 && r.bottom <= innerHeight; }), 'a tap on it goes to the chat');
    ok((JSON.parse(fs.readFileSync(netf)).sv || 0) === sv, 'chat never saves or redraws the list');

    // the answer to a message gets lost: it is sent again, and is there only once
    let lost = 0;
    await a.route('**/chat.php', async r => { if (r.request().method() === 'POST' && !lost++) { await r.fetch(); await r.abort(); } else await r.continue(); });
    await say(a, 'only once'); await say(a, 'and then this');
    ok(await has(b, 'and then this', 8000) && await count(b, 'only once') === 1, 'lost answer: sent again, counted once, order kept');
    await a.waitForTimeout(300); ok(await count(a, 'only once') === 1 && !(await a.$('#chatmsgs .wait')), 'and once on the sender\'s screen'); await a.unroute('**/chat.php');

    // ChatGPT's review: the node saved the message but every answer to the sender is lost, while the other screen goes on talking
    await a.route('**/chat.php', async r => { if (r.request().method() === 'POST') { await r.fetch(); await r.abort(); } else await r.continue(); });
    await say(a, 'answer never came'); await has(b, 'answer never came'); for (const x of ['b one', 'b two', 'b three']) await say(b, x);
    ok(await has(a, 'b three') && await count(a, 'answer never came') === 1 && !(await a.$('#chatmsgs .wait')), 'answers lost while others talk: not stuck on "sending"');
    await a.reload(); await a.unroute('**/chat.php');
    ok(await has(a, 'answer never came') && await count(a, 'answer never came') === 1, 'reload before the answer came: there once');
    // sent again after more than 100 newer messages: still not saved twice, and the sender hears that it was saved
    const raw = o => a.evaluate(async o => { const b = new URLSearchParams(o); b.set('csrf', document.querySelector('input[name=csrf]').value); return (await fetch('chat.php', { method: 'POST', body: b })).json(); }, o);
    const M = i => ({ do: 'say', net: ID, name: 'Bot', text: 'flood ' + i, id: 'floodflood' + i, src: 'botbotbot1', since: '9999999999999' });
    for (let i = 0; i < 105; i++) await raw(M(i));
    const re = await raw(M(0)), all = JSON.parse(fs.readFileSync(chatf)).m;
    ok(all.length === 100 && !all.some(x => x[5] === 'floodflood0'), 'sent again after 100 newer ones: not saved twice');
    ok(re.ok && re.saved === 'floodflood0', 'and the node says that it was already saved');
    // a screen that was away meanwhile: its own message has left the newest 100, so only the node's word can clear it
    await a.route('**/*part=sync*', r => r.abort()); let cut = 1;
    await a.route('**/chat.php', async r => { if (r.request().method() === 'POST' && cut) { cut = 0; await r.fetch(); for (let i = 200; i < 301; i++) await b.evaluate(async o => { const q = new URLSearchParams(o); q.set('csrf', document.querySelector('input[name=csrf]').value); await fetch('chat.php', { method: 'POST', body: q }); }, M(i)); await r.abort(); } else await r.continue(); });
    await say(a, 'left behind'); await a.waitForTimeout(5000);
    ok(await count(a, 'left behind') === 1 && !(await a.$('#chatmsgs .wait')) && !JSON.parse(fs.readFileSync(chatf)).m.some(x => x[4] === 'left behind'), 'left behind by 100 newer ones: shown as sent, not stuck, not twice');
    await a.unroute('**/*part=sync*'); await a.unroute('**/chat.php');
    // a copied tab gets a copy of the tab's own storage: it must still count as a screen of its own
    const [dup] = await Promise.all([a.waitForEvent('popup'), a.evaluate(() => { window.open(location.href); })]);
    ok(await till(b, () => document.getElementById('chaton').textContent === '3 screens on', null, 8000), 'a copied tab counts as its own screen');
    await dup.close(); await a.waitForTimeout(5000); ok(await b.textContent('#chaton') === '2 screens on', 'closing the copy: back to 2, the first tab still counts');

    await a.context().setOffline(true); await say(a, 'typed while offline'); await a.waitForTimeout(1500);
    ok(!!(await a.$('#chatmsgs .wait')), 'offline: shows as sending'); await a.context().setOffline(false);
    ok(await has(b, 'typed while offline', 6000), 'back online: it goes out by itself');

    await a.fill('#chatin', 'half typed'); await a.reload();
    ok(await has(a, 'typed while offline') && await a.inputValue('#chatin') === 'half typed' && await a.textContent('#chatwho') === 'Jerry', 'reload: messages, name and half-typed text are kept');
    ok(!(await a.$('#chatmsgs .new')) , 'reload: old messages are not shown as new');
    await a.waitForTimeout(4500); ok(await b.textContent('#chaton') === '2 screens on', 'reload: still counted as 2 screens');
    for (let i = 0; i < 12; i++) await say(b, 'line ' + i);
    ok(await has(a, 'line 11', 6000) && await a.$eval('#chatmsgs', e => e.scrollHeight - e.scrollTop - e.clientHeight < 5 && e.clientHeight < 200), 'many messages: the box keeps its size and shows the newest');
    for (const [p, n] of [[a, 'computer'], [b, 'phone']]) ok(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth), n + ': nothing sticks out sideways');

    // nothing new: the request waits at the node (never a flood), and a page still open from 0.8.27 waits too
    let asks = 0; const cnt = r => { if (r.url().includes('part=sync')) asks++; }; a.on('request', cnt); await a.waitForTimeout(6000); a.off('request', cnt);
    ok(asks <= 3, 'quiet: ' + asks + ' requests in 6 seconds');
    while (Date.now() % 20000 > 16000) await a.waitForTimeout(200);   // the list is redrawn every 20 seconds on purpose: not in the middle of this
    const ms = await a.evaluate(async id => { const q = async x => { const t = Date.now(), r = await (await fetch('./?part=sync&hold=2&net=' + id + x)).json(); return [Date.now() - t, r.v]; }; const v = (await q('&v=&k='))[1]; return (await q('&v=' + encodeURIComponent(v) + '&k='))[0]; }, ID);
    ok(ms >= 1900, 'a page opened before 0.8.28 still waits its turn (' + ms + ' ms)');
    for (const w of [720, 820, 1000, 1190]) { await a.setViewportSize({ width: w, height: 760 }); ok(await a.evaluate(() => [...document.querySelectorAll('.pair > .box')].every(b => b.scrollWidth <= b.clientWidth + 1) && document.querySelector('.pair').scrollWidth <= innerWidth), 'boxes fit at width ' + w); if (process.env.SHOT) await a.screenshot({ path: `${process.env.SHOT}-${w}.png` }); }
    await a.setViewportSize({ width: 1280, height: 760 });

    const c = await login(browser, 1280, 760);
    ok(await has(c, 'line 11') && !(await c.$('#chatmsgs .new')) && await till(a, () => document.getElementById('chaton').textContent === '3 screens on'), 'a third screen sees the earlier messages, not as new, and is counted');
    await c.close();

    // who may use it
    const code = (o) => a.evaluate(async o => (await fetch('chat.php', { method: 'POST', body: new URLSearchParams(o) })).status, o);
    ok(await code({ do: 'say', net: ID, name: 'x', text: 'y', id: 'abcdefgh1' }) === 403, 'a message without the page\'s token is refused');
    const out = await (await browser.newContext()).request.get(url + 'chat.php?net=' + ID);
    ok(out.status() === 403 && !(await out.text()).includes('Jerry'), 'not logged in: no chat');

    await b.close(); ok(await till(a, () => document.getElementById('chaton').textContent === 'Only this screen on', null, 16000), 'the other screen closed: "Only this screen on"');
    await Promise.all([a.waitForNavigation(), a.click('button.end')]);
    ok(!fs.existsSync(chatf), 'End Net: the chat is gone'); ok(!(await a.content()).includes('only once'), 'the roster has no chat in it');
    ok(errs.length === 0, 'no errors on the pages ' + errs.join('; '));
  } catch (e) { ok(false, 'browser test ran: ' + e.message); }
  await browser.close(); try { process.kill(-srv.pid); } catch (e) {}
  fs.rmSync(T, { recursive: true, force: true });
  console.log(fail ? '\nSome chat tests FAILED.' : '\nAll chat tests passed.');
  process.exit(fail);
})();
