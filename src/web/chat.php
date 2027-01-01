<?php
// net-logger-installer-v1
// ASL3 Net Logger - the Chat box (0.8.28): short messages between the screens that have the net open, and how
// many screens are on. index.php includes this file; the page also asks it directly to read and send messages.
// The chat lives beside the net's own file (nets/ID.chat), never in it, so a message can never touch the list,
// the roster or a save. It is thrown away at End Net.
require_once __DIR__ . '/common.php';

const NL_CHAT_KEEP = 100;     // the newest 100 messages of the net are kept
const NL_CHAT_IDS = 500;      // the ids of the newest 500 are remembered longer, so one sent again is never saved twice
const NL_CHAT_MAX = 200;      // letters in one message
const NL_CHAT_NAME = 20;      // letters in a name
const NL_SCREEN_SECS = 16;    // a screen not heard from for this long is off
const NL_SCREENS = NL_NETS . '/screens';   // one empty file per open screen; its time is when the screen last asked

function nl_chat_file($id) { return NL_NETS . '/' . $id . '.chat'; }

// ['no' => number of the newest message, 'm' => [[no, time, who sent it (browser id), name, text, message id], ...],
//  'ids' => [message id => its number]]
function nl_chat_load($id) {
    $d = preg_match(NL_ID_RE, (string)$id) ? json_decode((string)@file_get_contents(nl_chat_file($id)), true) : null;
    return is_array($d) && is_array($d['m'] ?? null) ? ['no' => (int)($d['no'] ?? 0), 'm' => $d['m'], 'ids' => is_array($d['ids'] ?? null) ? $d['ids'] : []] : ['no' => 0, 'm' => [], 'ids' => []];
}

// saves one message; returns its number, or 0 when it could not be saved. The same message id sent again
// (the answer got lost on the way, so the page tried once more) is not saved twice.
function nl_chat_say($id, $src, $name, $text, $uid) {
    if (!preg_match(NL_ID_RE, (string)$id)) return 0;
    $lock = @fopen(NL_NETS . '/.chatlock', 'c');   // its own lock: chat never holds up a check in
    if (!$lock || !flock($lock, LOCK_EX)) return 0;
    $act = nl_active();
    if (!$act || $act[0] !== $id) return 0;        // the net ended meanwhile
    $d = nl_chat_load($id);
    if (isset($d['ids'][$uid])) return (int)$d['ids'][$uid];
    $d['no'] = max($d['no'] + 1, (int)(microtime(true) * 1000));   // always higher than any number before it, even if the file was lost
    $d['m'][] = [$d['no'], time(), $src, $name, $text, $uid];
    $d['m'] = array_slice($d['m'], -NL_CHAT_KEEP);
    $d['ids'][$uid] = $d['no'];
    $d['ids'] = array_slice($d['ids'], -NL_CHAT_IDS, null, true);
    $j = json_encode($d, JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE);
    $f = nl_chat_file($id); $tmp = $f . '.tmp';
    if (!is_string($j) || @file_put_contents($tmp, $j) !== strlen($j) || !@rename($tmp, $f)) { @unlink($tmp); return 0; }
    return $d['no'];
}

// End Net: the chat goes
function nl_chat_clear($id) {
    if (!preg_match(NL_ID_RE, (string)$id)) return;
    $lock = @fopen(NL_NETS . '/.chatlock', 'c');
    if (!$lock || !@flock($lock, LOCK_EX)) return;   // 0.8.32: an old net's chat is never shown again, so leaving it does no harm
    @unlink(nl_chat_file($id));
}

