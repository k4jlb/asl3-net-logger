<?php
// net-logger-installer-v1
// ASL3 Net Logger - shared code for the web pages.
// The pages only write in /var/lib/net-logger/nets (owned by the web server).
// They READ the background service's files in /var/lib/net-logger/live and, when they
// are there, the node lists other programs keep (AllStarLink astdb.txt, StumpyWare's
// name files). They never change any of those.

const NL_VERSION = '@VERSION@';
const NL_BASE  = '/var/lib/net-logger';
const NL_NETS  = NL_BASE . '/nets';
const NL_LIVE  = NL_BASE . '/live';
define('NL_LATEST', getenv('NL_TEST_LATEST') ?: NL_BASE . '/lookup/latest-version.txt');   // newest published version, saved once a day by the background logger
const NL_UPDATE_URL = 'https://github.com/k4jlb/asl3-net-logger#update';
const NL_LOOKUP = NL_BASE . '/lookup/names.txt';   // names the background logger looked up online (CALL|name|place|time)
const NL_HASH  = NL_BASE . '/access.hash';
const NL_CONF  = '/etc/net-logger.conf';
// optional QRZ.com login (root:www-data, 640), made by: install-net-logger.sh --qrz. (The getenv() values are for the tests only.)
define('NL_QRZ_CONF', getenv('NL_TEST_QRZ_CONF') ?: '/etc/net-logger-qrz.conf');
define('NL_QRZ_KEY', getenv('NL_TEST_QRZ_KEY') ?: NL_NETS . '/qrz-session');   // QRZ's session key, kept so we log in only once in a while
define('NL_QRZ_URL', getenv('NL_TEST_QRZ_URL') ?: 'https://xmldata.qrz.com/xml/current/');
define('NL_HAMDB_URL', getenv('NL_TEST_HAMDB_URL') ?: 'https://api.hamdb.org');
const NL_LOOKUP_SECS = 4;                          // each online question is given up after this many seconds
const NL_ID_RE = '/^[0-9]{8}-[0-9]{6}$/';
const NL_TRIVIA_GAP = 15;     // 0.8.6 (20 s in 0.8.17, 15 s since 0.8.21): a second +1 for the same call sign within 15 seconds (from any screen) is not counted
const NL_EVERY_GRACE = 15;    // stations seen in the first 15 seconds were already there at Start Net

// ---------------------------------------------------------------- time zone
// PHP often defaults to UTC; use the node's own time zone so times match the clock on the wall.
(function () {
    $tz = '';
    if (is_readable('/etc/timezone')) $tz = trim((string)@file_get_contents('/etc/timezone'));
    if ($tz === '' && is_link('/etc/localtime')) {
        $l = (string)@readlink('/etc/localtime');
        $p = strpos($l, 'zoneinfo/');
        if ($p !== false) $tz = substr($l, $p + 9);
    }
    if ($tz === '' || !@date_default_timezone_set($tz)) date_default_timezone_set('UTC');
})();