// this screen is on (called each time it asks for news; written at most every 3 seconds)
function nl_screen_on($pid) {
    if (!is_string($pid) || !preg_match('/^[a-z0-9]{8,32}$/', $pid)) return;
    if (!is_dir(NL_SCREENS)) @mkdir(NL_SCREENS, 0750);
    $f = NL_SCREENS . '/' . $pid;
    clearstatcache(true, $f);
    if (!is_file($f) || time() - (int)@filemtime($f) >= 3) @touch($f);
}
// this screen was closed. A reload says the same a moment before it is back, so it counts for 3 more seconds.
function nl_screen_off($pid) {
    if (!is_string($pid) || !preg_match('/^[a-z0-9]{8,32}$/', $pid)) return;
    $f = NL_SCREENS . '/' . $pid;
    if (is_file($f)) @touch($f, time() - NL_SCREEN_SECS + 3);
}
function nl_screens() {
    $n = 0; $t = time();
    foreach (@scandir(NL_SCREENS) ?: [] as $x) {
        if ($x[0] === '.') continue;
        $f = NL_SCREENS . '/' . $x;
        clearstatcache(true, $f);
        $age = $t - (int)@filemtime($f);
        if ($age < NL_SCREEN_SECS) $n++;
        elseif ($age > 600) @unlink($f);
    }
    return $n;
}

// the short news every screen gets with its usual answer: newest message number, screens on
function nl_chat_news($id) { return ['no' => nl_chat_load($id)['no'], 'on' => max(1, nl_screens())]; }

// messages newer than $since, ready for the page
function nl_chat_since($id, $since) {
    $d = nl_chat_load($id); $out = [];
    foreach ($d['m'] as $x) if ((int)$x[0] > $since) $out[] = ['no' => (int)$x[0], 't' => nl_time((int)$x[1]), 'src' => (string)$x[2], 'name' => (string)$x[3], 'text' => (string)$x[4], 'id' => (string)$x[5]];
    return ['no' => $d['no'], 'on' => max(1, nl_screens()), 'm' => $out];
}

// the box itself; the messages are filled in by the page
function nl_chat_html() {
    return '<section class="box chat" id="chat" aria-label="Chat"><h2>Chat <button type="button" class="link chatwho" id="chatwho" hidden></button>'
        . '<span class="scr" id="chaton"></span><button type="button" class="small" id="chatclr" title="Clear the chat on this screen" hidden>Clear</button></h2>'
        . '<div class="msgs" id="chatmsgs" role="log" aria-live="polite" tabindex="0"></div>'
        . '<form class="row" id="chatf" autocomplete="off"><input id="chatin" maxlength="' . NL_CHAT_MAX . '" autocomplete="off" enterkeyhint="send" aria-label="Message"><button id="chatgo">Send</button></form></section>';
}

// the page's side of the chat. index.php puts nlChat.ask() in the request that waits at the node (0.8.27) and
// calls nlChat.news() with what comes back, so a message arrives as fast as a tap does.
function nl_chat_js() { return <<<'JS'
<script>
var nlChat = (function () {
  var box = document.getElementById('chat'), live = document.getElementById('live');
  if (!box || !live || !window.fetch) { if (box) box.hidden = true; return { ask: function () { return ''; }, news: function () {} }; }
  var net = live.getAttribute('data-net'), list = document.getElementById('chatmsgs'), form = document.getElementById('chatf'),
      inp = document.getElementById('chatin'), go = document.getElementById('chatgo'), whoB = document.getElementById('chatwho'), onEl = document.getElementById('chaton');
  function get(s, k) { try { return s.getItem(k) || ''; } catch (e) { return ''; } }
  function put(s, k, v) { try { s.setItem(k, v); } catch (e) {} }
  function rnd() {
    var a = new Uint8Array(8);
    try { crypto.getRandomValues(a); } catch (e) { for (var i = 0; i < 8; i++) a[i] = Math.floor(Math.random() * 256); }
    return 'c' + Array.prototype.map.call(a, function (x) { return ('0' + x.toString(16)).slice(-2); }).join('');
  }
  var pid = get(sessionStorage, 'nlScreen') || rnd();   // this open page (for the count of screens): the same after a reload, never shared with a copied tab
  try { sessionStorage.removeItem('nlScreen'); } catch (e) {}
  var name = get(localStorage, 'nlChatName'), naming = false;
  var last = 0, shown = '', seen = parseInt(get(sessionStorage, 'nlChatSeen' + net), 10), waiting = {}, order = Promise.resolve();
  var first = isNaN(seen);                           // just opened: older messages are shown, but not as new
  seen = seen || 0;
  // 0.8.30 (Jerry's ask): Clear empties the chat on this phone/computer only, so a helper never loses a message not read yet
  var clr = document.getElementById('chatclr'), gone = parseInt(get(localStorage, 'nlChatClr' + net), 10) || 0;
  function showClr() { clr.hidden = !list.querySelector('p:not(.wait), p.bad'); }
  clr.addEventListener('click', function () {
    gone = last; put(localStorage, 'nlChatClr' + net, String(gone)); calm();
    Object.keys(waiting).forEach(function (k) { if (waiting[k].classList.contains('bad')) delete waiting[k]; });
    [].slice.call(list.children).forEach(function (p) { if (!p.classList.contains('wait') || p.classList.contains('bad')) p.remove(); });   // one still being sent stays
    showClr();
  });
  // 0.8.30 (Jerry's ask): when the other end writes, the box flashes softly for 6 seconds, then keeps a purple frame until
  // it is tapped or typed in (a minute at most). Behind another window it waits until someone looks.
  var calmT = 0, due = false;
  function calm() { due = false; clearTimeout(calmT); box.classList.remove('ring', 'unread'); }
  function ring() {
    if (document.hidden) { due = true; return; }
    calm(); void box.offsetWidth; box.classList.add('ring', 'unread'); calmT = setTimeout(calm, 60000);
  }
  document.addEventListener('visibilitychange', function () { if (due && !document.hidden) ring(); });
  box.addEventListener('pointerdown', calm); box.addEventListener('keydown', calm);

  function me() { return get(localStorage, 'nlMe') || get(sessionStorage, 'nlMe'); }   // this browser's id, made by the main script
  function post(o, ms) {
    var b = new URLSearchParams(); o.net = net; o.src = me();
    o.csrf = (document.querySelector('input[name=csrf]') || {}).value || '';
    Object.keys(o).forEach(function (k) { b.append(k, o[k]); });
    return call('chat.php', { method: 'POST', body: b }, ms);
  }
  function call(url, o, ms) {                        // a stuck connection is given up, so the chat never hangs on it
    var ab = window.AbortController ? new AbortController() : null, t = ab ? setTimeout(function () { ab.abort(); }, ms || 8000) : 0;
    o.credentials = 'same-origin'; o.cache = 'no-store'; if (ab) o.signal = ab.signal;
    return fetch(url, o).then(function (r) { return r.json(); }).then(function (d) { clearTimeout(t); return d; }, function (e) { clearTimeout(t); throw e; });
  }

  // ---- the name: typed once, kept on this phone/computer (everyone uses the same password, so the node cannot know)
  function showName() {
    var ask = naming || !name;
    whoB.hidden = ask; whoB.textContent = name; whoB.title = 'Change your name'; whoB.setAttribute('aria-label', 'Your name is ' + name + '. Change it');
    inp.placeholder = ask ? 'Your name, once' : 'Type a message';
    inp.setAttribute('aria-label', ask ? 'Your name' : 'Message'); inp.maxLength = ask ? 20 : 200;
    inp.value = ask ? name : get(sessionStorage, 'nlChatDraft'); go.textContent = ask ? 'OK' : 'Send';
  }
  whoB.addEventListener('click', function () { naming = true; showName(); inp.focus(); inp.select(); });
  inp.addEventListener('input', function () { if (name && !naming) put(sessionStorage, 'nlChatDraft', inp.value); });   // kept if the page reloads

  form.addEventListener('submit', function (e) {
    e.preventDefault();
    var v = inp.value.replace(/\s+/g, ' ').trim();
    if (naming || !name) {
      if (v) { name = v; put(localStorage, 'nlChatName', v); }
      if (!name) return;
      naming = false; showName(); inp.focus(); return;
    }
    if (!v) return;
    inp.value = ''; put(sessionStorage, 'nlChatDraft', '');
    var m = { id: rnd(), name: name, text: v, src: me(), t: 'sending' };
    waiting[m.id] = line(m); waiting[m.id].classList.add('wait'); list.scrollTop = list.scrollHeight;
    queue(m, waiting[m.id]);
  });
  function queue(m, el) { var t = Date.now(); order = order.then(function () { return send(m, el, t); }); }   // in the order they were typed
  function send(m, el, from) {
    if (!waiting[m.id]) return Promise.resolve();     // it came back with the news meanwhile: it is saved
    return post({ 'do': 'say', id: m.id, name: m.name, text: m.text, since: last }).then(function (d) {
      if (d.ok) { take(d); sent(d.saved); return; }
      if (d.why === 'save') throw 0;
      fail(m, el, d.why === 'ended' ? 'not sent, the net ended' : 'not sent, reload the page', false);
    }).catch(function () {
      if (Date.now() - from > 60000) { fail(m, el, 'not sent, tap to try again', true); return; }
      return new Promise(function (r) { setTimeout(r, 2000); }).then(function () { return send(m, el, from); });
    });
  }
  function sent(id) {                                // saved, but no longer among the newest 100: it stays here as an ordinary line
    var el = waiting[id]; if (!el) return;
    delete waiting[id]; el.onclick = null; el.classList.remove('wait', 'bad'); el.querySelector('small').textContent = 'sent'; showClr();
  }
  function fail(m, el, t, retry) {
    if (!waiting[m.id]) return;
    el.classList.add('bad'); showClr(); el.querySelector('small').textContent = t;
    if (retry) el.onclick = function () { el.onclick = null; el.classList.remove('bad'); el.querySelector('small').textContent = 'sending'; queue(m, el); };
  }

  // ---- the messages (always put on the page as plain text)
  function line(m) {
    var p = document.createElement('p'), b = document.createElement('b'), s = document.createElement('small');
    b.textContent = m.name; s.textContent = m.t;
    if (m.src === me()) p.className = 'me';
    p.appendChild(b); p.appendChild(document.createTextNode(' ' + m.text + ' ')); p.appendChild(s);
    list.appendChild(p);
    return p;
  }
  function take(d) {
    if (!d || !d.m) return;
    var low = list.scrollHeight - list.scrollTop - list.clientHeight < 30, fresh = [];
    d.m.forEach(function (m) {
      if (m.no <= last) return;
      last = m.no;
      if (waiting[m.id]) { waiting[m.id].remove(); delete waiting[m.id]; }
      if (m.no <= gone) return;                      // cleared on this screen
      var p = line(m);
      if (m.src !== me() && !first && m.no > seen) { fresh.push(m); p.classList.add('new'); setTimeout(function () { p.classList.remove('new'); }, 15000); }
    });
    Object.keys(waiting).forEach(function (k) { if (waiting[k].parentNode) list.appendChild(waiting[k]); });   // still on their way: at the end
    if (low || fresh.length) list.scrollTop = list.scrollHeight;
    first = false; seen = Math.max(last, seen); put(sessionStorage, 'nlChatSeen' + net, String(seen));
    showClr();
    if (fresh.length) { ring(); pop(fresh); }
    screens(d.on);
  }
  // the chat box is off the screen (a phone scrolled down): the message shows at the top for 8 seconds; a tap goes to the chat
  function pop(ms) {
    var r = box.getBoundingClientRect(), h = window.innerHeight;
    if (r.top >= 0 && r.bottom <= h) return;
    var n = document.getElementById('chatpop');
    if (!n) { n = document.createElement('div'); n.id = 'chatpop'; n.setAttribute('role', 'status'); (document.querySelector('.box.running .pops') || document.body).appendChild(n); }   // 0.8.29: under the other notes, not over them
    ms.slice(-3).forEach(function (m) {
      var b = document.createElement('button'), w = document.createElement('b');
      b.type = 'button'; w.textContent = m.name + ': '; b.appendChild(w); b.appendChild(document.createTextNode(m.text));
      b.addEventListener('click', function () { n.textContent = ''; box.scrollIntoView({ block: 'center', behavior: 'smooth' }); });
      n.appendChild(b); while (n.children.length > 3) n.removeChild(n.firstChild);
      setTimeout(function () { b.remove(); }, 8000);
    });
  }
  function screens(n) {
    if (typeof n !== 'number') return;
    shown = String(n);
    onEl.textContent = n === 1 ? 'Only this screen on' : n + ' screens on'; onEl.classList.toggle('alone', n === 1);
  }
  addEventListener('resize', function () { list.scrollTop = list.scrollHeight; });
  addEventListener('pageshow', function (e) { if (e.persisted) try { sessionStorage.removeItem('nlScreen'); } catch (x) {} });
  addEventListener('pagehide', function () {
    put(sessionStorage, 'nlScreen', pid);
    try { var b = new URLSearchParams(); b.append('do', 'bye'); b.append('pid', pid); b.append('csrf', (document.querySelector('input[name=csrf]') || {}).value || ''); navigator.sendBeacon('chat.php', b); } catch (e) {}
  });
  showName();
  return {
    ask: function () { return '&pid=' + pid + '&c=' + last + '&s=' + shown; },
    news: function (c) { if (!c) return; if (c.m) take(c); else { if (first) { first = false; put(sessionStorage, 'nlChatSeen' + net, String(seen)); } screens(c.on); } }
  };
})();
</script>
JS;
}