function h($s) { return htmlspecialchars((string)$s, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8'); }

// 0.8.24: text that is always good UTF-8. Node lists other programs keep can hold accented letters in the old
// one-byte style (Latin-1); those are turned into normal letters. A letter cut in half at the end is dropped.
function nl_utf8($s) {
    $s = (string)$s;
    if (preg_match('//u', $s)) return $s;
    $cut = preg_replace('/[\xC0-\xFF][\x80-\xBF]{0,2}$/', '', $s);
    if (strlen($s) > 50 && preg_match('//u', $cut)) return $cut;   // only a long text can have been cut
    return preg_replace_callback('/[\x80-\xFF]/', function ($m) { $o = ord($m[0]); return chr(0xC0 | ($o >> 6)) . chr(0x80 | ($o & 0x3F)); }, $s);
}
// the first $max letters, never half a letter (works without PHP's mbstring)
function nl_cut($s, $max) { return preg_match('/^.{0,' . (int)$max . '}/us', nl_utf8($s), $m) ? $m[0] : ''; }

// ---------------------------------------------------------------- settings
function nl_conf() {
    static $c = null;
    if ($c !== null) return $c;
    $c = ['NODES' => []];
    if (is_readable(NL_CONF)) {
        foreach (file(NL_CONF, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) as $ln) {
            if (preg_match('/^\s*NODES\s*=\s*"?([0-9 ]+)"?\s*$/', $ln, $m))
                $c['NODES'] = array_values(array_filter(preg_split('/\s+/', trim($m[1])), function ($n) { return preg_match('/^[0-9]{3,7}$/', $n); }));
            elseif (preg_match('/^\s*NETCONTROL\s*=\s*"?([A-Za-z0-9\/-]{0,15})"?\s*$/', $ln, $m))
                $c['NETCONTROL'] = strtoupper($m[1]);
        }
    }
    return $c;
}

// ---------------------------------------------------------------- login
function nl_session() {
    if (session_status() === PHP_SESSION_ACTIVE) return;
    session_name('netlogger');
    session_set_cookie_params(['lifetime' => 0, 'path' => '/net-logger/', 'httponly' => true, 'samesite' => 'Strict',
                               'secure' => (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off')]);
    session_start();
    if (empty($_SESSION['csrf'])) $_SESSION['csrf'] = bin2hex(random_bytes(16));
}

function nl_logged_in() { nl_session(); return !empty($_SESSION['ok']); }

function nl_try_login($pw) {
    nl_session();
    $hash = is_readable(NL_HASH) ? trim((string)@file_get_contents(NL_HASH)) : '';
    if ($hash !== '' && password_verify((string)$pw, $hash)) {
        session_regenerate_id(true);
        $_SESSION['ok'] = 1;
        $_SESSION['csrf'] = bin2hex(random_bytes(16));
        return true;
    }
    sleep(2);   // slows down anyone guessing
    return false;
}

function nl_csrf_ok() {
    nl_session();
    return isset($_POST['csrf']) && is_string($_POST['csrf']) && hash_equals($_SESSION['csrf'], $_POST['csrf']);
}

function nl_require_login() {
    if (nl_logged_in()) return;
    header('Location: ./');
    exit;
}

// ---------------------------------------------------------------- nets
function nl_net_file($id) { return NL_NETS . '/' . $id . '.json'; }

function nl_load_net($id) {
    if (!preg_match(NL_ID_RE, (string)$id)) return null;
    $f = nl_net_file($id);
    if (!is_readable($f)) return null;
    $n = json_decode((string)@file_get_contents($f), true);
    if (!is_array($n)) return null;
    // 0.8.27: in the file the lines stand one after the other, each with its own permanent number "n". Here they are
    // put under that number. (Lines from an older version have none: they get their place, or the next free number.)
    $w = is_array($n['walkins'] ?? null) ? $n['walkins'] : []; $by = []; $new = [];
    $next = (int)($n['wn'] ?? 0);
    foreach ($w as $x) if (is_array($x) && isset($x['n'])) $next = max($next, (int)$x['n'] + 1);
    foreach ($w as $i => $x) {
        if (!is_array($x)) continue;
        if (isset($x['call'])) $x['call'] = nl_fix_call($x['call']);   // 0.8.30: also in nets saved before
        if (isset($x['n']) && !isset($by[(int)$x['n']])) $k = (int)$x['n'];
        else $k = $next ? $next++ : null;
        if ($k === null) $new[(int)$i] = $x; else $by[$k] = $x;
    }
    $n['walkins'] = $by ?: $new;
    foreach (is_array($n['trivia'] ?? null) ? $n['trivia'] : [] as $c => $p) if (($g = nl_callsign((string)$c)) !== '' && $g !== (string)$c) {   // 0.8.30: points given to K04YOB go to KO4YOB
        $n['trivia'][$g] = min(999, (int)($n['trivia'][$g] ?? 0) + (int)$p); unset($n['trivia'][$c]);
    }
    if ($next) $n['wn'] = $next;
    return $n;
}

// one change to the nets and My regulars at a time (released when the request ends).
// 0.8.32: false when the lock cannot be had. Then the caller must change nothing: without it two screens could
// save over each other.
const NL_NOSAVE = 'That could not be saved, so nothing was changed. The node\'s disk may be full.';
const NL_NOREGS = 'My regulars could not be updated. The node\'s disk may be full. Change My regulars by hand later.';
const NL_NOLOCK = 'Nothing was changed: the node could not lock the net\'s files. Try again. If it keeps happening, run the installer again.';
function nl_lock() {
    $h = @fopen(NL_NETS . '/.lock', 'c');
    if ($h && @flock($h, LOCK_EX)) return $h;
    if ($h) fclose($h);
    return false;
}

// 0.8.32: put a whole new file in place of the old one, or leave the old one as it is (disk full, nothing to write)
function nl_put($tmp, $text, $file) {
    if (is_string($text) && $text !== '' && @file_put_contents($tmp, $text) === strlen($text) && @rename($tmp, $file)) return true;
    @unlink($tmp);
    return false;
}
// 0.8.32: a file that is there but cannot be read must not be replaced by a list that starts from nothing
function nl_unreadable($f) { return is_file($f) && @file_get_contents($f) === false; }

// $quiet: nothing on the list changed (only a tap's id is kept), so the other screens need not redraw
function nl_save_net(array &$n, $quiet = false) {
    if (!preg_match(NL_ID_RE, $n['id'] ?? '')) return false;
    if (!$quiet) $n['sv'] = (int)($n['sv'] ?? 0) + 1;   // 0.8.25: goes up with every save, so the other screens know at once that the list changed
    $f = nl_net_file($n['id']);
    $tmp = $f . '.tmp' . getmypid();
    // 0.8.24: never put an empty or half-written file in place of a good one (before, one badly stored letter
    // made the whole net unreadable, and the empty result was saved over it)
    // the lines are written one after the other (0, 1, 2 ...) with their number in "n", so 0.8.26 and older, which
    // find a line by its place, stay right when someone goes back to them in the middle of a net
    $f0 = $n; $f0['walkins'] = [];
    foreach ($n['walkins'] ?? [] as $i => $w) if (is_array($w)) $f0['walkins'][] = ['n' => (int)$i] + array_diff_key($w, ['n' => 1]);
    $j = json_encode($f0, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE);
    if (!is_string($j) || $j === '') return false;
    return nl_put($tmp, $j, $f);
}

// [id, node] of the net running now, or null
function nl_active() {
    $f = NL_NETS . '/active';
    if (!is_file($f) || is_link($f)) return null;
    $p = preg_split('/\s+/', trim((string)@file_get_contents($f)));
    if (count($p) < 2 || !preg_match(NL_ID_RE, $p[0]) || !preg_match('/^[0-9]{3,7}$/', $p[1])) return null;
    return [$p[0], $p[1]];
}

// every saved net, newest first
function nl_all_nets() {
    $out = [];
    foreach (glob(NL_NETS . '/*.json') ?: [] as $f) {
        $id = basename($f, '.json');
        if (!preg_match(NL_ID_RE, $id)) continue;
        $n = nl_load_net($id);
        if ($n) $out[] = $n;
    }
    usort($out, function ($a, $b) { return strcmp($b['id'], $a['id']); });
    return $out;
}

// ---------------------------------------------------------------- names
// node => ['call'=>, 'name'=>, 'loc'=>, 'desc'=>] from every list this node already has.
// Each file is read only if it is there; nothing is downloaded.
function nl_name_map($netId = null) {
    $m = [];
    $put = function ($node, $call, $desc, $loc) use (&$m) {
        $node = trim($node); if ($node === '') return;
        $e = $m[$node] ?? ['call' => '', 'name' => '', 'loc' => '', 'desc' => ''];
        if ($e['call'] === '' && trim($call) !== '') $e['call'] = trim($call);
        if ($e['desc'] === '' && trim($desc) !== '') $e['desc'] = trim($desc);
        if ($e['loc'] === '' && trim($loc) !== '') $e['loc'] = trim($loc);
        $m[$node] = $e;
    };
    $lines = function ($f) { return is_readable($f) ? (file($f, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: []) : []; };

    // the background service saved EchoLink call signs while the net ran
    if ($netId && preg_match(NL_ID_RE, $netId))
        foreach ($lines(NL_LIVE . "/$netId.names") as $ln) { $p = explode('|', $ln); if (count($p) >= 2) $put($p[0], $p[1], '', ''); }
    // StumpyWare (if installed): its name list and EchoLink list
    foreach ($lines('/var/www/html/connect-lookup/names.txt') as $ln) { $p = explode('|', $ln); if (count($p) >= 2) $put($p[0], $p[1], '', $p[3] ?? ''); }
    foreach ($lines('/var/log/asterisk/node-history/elnames.txt') as $ln) { $p = explode('|', $ln); if (count($p) >= 2) $put('3' . trim($p[0]), $p[1], '', ''); }
    // the AllStarLink node list (node|call|description|location), wherever this node keeps it
    foreach (['/var/lib/asterisk/astdb.txt', '/var/log/asterisk/astdb.txt', NL_BASE . '/lookup/astdb.txt'] as $f)
        foreach ($lines($f) as $ln) { $p = explode('|', $ln); if (count($p) >= 2) $put($p[0], $p[1], $p[2] ?? '', $p[3] ?? ''); }
    return $m;
}

// call sign => [person's name, place] from StumpyWare's lookups, if it is installed
function nl_people() {
    static $o = null;
    if ($o !== null) return $o;
    $o = [];
    foreach (['/var/log/asterisk/node-history/people.txt' => 0, '/var/log/asterisk/node-history/peopleloc.txt' => 1] as $f => $k) {
        if (!is_readable($f)) continue;
        foreach (file($f, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: [] as $ln) {
            $p = explode('|', $ln);
            if (count($p) < 2) continue;
            $c = strtoupper(trim($p[0]));
            if (!isset($o[$c])) $o[$c] = ['', ''];
            $o[$c][$k] = nl_utf8(trim($p[1]));
        }
    }
    return $o;
}

// call sign => [name, place] that the background logger looked up online (HamDB.org). Not-found answers are left out.
function nl_looked_up() {
    static $o = null;
    if ($o !== null) return $o;
    $o = [];
    if (!is_readable(NL_LOOKUP)) return $o;
    foreach (file(NL_LOOKUP, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: [] as $ln) {
        $p = explode('|', $ln);
        if (count($p) < 3 || trim($p[1]) === '') continue;
        $o[strtoupper(trim($p[0]))] = [nl_clean($p[1]), nl_clean($p[2])];
    }
    return $o;
}

// [name, place from StumpyWare, place looked up online] for a call sign from what this node knows, best first:
// My regulars (typed by net control) > StumpyWare's lookups > the online lookup. Hand edits on a line win over all of it.
function nl_who($call) {
    $c = nl_callsign($call);
    if ($c === '') return ['', '', ''];
    $mine = nl_my_regulars()[$c] ?? '';
    $pp = nl_people()[$c] ?? ['', ''];
    $lk = nl_looked_up()[$c] ?? ['', ''];
    return [$mine !== '' ? $mine : ($pp[0] !== '' ? $pp[0] : $lk[0]), $pp[1], $lk[1]];
}

// the call sign in the first word of a label ("KN4TRV HUB" -> KN4TRV), else ''. 0.8.32: also behind a prefix
// (VP9/K4JLB -> K4JLB) and the longer ones from other countries (VI2025AB): everything a check-in takes is known by it.
// The logger (callsign) and the page (plain) read a call sign the same way.
const NL_CALL_ANY = '^([A-Z][A-Z0-9]{0,2}|[0-9][A-Z][A-Z0-9]?|[0-9]{2}[A-Z])[0-9][A-Z]{1,4}$';
function nl_callsign($s) {
    foreach (explode('/', strtoupper(preg_split('/[\s,]+/', trim((string)$s))[0] ?? '')) as $w) {
        $w = preg_replace('/-[A-Z0-9]{1,2}$/', '', $w);   // EchoLink -L / -R
        $w = preg_replace('/^([A-Z])0(?=[0-9][A-Z]{1,4}$)/', '$1O', $w);   // 0.8.30: K04YOB (a zero) is KO4YOB: no call sign has a zero there
        if (preg_match('/' . NL_CALL_ANY . '/', $w) || preg_match('/' . NL_CALL_DX . '/', $w)) return $w;
    }
    return '';
}
// 0.8.30: a call sign as someone typed it, put right: a zero for the letter O (K04YOB), or a space or dot in it
// (KO4 YOB). Otherwise the same station could stand on the list twice, typed and linked. Anything else stays as typed.
function nl_fix_call($s) {
    $s = strtoupper(trim((string)$s));
    if (nl_callsign($s) === '') { $j = preg_replace('/[\s._]+/', '', $s); return nl_callsign($j) !== '' ? nl_callsign($j) : $s; }
    return preg_replace('/(^|\/)([A-Z])0(?=[0-9][A-Z]{1,4}(?![A-Z0-9]))/', '$1$2O', $s);
}
// 0.8.31 (Jerry's ask): is what was typed for a check-in a whole call sign? "JLB" is not. Only the form is checked, never
// online, so it works without internet: USA calls are 1 or 2 letters, one number, 1 to 3 letters; other countries
// have more forms (2E0ABC, VI2025AB). K4JLB/M, VP9/K4JLB, K4JLB-L and KO4 YOB are fine too. The page has the same two
// patterns and looks first, so the typing stays in the box.
const NL_CALL_US = '^([KNW][A-Z]?|A[A-L])[0-9][A-Z]{1,3}$';
const NL_CALL_DX = '^(?![KNW]|A[A-L])([A-Z]{1,2}|[A-Z][0-9]|[0-9][A-Z]{1,2})[0-9]{1,4}[A-Z]{1,4}$';
function nl_real_call($s) {
    $s = nl_fix_call($s);
    foreach (explode('/', preg_split('/[\s,]+/', $s)[0]) as $w) {
        $w = preg_replace('/-[A-Z0-9]{1,2}$/', '', $w);
        if (preg_match('/' . NL_CALL_US . '/', $w) || preg_match('/' . NL_CALL_DX . '/', $w)) return true;
    }
    return false;
}

// ---------------------------------------------------------------- the roster
// Rows in check-in order: one per station (all its visits merged) plus the hand-added check-ins.
function nl_roster(array $net, $merge = null, $markNew = true) {
    $id = $net['id'];
    $start = (int)$net['start'];
    $end = isset($net['end']) ? (int)$net['end'] : 0;
    $until = $end ?: time();
    $visits = [];   // station => list of [in, out|0]
    $gaps = [];
    $f = NL_LIVE . "/$id.events";
    if (is_readable($f)) {
        foreach (file($f, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: [] as $ln) {
            $p = explode(' ', trim($ln));
            if (count($p) < 3 || !ctype_digit($p[0])) continue;
            $t = (int)$p[0];
            if ($end && $t > $end) break;   // the service may log once more after End Net
            if ($p[1] === 'J') { $visits[$p[2]][] = [$t, 0]; }
            elseif ($p[1] === 'L' && isset($visits[$p[2]])) {
                $k = count($visits[$p[2]]) - 1;
                if ($visits[$p[2]][$k][1] === 0) $visits[$p[2]][$k][1] = $t;
            }
            elseif ($p[1] === 'GAP' && ctype_digit($p[2])) { $gaps[] = [(int)$p[2], $t]; }
        }
    }
    $names = nl_name_map($id);
    $edits = $net['edits'] ?? [];
    $rows = [];
    foreach ($visits as $st => $vs) {
        $st = (string)$st;   // PHP turns number-like keys into integers
        $first = $vs[0][0];
        $last = 0; $secs = 0; $on = false;
        foreach ($vs as $v) {
            $o = $v[1] ?: $until;
            if (!$v[1]) $on = !$end;
            $secs += max(0, $o - $v[0]);
            $last = max($last, $o);
        }
        $nm = $names[$st] ?? ['call' => '', 'name' => '', 'loc' => '', 'desc' => ''];
        $nm = array_map('nl_utf8', $nm);
        $call = nl_callsign($nm['call']) ?: nl_callsign($nm['desc']);
        if ($call === '' && !ctype_digit($st)) $call = nl_callsign($st) ?: strtoupper($st);   // web transceiver / phone portal names
        if ($call === '' && $nm['call'] !== '') $call = strtoupper($nm['call']);   // an EchoLink conference (*NAME*) or a club label
        $pp = nl_who($call);
        $r = [
            'key' => $st, 'node' => ctype_digit($st) ? $st : '', 'call' => $call,
            'name' => $pp[0], 'loc' => $pp[1] ?: $nm['loc'] ?: $pp[2], 'desc' => $nm['desc'],
            'in' => $first, 'out' => $on ? 0 : $last, 'mins' => (int)round($secs / 60),
            'lastin' => $vs[count($vs) - 1][0],   // when they last linked (a station can leave and come back)
            'vs' => $vs, 'lo' => $on ? 0 : $last,   // every time they were on: [from, until or 0]; and when they left
            'visits' => count($vs), 'on' => $on, 'note' => '', 'hand' => false, 'ci' => !empty($edits[$st]['ci']),
            'via' => preg_match('/^3[0-9]{6}$/', $st) ? 'EchoLink' : (ctype_digit($st) ? $st : 'web'),
            'echolink' => (bool)preg_match('/^3[0-9]{6}$/', $st),
        ];
        if (isset($edits[$st]) && is_array($edits[$st]))
            foreach (['call', 'name', 'loc', 'note'] as $k) if (($edits[$st][$k] ?? '') !== '') $r[$k] = $k === 'call' ? nl_fix_call($edits[$st][$k]) : $edits[$st][$k];
        if (!empty($edits[$st]['hide'])) continue;
        // 0.8.8: a private AllStar node (a number under 2000, like 1100 or 1500) cannot be looked up, so it is
        // left off the list, unless net control already checked it in or typed a call sign on it with Edit.
        if (ctype_digit($st) && (int)$st < 2000 && empty($edits[$st]['ci']) && ($edits[$st]['call'] ?? '') === '') continue;
        // 0.8.8: a checked-in linked station (EchoLink, AllStar, web) checks out like RF: net control taps
        // its green check, the time out is stamped then (even if it stays linked). Tap Out = back in.
        $co = (int)($edits[$st]['co'] ?? 0);
        $r['rfout'] = $r['ci'] && $co > 0;
        if ($r['rfout']) {
            $cs = 0; foreach ($vs as $v) $cs += max(0, min($v[1] ?: $until, $co) - $v[0]);   // minutes up to the check-out
            $r['out'] = max($co, $first); $r['mins'] = (int)round($cs / 60); $r['linked'] = $on; $r['on'] = false;
        }
        $rows[] = $r;
    }
    foreach ($net['walkins'] ?? [] as $i => $w) {
        // typed in by net control: RF check-ins through the repeater, or anyone the logger cannot see
        $c = $w['call'] ?? '';
        $pp = nl_who($c);
        // checked out with the RF button, or still in at End Net (then out = the end of the net)
        // a line put on the list ahead of time ("wait") is not checked in until net control taps Check in
        $waiting = !empty($w['wait']);
        $wi = (int)($w['time'] ?? $start);
        $wo = (int)($w['out'] ?? 0);
        $wout = $waiting ? 0 : ($wo > 0 ? max($wo, $wi) : ($end ? max($end, $wi) : 0));
        $rows[] = ['key' => 'w' . $i, 'node' => '', 'call' => $c, 'name' => ($w['name'] ?? '') ?: $pp[0], 'loc' => ($w['loc'] ?? '') ?: $pp[1] ?: $pp[2],
                   'desc' => '', 'in' => $wi, 'lastin' => 0, 'out' => $wout, 'mins' => $waiting ? null : (int)round((($wout ?: time()) - $wi) / 60),
                   'rfout' => !$waiting && $wo > 0, 'waiting' => $waiting, 'lk' => !empty($w['lk']), 'visits' => 1, 'on' => false,
                   'note' => $w['note'] ?? '', 'hand' => true, 'ci' => !$waiting,
                   // 0.8.13: a line only waiting on the list (carried over from last time) is not "RF" yet: it shows how
                   // they came in once they do (RF when net control taps Check in, EchoLink or the node when they link)
                   'via' => $waiting ? '' : (($w['via'] ?? 'RF') === 'RF' ? 'RF' : 'by hand'), 'echolink' => false];
    }
    usort($rows, function ($a, $b) { return $a['in'] <=> $b['in'] ?: strcmp((string)$a['key'], (string)$b['key']); });
    foreach ($rows as &$x) { $x['key'] = (string)$x['key']; $x['keys'] = [$x['key']]; } unset($x);
    // newcomers: a call sign never seen in any earlier net (only when there is an earlier net to compare with)
    // 0.8.29: every link that is on now and came after the net started, with the time it linked (K4JLB-W@1767202726.2 = their 2nd time on).
    // The page tells by this who just came on, also when that call sign has other links on, or was here before.
    foreach ($rows as &$x) $x['lnk'] = !$x['hand'] && ($x['on'] || !empty($x['linked'])) && $x['lastin'] > $start + NL_EVERY_GRACE ? [$x['key'] . '@' . $x['lastin'] . '.' . $x['visits']] : []; unset($x);
    // how they are on right now: the links that are on, and RF when net control checked them in there ('act').
    // Empty = not on any more. 'via' stays the whole story for the roster: every way they came in.
    foreach ($rows as &$x) $x['act'] = $x['hand'] ? ($x['ci'] && empty($x['rfout']) ? [$x['via']] : []) : ($x['on'] || !empty($x['linked']) ? [$x['via']] : []); unset($x);
    $prev = $markNew ? nl_known(200, (int)$net['start']) : [];
    foreach ($rows as &$x) { $c = nl_callsign($x['call']); $x['new'] = $prev && $c !== '' && !isset($prev[$c]); } unset($x);
    if ($merge === null) $merge = !isset($net['merge']) || $net['merge'];   // one line per call sign unless switched off
    if ($merge) $rows = nl_merge_rows($rows);
    // "Just in": linked AFTER the net started (not there at Start Net), still linked, and not checked in yet.
    // Only while the net runs. The page makes the line yellow for a few seconds when it first sees it (0.8.29).
    foreach ($rows as &$x)
        {
        // Checked in (or out) already, then left, and now on again: a new arrival too (0.8.29, Jerry's ask)
        $x['back'] = !$end && $x['ci'] && $x['lnk'] && nl_came_back($x);
        $x['justin'] = !$end && $x['lnk'] && (!$x['ci'] || $x['back']);
        // 0.8.29 (Jerry's ask): linked before, and now every link of theirs is gone: the button is a red "Left", checked in,
        // checked out or neither. It goes back by itself when they come on again. (Checked in on RF too: still here.)
        $x['gone'] = !$end && !$x['hand'] && !$x['act'];
    }
    unset($x);
    return ['rows' => $rows, 'gaps' => $gaps];
}

// Did this station come on again after every link of theirs was gone (the button said "Left")? Looks at the start of the
// time they are on now: they were on before it, and nothing of theirs was on at that moment.
function nl_came_back(array $x) {
    if (array_intersect(['RF', 'by hand'], $x['act'])) return false;   // here on RF all along
    $t = 0; foreach ($x['vs'] as $v) if (!$v[1] && ($t === 0 || $v[0] < $t)) $t = $v[0];   // the first of the links that are on now
    if (!$t) return false;
    do {   // another one was still on when that one started: go back to where the other one started
        $more = false;
        foreach ($x['vs'] as $v) if ($v[0] < $t && $v[1] > $t) { $t = $v[0]; $more = true; }
    } while ($more);
    $before = false;
    foreach ($x['vs'] as $v) if ($v[1] && $v[1] <= $t) $before = true;   // (also when they left and came back within one second)
    return $before;
}

// One line per call sign: a station that came in on two nodes (or on a node and on RF) is shown once.
// Time in = the earliest, time out = the latest (or "on now"), minutes = the longest single line, nodes listed together.
function nl_merge_rows(array $rows) {
    $out = []; $at = [];
    foreach ($rows as $x) {
        $c = nl_callsign($x['call']) ?: '';
        if ($c === '' || !isset($at[$c])) { if ($c !== '') $at[$c] = count($out); $out[] = $x; continue; }
        $m = &$out[$at[$c]];
        $m['keys'][] = $x['key'];
        // 0.8.24: a line only waiting on the list has no real time in (it carries the start of the net):
        // when that station links, the time in is when it linked
        if (!empty($m['waiting']) && empty($x['waiting'])) $m['in'] = $x['in'];
        if ($m['name'] === '') $m['name'] = $x['name'];
        if ($m['loc'] === '') $m['loc'] = $x['loc'];
        if ($x['note'] !== '' && strpos($m['note'], $x['note']) === false) $m['note'] = trim($m['note'] . '; ' . $x['note'], '; ');
        if ($m['via'] === '') $m['via'] = $x['via'];   // 0.8.13: a waiting line has no "how" yet
        elseif ($x['via'] !== '' && strpos(', ' . $m['via'] . ',', ', ' . $x['via'] . ',') === false) $m['via'] .= ', ' . $x['via'];
        $m['on'] = $m['on'] || $x['on'];
        $m['linked'] = !empty($m['linked']) || !empty($x['linked']);
        $m['out'] = $m['on'] ? 0 : max($m['out'], $x['out']);
        if ($x['mins'] !== null) $m['mins'] = max((int)$m['mins'], $x['mins']);
        $m['rfout'] = !empty($m['rfout']) || !empty($x['rfout']);
        $m['waiting'] = !empty($m['waiting']) && !empty($x['waiting']);
        $m['hand'] = $m['hand'] && $x['hand'];
        $m['ci'] = $m['ci'] || $x['ci'];
        $m['lastin'] = max($m['lastin'], $x['lastin']);
        $m['lnk'] = array_merge($m['lnk'], $x['lnk']);
        $m['vs'] = array_merge($m['vs'] ?? [], $x['vs'] ?? []); $m['lo'] = max($m['lo'] ?? 0, $x['lo'] ?? 0);
        $m['act'] = array_values(array_unique(array_merge($m['act'], $x['act'])));
        $m['new'] = !empty($m['new']) && !empty($x['new']);
        $m['echolink'] = $m['echolink'] && $x['echolink'];
        unset($m);
    }
    usort($out, function ($a, $b) { return $a['in'] <=> $b['in'] ?: strcmp((string)$a['key'], (string)$b['key']); });
    return $out;
}

// ---------------------------------------------------------------- past nets: regulars and call sign fill-in
// What each finished net logged, kept in its file after End Net so old rosters need not be worked out again.
// Each line: [call, name, location, how they came in]
function nl_summary(array &$net) {
    if (isset($net['summary']) && is_array($net['summary'])) return $net['summary'];
    $sum = [];
    foreach (nl_roster($net, false, false)['rows'] as $x)
        if (empty($x['waiting']) && ($c = nl_callsign($x['call'])) !== '') $sum[] = [$c, $x['name'], $x['loc'], $x['hand'] ? $x['via'] : 'link'];
    $net['summary'] = $sum;
    // nets from 0.1 get their summary kept the first time. 0.8.32: only when nobody is changing a net right now, and on
    // the net as it is now (a page that is only looked at must never undo a change). Busy: it is kept another time.
    if (!empty($net['end']) && ($h = @fopen(NL_NETS . '/.lock', 'c')) && @flock($h, LOCK_EX | LOCK_NB)) {
        $now = nl_load_net($net['id']);
        if ($now && !empty($now['end']) && !isset($now['summary']) && ($now['edits'] ?? null) == ($net['edits'] ?? null) && $now['walkins'] == $net['walkins']) { $now['summary'] = $net['summary']; nl_save_net($now); }
        fclose($h);
    }
    return $sum;
}

// a net's name, made comparable: "2 Cent Net" and "2 CENT NET " are the same net
function nl_netkey($name) { return strtolower(preg_replace('/\s+/', ' ', trim((string)$name))); }

// call sign => ['name', 'loc', 'rf' => RF check-ins, 'nets' => nets seen, 'last' => last net start], from finished nets.
// $before: only nets that started before this time. $netName: only nets with this name.
function nl_known($maxNets = 100, $before = null, $netName = null) {
    static $cache = [];
    $ck = $maxNets . '|' . $before . '|' . ($netName === null ? "\0" : nl_netkey($netName));
    if (isset($cache[$ck])) return $cache[$ck];
    $k = [];
    $n = 0;
    foreach (nl_all_nets() as $net) {
        if (empty($net['end'])) continue;
        if ($before !== null && (int)$net['start'] >= $before) continue;
        if ($netName !== null && nl_netkey($net['name'] ?? '') !== nl_netkey($netName)) continue;
        if (++$n > $maxNets) break;
        $seen = [];
        foreach (nl_summary($net) as $l) {
            [$c, $name, $loc, $via] = $l + ['', '', '', ''];
            $c = nl_fix_call($c);   // 0.8.30
            if (!isset($k[$c])) $k[$c] = ['name' => $name, 'loc' => $loc, 'rf' => 0, 'nets' => 0, 'last' => (int)$net['start']];
            if ($k[$c]['name'] === '') $k[$c]['name'] = $name;   // nets come newest first, so the newest name wins
            if ($k[$c]['loc'] === '') $k[$c]['loc'] = $loc;
            if ($via === 'RF') $k[$c]['rf']++;
            if (empty($seen[$c])) { $k[$c]['nets']++; $seen[$c] = 1; }
        }
    }
    // My regulars (typed in by net control) are always known: never "New", in the fill-in and the buttons
    foreach (nl_my_regulars() as $c => $name) {
        if (!isset($k[$c])) $k[$c] = ['name' => $name, 'loc' => '', 'rf' => 1, 'nets' => 0, 'last' => 0];
        elseif ($k[$c]['name'] === '') $k[$c]['name'] = $name;
        $k[$c]['mine'] = true;
    }
    return $cache[$ck] = $k;
}

// ---------------------------------------------------------------- My regulars
// A list net control keeps: one call sign per line, a name after it if wanted ("KD4KOY Jerry").
const NL_REGFILE = NL_NETS . '/regulars.txt';

// parse the typed list: call sign => name. Lines that do not start with a call sign are left out.
function nl_parse_regulars($text) {
    $out = [];
    foreach (preg_split('/\r\n|\r|\n/', (string)$text) as $ln) {
        $ln = trim(preg_replace('/[\x00-\x1F\x7F]+/', ' ', $ln));
        if ($ln === '' || $ln[0] === '#') continue;
        $p = preg_split('/[\s,;:|\-]+/', $ln, 2);
        $c = nl_callsign($p[0]);
        if ($c === '') continue;
        $name = nl_clean(trim($p[1] ?? '', " \t,;:|-"));
        if (!isset($out[$c]) || $out[$c] === '') $out[$c] = $name;
    }
    return $out;
}
function nl_my_regulars() {
    static $r = null;
    if ($r === null) $r = is_readable(NL_REGFILE) ? nl_parse_regulars((string)@file_get_contents(NL_REGFILE)) : [];
    return $r;
}
// 0.8.13: RF check-ins go on My regulars at End Net (a name already there is kept), and a call sign
// deleted from the net list with Edit comes off My regulars too. Only these two change the list besides its own page.
// the station's real name as looked up online (QRZ.com if set up with --qrz, else HamDB.org), else StumpyWare's
function nl_real_name($call) {
    $c = nl_callsign($call);
    if ($c === '') return '';
    $lk = nl_looked_up()[$c][0] ?? '';
    return $lk !== '' ? $lk : (nl_people()[$c][0] ?? '');
}
function nl_regulars_add_rf(array $net) {
    $list = nl_my_regulars(); $add = 0;
    foreach ($net['walkins'] ?? [] as $w) {
        $c = nl_callsign($w['call'] ?? '');
        if ($c === '' || !empty($w['wait']) || ($w['via'] ?? 'RF') !== 'RF' || isset($list[$c])) continue;
        $list[$c] = trim((string)($w['name'] ?? '')) ?: nl_real_name($c); $add++;   // 0.8.14: the looked-up name if none on the line
    }
    return $add ? nl_save_my_regulars($list) : true;
}
function nl_regulars_remove($call) {
    $c = nl_callsign($call); $list = nl_my_regulars();
    if ($c === '' || !isset($list[$c])) return true;
    unset($list[$c]);
    return nl_save_my_regulars($list);
}
// 0.8.32: the My regulars page was opened some time ago, and the list may have changed since (End Net adds the RF
// check-ins, Edit adds or removes one, the other screen saves). So only what was changed on the page is done
// to the list as it is now. $was = the list the page showed, $new = the list as it was sent back.
function nl_merge_regulars(array $now, array $was, array $new) {
    foreach ($was as $c => $name) if (!isset($new[$c])) unset($now[$c]);   // taken off on the page
    foreach ($new as $c => $name) {
        if (isset($was[$c]) && $was[$c] === $name) continue;   // not touched on the page
        if (!isset($was[$c]) && $name === '' && isset($now[$c])) continue;   // added on both: keep the one with the name
        $now[$c] = $name;
    }
    return $now;
}
function nl_save_my_regulars(array $list) {
    if (nl_unreadable(NL_REGFILE)) return false;
    ksort($list);
    $t = "# My regulars (ASL3 Net Logger): one call sign per line, a name after it if wanted\n";
    foreach ($list as $c => $n) $t .= $c . ($n !== '' ? ' ' . $n : '') . "\n";
    $tmp = NL_REGFILE . '.tmp' . getmypid();
    return nl_put($tmp, $t, NL_REGFILE);
}

// the regulars for a net: from earlier nets with the same name, or from all nets when this name is new
function nl_known_for(array $net) {
    $k = nl_known(100, null, $net['name'] ?? '');
    foreach ($k as $v) if ($v['rf'] > 0 && $v['nets'] > 0) return $k;   // My regulars alone do not count as history
    return nl_known();
}

// The last saved net before this one (whenever it was, whatever its name, ended or not).
// Returns [net, call sign => [name, loc]] of the ones typed in there (checked in or only put on the
// list; linked stations show up by themselves when they link), or null.
function nl_last_net_rf(array $net) {
    $pick = null;
    foreach (nl_all_nets() as $n) {   // newest first
        if ($n['id'] === $net['id'] || (int)$n['start'] >= (int)$net['start']) continue;
        $pick = $n; break;
    }
    if (!$pick) return null;
    $out = [];
    foreach ($pick['walkins'] ?? [] as $w) {
        $c = nl_callsign($w['call'] ?? '');
        if ($c === '' || isset($out[$c])) continue;
        $out[$c] = ['name' => (string)($w['name'] ?? ''), 'loc' => (string)($w['loc'] ?? '')];
    }
    return $out ? [$pick, $out] : null;
}

// the RF regulars to show as tap buttons: called in on RF before, not checked in tonight, most often first
function nl_regulars(array $known, array $rows, $max = 12) {
    $here = [];
    foreach ($rows as $x) if (($c = nl_callsign($x['call'])) !== '') $here[$c] = 1;
    $r = [];
    foreach ($known as $c => $v) if ($v['rf'] > 0 && empty($here[$c])) $r[$c] = $v;
    uksort($r, function ($a, $b) use ($r) { return [$r[$b]['rf'], $r[$b]['last']] <=> [$r[$a]['rf'], $r[$a]['last']] ?: strcmp($a, $b); });
    return array_slice($r, 0, $max, true);
}

// ---------------------------------------------------------------- page settings kept between nets
function nl_settings() {
    $f = NL_NETS . '/settings.json';
    $s = is_readable($f) ? json_decode((string)@file_get_contents($f), true) : null;
    return is_array($s) ? $s : [];
}
function nl_save_setting($k, $v) {
    $s = nl_settings(); $s[$k] = $v;
    $f = NL_NETS . '/settings.json'; $tmp = $f . '.tmp' . getmypid();
    if (nl_unreadable($f)) return false;
    return nl_put($tmp, json_encode($s, JSON_INVALID_UTF8_SUBSTITUTE), $f);
}
// how the lists are sorted: 'name' (by first name, the default since 0.6.6) or 'time' (order they came in).
// Only the Sort button saves a choice, so a node where someone picked 'time' keeps it.
function nl_sort_mode() { return (nl_settings()['sort'] ?? 'name') === 'time' ? 'time' : 'name'; }

// By first name, A to Z: the first word of the Name. Stations with no name go last, sorted by call sign.
function nl_sort_by_name(array $rows) {
    usort($rows, function ($a, $b) {
        $fa = strtolower(trim(preg_split('/\s+/', trim($a['name']))[0] ?? ''));
        $fb = strtolower(trim(preg_split('/\s+/', trim($b['name']))[0] ?? ''));
        if (($fa === '') !== ($fb === '')) return $fa === '' ? 1 : -1;
        return [$fa, strtolower($a['name']), $a['call'], $a['in']] <=> [$fb, strtolower($b['name']), $b['call'], $b['in']];
    });
    return $rows;
}

// ---------------------------------------------------------------- trivia scores
// Net control taps a station's trivia button for each correct answer. Scores are kept in the net's own
// file, by call sign ("trivia" => ["K4JLB" => 3, ...]), so they belong to that net only: a new net starts at 0.
// The Trivia switch (on unless turned off) is a page setting kept in nets/settings.json; turning it off
// only hides the column, the scores stay saved.
function nl_trivia_on() { return (nl_settings()['trivia'] ?? 'on') !== 'off'; }
function nl_trivia_score(array $net, $call) {
    $c = nl_callsign($call);
    return $c !== '' ? max(0, (int)($net['trivia'][$c] ?? 0)) : 0;
}
// +1 or -1 (never below 0). Returns the new score, or null when the call sign is not a call sign.
function nl_trivia_add(array &$net, $call, $d) {
    $c = nl_callsign($call);
    if ($c === '') return null;
    if (!isset($net['trivia']) || !is_array($net['trivia'])) $net['trivia'] = [];
    $n = max(0, min(999, nl_trivia_score($net, $c) + ($d < 0 ? -1 : 1)));
    if ($n === 0) unset($net['trivia'][$c]); else $net['trivia'][$c] = $n;
    return $n;
}
// a call sign fixed with Edit takes its points along
function nl_trivia_move(array &$net, $from, $to) {
    $f = nl_callsign($from); $t = nl_callsign($to);
    if ($f === '' || $t === '' || $f === $t || empty($net['trivia'][$f])) return;
    $net['trivia'][$t] = min(999, nl_trivia_score($net, $t) + nl_trivia_score($net, $f));
    unset($net['trivia'][$f]);
}
// Leaders, best first: [[place, call, name, score], ...] for the top 4 places (3 before 0.8.21). Ties share a place
// (two at 5 are both 1st, the next is 3rd) and a tie at the last place shows everyone in it.
// $rows (the net's roster lines) gives names and leaves out call signs deleted from the list.
function nl_trivia_leaders(array $net, ?array $rows = null, $places = 4) {
    $names = []; $on = null;
    if ($rows !== null) { $on = []; foreach ($rows as $x) if (($c = nl_callsign($x['call'] ?? '')) !== '') { $on[$c] = 1; if (($x['name'] ?? '') !== '' && !isset($names[$c])) $names[$c] = $x['name']; } }
    $s = [];
    foreach ((array)($net['trivia'] ?? []) as $c => $n) { $c = nl_callsign((string)$c); if ($c !== '' && (int)$n > 0 && ($on === null || isset($on[$c]))) $s[$c] = (int)$n; }
    uksort($s, function ($a, $b) use ($s) { return $s[$b] <=> $s[$a] ?: strcmp($a, $b); });
    $out = []; $i = 0; $place = 0; $prev = null;
    foreach ($s as $c => $n) {
        $i++;
        if ($n !== $prev) { $place = $i; $prev = $n; }
        if ($place > $places) break;
        $out[] = [$place, $c, $names[$c] ?? '', $n];
    }
    return $out;
}
// the leaders box: "Trivia leaders" while the net runs, "Trivia winner" (or winners, on a tie) when it ended
function nl_trivia_box(array $net, array $rows) {
    $l = nl_trivia_leaders($net, $rows);
    $ended = !empty($net['end']);
    $o = '<div class="trivia-box"><h2>' . ($ended ? 'Trivia results' : 'Trivia leaders') . '</h2>';
    if (!$l) return $o . '<p class="dim">No correct answers yet. Tap a station\'s green trivia button each time they answer right.</p></div>';
    $win = array_values(array_filter($l, function ($x) { return $x[0] === 1; }));
    $who = function ($x) { return '<b>' . h($x[1]) . '</b>' . ($x[2] !== '' ? ' ' . h($x[2]) : ''); };
    $pts = function ($n) { return $n . ' correct'; };
    $o .= '<p class="trivia-win">' . ($ended ? (count($win) > 1 ? 'Tie! Winners: ' : 'Winner: ') : (count($win) > 1 ? 'Tied for the lead: ' : 'Winning now: '))
        . implode(', ', array_map($who, $win)) . ' with ' . $pts($win[0][3]) . '</p><ol class="trivia-top">';
    $ord = [1 => '1st', 2 => '2nd', 3 => '3rd', 4 => '4th'];
    foreach ($l as $x) $o .= '<li><span class="pl">' . $ord[$x[0]] . '</span> ' . $who($x) . ' <span class="sc">' . $pts($x[3]) . '</span></li>';
    return $o . '</ol></div>';
}

// ---------------------------------------------------------------- who is talking (0.8.22)
// The background logger writes live/<net id>.talk about once a second: "<epoch> <rf 0|1> <node> ...", the
// stations linked straight to the node that are keyed up now (never a hub, never someone behind a hub).
// An answer older than a few seconds (the logger stopped) means nobody.
const NL_TALK_STALE = 5;
function nl_talk(array $net) {
    $none = ['k' => []];
    $id = (string)($net['id'] ?? '');
    if (!preg_match('/^[0-9]{8}-[0-9]{6}$/', $id)) return $none;
    $ln = @file_get_contents(NL_LIVE . "/$id.talk");
    if ($ln === false) return $none;
    $p = preg_split('/\s+/', trim($ln));
    if (count($p) < 2 || !ctype_digit($p[0]) || abs(time() - (int)$p[0]) > NL_TALK_STALE) return $none;
    return ['k' => array_values(array_filter(array_slice($p, 2, 20), function ($x) { return (bool)preg_match('/^[0-9A-Za-z-]{1,20}$/', $x); }))];
}

// 0.8.30 (Jerry's ask): net control's own call sign. Net control talks all the time, so the page does not go to
// that line when they key up. It is the call sign typed at Start Net; if that was left empty, the node's own.
function nl_nc_call(array $net) {
    foreach (preg_split('/\s+/', (string)($net['netcontrol'] ?? '')) as $w) if (($c = nl_callsign($w)) !== '') return $c;
    $c = nl_callsign(nl_fix_call($net['netcontrol'] ?? ''));
    return $c !== '' ? $c : nl_callsign(nl_name_map()[(string)($net['node'] ?? '')]['call'] ?? '');
}

// ---------------------------------------------------------------- helper sync (0.8.0)
// A helper in another town can log in with the same password and use the same page. Each change
// to a line (added, checked in, checked out, taken back, deleted) is noted in the net's own file
// with a change number and WHO made it: a random id each browser keeps (sent as "src" with the form).
// Each screen's 10-second refresh then flashes the lines someone ELSE changed. The person who did it
// sees nothing special. The "Sync notices" switch (on unless turned off) is kept in nets/settings.json;
// turning it off only stops the flash and the banner, the changes themselves are the same.
const NL_SYNC_KEEP = 40;   // the last 40 changes are kept in the net's file (a refresh needs only the newest)
function nl_sync_on() { return (nl_settings()['sync'] ?? 'on') !== 'off'; }
// who sent this change: the browser's own id, or (no JavaScript) an id made from the login
function nl_src() {
    $s = (string)($_POST['src'] ?? '');
    if (preg_match('/^[a-z0-9]{8,32}$/', $s)) return $s;
    nl_session();
    return 's' . substr(hash('sha256', (string)session_id()), 0, 15);
}
// 0.8.24: typing a call sign and pressing Add also takes back the check-out of that station's linked line
// (EchoLink, AllStar), so it does not stay "Out". Returns true when there was one.
function nl_link_back_in(array &$net, $call) {
    $c = nl_callsign($call); $did = false;
    if ($c === '') return false;
    foreach (nl_roster($net, false, false)['rows'] as $x) {
        $k = $x['key'];
        if ($x['hand'] || nl_callsign($x['call']) !== $c || empty($net['edits'][$k]['co'])) continue;
        unset($net['edits'][$k]['co']); $did = true;
    }
    return $did;
}
// note one change: what = add | in | out | undo | del. Call it before nl_save_net().
function nl_note_change(array &$net, $call, $what) {
    $c = nl_callsign($call) ?: strtoupper(nl_clean($call, 15));
    if ($c === '') return;
    $net['rev'] = (int)($net['rev'] ?? 0) + 1;
    $chg = is_array($net['chg'] ?? null) ? $net['chg'] : [];
    $chg[] = [$net['rev'], nl_src(), $c, (string)$what];
    $net['chg'] = array_slice($chg, -NL_SYNC_KEEP);
}
// what a screen needs to flash other people's changes: on/off, the newest change number, the recent changes
function nl_sync_info(array $net) {
    return ['on' => nl_sync_on(), 'rev' => (int)($net['rev'] ?? 0), 'sv' => (int)($net['sv'] ?? 0),
            'ops' => array_slice(array_map('strval', array_keys(is_array($net['ops'] ?? null) ? $net['ops'] : [])), -40),   // 0.8.27: the taps already in this list
            'chg' => array_values(is_array($net['chg'] ?? null) ? $net['chg'] : [])];
}
// One line per call sign for typed check-ins: the line already on the list for this call sign
// (waiting, checked in, or checked out), or null. Call signs are compared the way the rest of the
// page compares them (nl_callsign: any case, "/M" and EchoLink "-L" left off); names never count.
function nl_find_walkin(array $net, $call) {
    $c = nl_callsign($call);
    if ($c === '') { $c = strtoupper(trim((string)$call)); if ($c === '') return null;
        foreach ($net['walkins'] ?? [] as $i => $w) if (strtoupper(trim((string)($w['call'] ?? ''))) === $c) return $i;
        return null; }
    foreach ($net['walkins'] ?? [] as $i => $w) if (nl_callsign($w['call'] ?? '') === $c) return $i;
    return null;
}

// 0.8.27: a line's number is its own for the whole net (w3 stays w3): it is not moved up when another line is
// deleted, and a deleted line's number is never given to someone else. 'wn' = the next free number.
function nl_next_line(array $net) {
    $k = array_filter(array_keys($net['walkins'] ?? []), 'is_int');
    return max((int)($net['wn'] ?? 0), $k ? max($k) + 1 : 0);
}
function nl_add_line(array &$net, array $w) {
    $i = nl_next_line($net);
    $net['walkins'][$i] = $w; $net['wn'] = $i + 1;
    return $i;
}
function nl_drop_line(array &$net, $i) {
    $net['wn'] = nl_next_line($net);
    unset($net['walkins'][$i]);
}
// the typed-in line a tap is meant for: its number must still be there AND still have the call sign the person
// saw. Otherwise null, and nobody else's line is touched. ($call '' = a page from before 0.8.27.)
function nl_tapped_line(array $net, $key, $call) {
    if (!preg_match('/^w([0-9]{1,6})$/', (string)$key, $m) || !isset($net['walkins'][(int)$m[1]])) return null;
    $same = function ($s) { return nl_callsign($s) ?: strtoupper(trim((string)$s)); };
    if ((string)$call !== '' && $same($call) !== $same($net['walkins'][(int)$m[1]]['call'] ?? '')) return null;
    return (int)$m[1];
}
// 0.8.27: one short text that changes whenever the list would look different: a save, a station linking in or
// out, a name found, a page setting. The time part redraws the minutes about every 20 seconds.
function nl_list_sig(array $net) {
    clearstatcache();
    $st = function ($f) { $s = @stat($f); return $s ? $s['mtime'] . '.' . $s['size'] . '.' . $s['ino'] : '0'; };
    return (int)($net['sv'] ?? 0) . '-' . substr(md5(implode('|', [$net['id'], $st(NL_LIVE . '/' . $net['id'] . '.events'), $st(NL_LIVE . '/' . $net['id'] . '.names'),
        $st(NL_LOOKUP), $st(NL_NETS . '/settings.json'), $st(NL_REGFILE), intdiv(time(), 20)])), 0, 12);
}

function nl_clean($s, $max = 60) {
    $s = preg_replace('/[\x00-\x1F\x7F]+/', ' ', nl_utf8($s));
    return nl_cut(trim($s), $max);
}

// ---------------------------------------------------------------- newer version notice
// The background logger saves the newest published version number once a day. Only digits and dots
// are accepted. Shown in the header: the version number gently fades in and out in red, with a link
// to the update steps. Nothing is asked online here, so it never slows the page.
function nl_newer_version() {
    if (!is_readable(NL_LATEST)) return null;
    $v = trim((string)@file_get_contents(NL_LATEST, false, null, 0, 64));
    if (!preg_match('/^[0-9]+(\.[0-9]+){1,3}$/', $v)) return null;
    return version_compare($v, NL_VERSION, '>') ? $v : null;
}
function nl_ver_html() {
    $n = nl_newer_version();
    if ($n === null) return '<span class="ver">' . h(NL_VERSION) . '</span>';
    return '<a class="ver upd" href="' . h(NL_UPDATE_URL) . '" target="_blank" rel="noopener noreferrer" title="Newer version available: '
        . h($n) . ' is on GitHub. Click for how to update.">' . h(NL_VERSION) . ' &middot; ' . h($n) . ' available</a>';
}

function nl_time($t) { return $t ? date('g:i A', $t) : ''; }
function nl_page_head($title) {
    echo '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">';
    echo '<title>' . h($title) . '</title><link rel="stylesheet" href="style.css?v=' . h(NL_VERSION) . '"></head><body>';
}

// ---------------------------------------------------------------- instant name lookup (when a call sign is typed in)
// Asked right when net control presses Add (or fixes a call sign with Edit), so the name shows at once.
// QRZ.com first if a QRZ login was set up with --qrz, else (or if QRZ fails) HamDB.org (free, no account).
// Returns [name, place], ['', ''] when nobody knows the call sign, or null when no site answered.

function nl_http($url, $post = null) {
    static $t0 = null;
    if ($t0 === null) $t0 = microtime(true);
    if (microtime(true) - $t0 > 2 * NL_LOOKUP_SECS) return null;   // never keep net control waiting more than ~8 seconds in all
    $o = ['http' => ['method' => $post === null ? 'GET' : 'POST', 'timeout' => NL_LOOKUP_SECS, 'ignore_errors' => false,
                     'follow_location' => 1, 'max_redirects' => 3, 'user_agent' => 'asl3-net-logger/' . NL_VERSION,
                     'header' => $post === null ? '' : "Content-Type: application/x-www-form-urlencoded\r\n",
                     'content' => $post === null ? '' : http_build_query($post)]];
    $r = @file_get_contents($url, false, stream_context_create($o), 0, 60000);
    return $r === false ? null : $r;
}

// a name or town as people write it: "ROBERT  POORE" -> "Robert Poore"
function nl_tidy_name($s) {
    $s = trim(preg_replace('/\s+/', ' ', preg_replace('/[^\p{L}\p{N} .,\'-]+/u', ' ', (string)$s)));
    return $s === '' ? '' : ucwords(strtolower($s), " -'");
}

function nl_place($town, $state, $country) {
    $p = nl_tidy_name($town); $state = strtoupper(trim((string)$state)); $country = trim((string)$country);
    if (preg_match('/^[A-Z]{2}$/', $state)) $p = trim($p . ', ' . $state, ', ');
    elseif ($country !== '' && stripos($country, 'united states') === false) $p = trim($p . ', ' . nl_tidy_name($country), ', ');
    return nl_cut($p, 60);
}

function nl_ask_hamdb($c) {
    $j = nl_http(NL_HAMDB_URL . '/v1/' . rawurlencode($c) . '/json/asl3-net-logger');
    if ($j === null) return null;
    $h = json_decode($j, true)['hamdb'] ?? null;
    if (!is_array($h)) return null;
    $st = strtoupper((string)($h['messages']['status'] ?? ''));
    $cs = $h['callsign'] ?? [];
    if ($st === 'NOT_FOUND' || !is_array($cs) || strtoupper((string)($cs['call'] ?? '')) === 'NOT_FOUND') return ['', ''];
    if ($st !== 'OK') return null;
    $name = trim(nl_tidy_name($cs['fname'] ?? '') . ' ' . nl_tidy_name($cs['name'] ?? ''));
    return [nl_cut($name, 60), nl_place($cs['addr2'] ?? '', $cs['state'] ?? '', $cs['country'] ?? '')];
}

// the QRZ login from /etc/net-logger-qrz.conf (QRZ_USER="..." and QRZ_PASS="..."), or null
function nl_qrz_login() {
    if (!is_readable(NL_QRZ_CONF)) return null;
    $u = $p = '';
    foreach (file(NL_QRZ_CONF, FILE_IGNORE_NEW_LINES) ?: [] as $ln) {
        if (preg_match('/^\s*QRZ_USER\s*=\s*"?([^"]*)"?\s*$/', $ln, $m)) $u = trim($m[1]);
        if (preg_match('/^\s*QRZ_PASS\s*=\s*"(.*)"\s*$/', $ln, $m) || preg_match('/^\s*QRZ_PASS\s*=\s*(\S+)\s*$/', $ln, $m)) $p = $m[1];
    }
    return ($u !== '' && $p !== '') ? [$u, $p] : null;
}

function nl_xml_tag($x, $t) { return preg_match('/<' . $t . '>(.*?)<\/' . $t . '>/s', $x, $m) ? html_entity_decode(trim($m[1]), ENT_QUOTES | ENT_XML1, 'UTF-8') : ''; }

// log in to QRZ (the password is sent in the body of an HTTPS POST, never in the address); returns the session key or ''
function nl_qrz_key($fresh = false) {
    if (!$fresh && is_readable(NL_QRZ_KEY)) { $k = trim((string)@file_get_contents(NL_QRZ_KEY)); if ($k !== '') return $k; }
    $l = nl_qrz_login();
    if (!$l) return '';
    $x = nl_http(NL_QRZ_URL, ['username' => $l[0], 'password' => $l[1], 'agent' => 'asl3-net-logger']);
    $k = $x === null ? '' : nl_xml_tag($x, 'Key');
    if ($k !== '' && preg_match('/^[0-9A-Za-z]{8,80}$/', $k)) { $old = umask(077); @file_put_contents(NL_QRZ_KEY, $k); umask($old); return $k; }
    @unlink(NL_QRZ_KEY);
    return '';
}

function nl_ask_qrz($c) {
    for ($try = 0; $try < 2; $try++) {
        $k = nl_qrz_key($try > 0);
        if ($k === '') return null;
        $x = nl_http(NL_QRZ_URL, ['s' => $k, 'callsign' => $c, 'agent' => 'asl3-net-logger']);
        if ($x === null) return null;
        if (strpos($x, '<Callsign>') !== false) {
            $name = trim(nl_tidy_name(nl_xml_tag($x, 'fname')) . ' ' . nl_tidy_name(nl_xml_tag($x, 'name')));
            return [nl_cut($name, 60), nl_place(nl_xml_tag($x, 'addr2'), nl_xml_tag($x, 'state'), nl_xml_tag($x, 'country'))];
        }
        $err = nl_xml_tag($x, 'Error');
        if (stripos($err, 'not found') !== false) return ['', ''];
        if (nl_xml_tag($x, 'Key') !== '') return null;   // some other answer while still logged in: let HamDB try
        // no key in the answer = the session ended: log in again once
    }
    return null;
}

function nl_lookup_now($call, $who = null) {   // $who: [name, place, place] the node knows (tests pass it in)
    $c = nl_callsign($call);
    if ($c === '') return null;
    $w = $who ?? nl_who($c);
    $place = $w[1] ?: $w[2];
    if ($w[0] !== '' && $place !== '') return [$w[0], $place];   // the node already knows name and place: no need to ask
    // (a name known without a place, e.g. from StumpyWare, still asks online for the town)
    if (is_readable(NL_CONF) && preg_match('/^\s*LOOKUP\s*=\s*"?off"?\s*$/mi', (string)@file_get_contents(NL_CONF))) return null;   // turned off
    $q = nl_qrz_login() ? nl_ask_qrz($c) : null;
    $r = ($q !== null && $q[0] !== '' && $q[1] !== '') ? $q : null;
    if ($r === null) {
        $h = nl_ask_hamdb($c);
        if ($h !== null && $q !== null) $h = [$q[0] ?: $h[0], $q[1] ?: $h[1]];   // QRZ's name with HamDB's town if QRZ had none
        $r = $h ?? $q;
    }
    if ($r === null) return $w[0] !== '' ? [$w[0], ''] : null;
    return [$w[0] !== '' ? $w[0] : $r[0], $r[1]];   // a name the node already knows wins; the town comes from online
}