// ---------------------------------------------------------------- asked by the page
if (realpath((string)($_SERVER['SCRIPT_FILENAME'] ?? '')) === __FILE__) {
    header('Content-Type: application/json'); header('Cache-Control: no-store'); header('X-Frame-Options: DENY');
    $in = nl_logged_in(); $post = ($_SERVER['REQUEST_METHOD'] ?? '') === 'POST'; $good = $post && nl_csrf_ok();
    $src = nl_src();
    session_write_close();   // never hold up this browser's other requests
    $act = nl_active();
    if (!$in) { http_response_code(403); echo '{"ok":false,"why":"login"}'; exit; }
    if ($post && !$good) { http_response_code(403); echo '{"ok":false,"why":"old"}'; exit; }
    $net = (string)($_REQUEST['net'] ?? '');
    if ($post && ($_POST['do'] ?? '') === 'bye') { nl_screen_off($_POST['pid'] ?? ''); echo '{"ok":true}'; exit; }
    if (!$act || $act[0] !== $net) { http_response_code(409); echo '{"ok":false,"why":"ended"}'; exit; }
    $saved = [];
    if ($post) {
        $name = nl_clean(is_string($_POST['name'] ?? '') ? $_POST['name'] ?? '' : '', NL_CHAT_NAME);
        $text = nl_clean(is_string($_POST['text'] ?? '') ? $_POST['text'] ?? '' : '', NL_CHAT_MAX);
        $uid = is_string($_POST['id'] ?? '') ? $_POST['id'] ?? '' : '';
        if ($name === '' || $text === '' || !preg_match('/^[a-z0-9]{8,40}$/', $uid)) { http_response_code(400); echo '{"ok":false,"why":"empty"}'; exit; }
        if (!nl_chat_say($net, $src, $name, $text, $uid)) { http_response_code(503); echo '{"ok":false,"why":"save"}'; exit; }
        $saved = ['saved' => $uid];   // said in so many words: the message itself may be older than what this screen asks for
    }
    echo json_encode(['ok' => true] + $saved + nl_chat_since($net, max(0, (int)($_REQUEST['since'] ?? 0))), JSON_INVALID_UTF8_SUBSTITUTE);
}
