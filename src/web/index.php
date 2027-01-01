<?php
// net-logger-installer-v1
// ASL3 Net Logger - the main page: log in, Start Net, the live check-in list, End Net, past nets.
require __DIR__ . '/common.php';
require __DIR__ . '/chat.php';   // 0.8.28: the Chat box
nl_session();
header('Cache-Control: no-store');
header('X-Frame-Options: DENY');

$msg = '';

// ---------------------------------------------------------------- actions (all POST, all need the page's token)
if ($_SERVER['REQUEST_METHOD'] === 'POST' && ($_POST['do'] ?? '') === 'lookup') {
    // asked by the page itself, in the background, right after a call sign was added: net control
    // never waits for it. Looks up the name and town online, then fills in the blanks of that line.
    header('Content-Type: application/json');
    ignore_user_abort(true);   // the page may reload (the next Add) while this runs: finish and save anyway
    $act = nl_active();
    $key = (string)($_POST['key'] ?? ''); $call = nl_callsign($_POST['call'] ?? '');
    if (!nl_logged_in() || !nl_csrf_ok() || !$act || !preg_match('/^w([0-9]+)$/', $key, $km) || $call === '') { echo '{"ok":false}'; exit; }
    session_write_close();   // other requests from this page (the next Add) do not wait for this one
    $lk = nl_lookup_now($call);
    $lock = nl_lock();
    if (!$lock) { echo '{"ok":false}'; exit; }   // 0.8.32
    $net = nl_load_net($act[0]);
    $i = (int)$km[1];
    if ($net && isset($net['walkins'][$i]) && is_array($net['walkins'][$i]) && nl_callsign($net['walkins'][$i]['call'] ?? '') === $call) {
        if ($lk) {
            if (trim((string)($net['walkins'][$i]['name'] ?? '')) === '') $net['walkins'][$i]['name'] = $lk[0];
            if (trim((string)($net['walkins'][$i]['loc'] ?? '')) === '') $net['walkins'][$i]['loc'] = $lk[1];
        }
        $net['walkins'][$i]['lk'] = 1;   // asked once; the background logger keeps trying if no site answered
        if (!nl_save_net($net)) { echo '{"ok":false}'; exit; }
    }
    echo json_encode(['ok' => true, 'found' => (bool)($lk && $lk[0] !== '')]);
    exit;
}

// 0.8.27: the login has nothing to do with the net's file, so it does not wait in line with the taps: someone
// typing a wrong password (it waits 2 seconds) never holds up anybody else
if ($_SERVER['REQUEST_METHOD'] === 'POST' && ($_POST['do'] ?? '') === 'login') {
    if (!nl_try_login($_POST['pw'] ?? '')) $msg = 'Wrong password.';
    else { header('Location: ./'); exit; }
} elseif ($_SERVER['REQUEST_METHOD'] === 'POST' && ($_POST['do'] ?? '') === 'logout' && nl_logged_in() && nl_csrf_ok()) {
    $_SESSION = []; session_destroy();
    header('Location: ./'); exit;
} elseif ($_SERVER['REQUEST_METHOD'] === 'POST') {
    // 0.8.27: Check in, Out, Add, trivia and Edit are sent in the background (ajax=1). Every tap has its own id
    // ("op"): when the answer got lost and the page sends the tap again, it is answered again but never done
    // twice. "net" says which net the tap was for, "age" how long ago (in ms) the finger was on the button.
    $ajax = !empty($_POST['ajax']);
    ignore_user_abort(true);
    $say = function (array $r) { header('Content-Type: application/json'); echo json_encode($r); exit; };
    $inNow = nl_logged_in(); $csrfOk = $inNow && nl_csrf_ok();
    if ($ajax && !$csrfOk) $say(['ok' => false, 'why' => $inNow ? 'csrf' : 'login']);
    if ($ajax) session_write_close();   // the page's other requests do not wait for this one
    $op = preg_match('/^[a-z0-9-]{8,60}$/', (string)($_POST['op'] ?? '')) ? (string)$_POST['op'] : '';
    $when = time() - (int)round(min(120000, max(0, (int)($_POST['age'] ?? 0))) / 1000);
    $lock = nl_lock();   // one change at a time, so a background lookup and an Add never overwrite each other
    $do = $_POST['do'] ?? '';
    // the end of every tap: save (with the tap's id in the same save), then answer the page or go back to it
    $fin = function (array &$net, array $r = [], $url = './', $changed = true, $again = false, $after = null) use ($ajax, $op, $say) {
        $r += ['ok' => true];
        // 0.8.27: a tap that changed nothing (not counted, line gone) is remembered too: when its answer gets lost and it
        // is sent again later, it must not count then
        if ($changed || ($op !== '' && !$again)) {
            if ($op !== '') {
                $ops = array_filter(is_array($net['ops'] ?? null) ? $net['ops'] : [], function ($o) { return is_array($o) && time() - (int)($o[0] ?? 0) < 600; });
                $ops[$op] = [time(), $r];
                $net['ops'] = array_slice($ops, -300, null, true);
            }
            if (!nl_save_net($net, !$changed)) $r = ['ok' => false, 'why' => 'save'];
        }
        // 0.8.32: what belongs to this change but is kept in another file (My regulars): only once the net is saved
        if ($after && $r['ok']) { [$more, $url] = $after($url); $r += $more; }
        if ($ajax) $say($r + ['sv' => (int)($net['sv'] ?? 0)]);
        header('Location: ' . (($r['why'] ?? '') === 'save' ? './?nosave=1' : $url)); exit;
    };
    if (!$inNow) {
        $msg = 'Please log in.';
    } elseif (!$csrfOk) {
        $msg = 'The page was out of date. Please try again.';
    } elseif (!$lock) {   // 0.8.32: never change anything without the lock
        if ($ajax) $say(['ok' => false, 'why' => 'lock']);
        $msg = NL_NOLOCK;
    } else {
        $act = nl_active();
        $late = isset($_POST['net']) && (!$act || $act[0] !== $_POST['net']);   // for a net that has ended: never put in the next one
        if ($ajax && (!$act || $late)) $say(['ok' => false, 'why' => 'ended']);
        if ($late) {
            $msg = 'That net has ended, so nothing was changed.';
        } elseif ($do === 'start' && !$act) {
            $nodes = nl_conf()['NODES'];
            $node = (string)($_POST['node'] ?? '');
            if (!in_array($node, $nodes, true)) $msg = 'Pick one of your nodes.';
            else {
                $t = time();
                $net = ['id' => date('Ymd-His', $t), 'name' => nl_clean($_POST['name'] ?? '') ?: 'Net', 'node' => $node,
                        'netcontrol' => strtoupper(nl_clean($_POST['nc'] ?? '', 15)), 'start' => $t, 'walkins' => [], 'edits' => []];
                // My regulars go on the list, NOT checked in: net control taps Check in when each one comes on the air
                // 0.8.16: only My regulars go on the list ahead of time (no longer everyone typed in at the last net).
                // Stations connected right now (the ones Connect Lookup shows) come on by themselves as linked lines.
                $pre = [];
                foreach (nl_my_regulars() as $c => $name) $pre[$c] = ['name' => $name, 'loc' => ''];
                foreach ($pre as $c => $v)
                    $net['walkins'][] = ['call' => $c, 'name' => $v['name'], 'loc' => $v['loc'], 'note' => '', 'via' => 'RF', 'time' => $t, 'wait' => true];
                if (nl_clean($_POST['name'] ?? '') !== '') nl_save_setting('netname', $net['name']);   // 0.8.9: kept for the next net
                if (nl_load_net($net['id'])) $msg = 'Please wait a second and press Start Net again.';
                elseif (!nl_save_net($net) || !nl_put(NL_NETS . '/active.tmp', $net['id'] . ' ' . $node . "\n", NL_NETS . '/active')) {
                    @unlink(nl_net_file($net['id']));   // 0.8.32: a net that did not start is not left in the list
                    $msg = 'Could not start the net (cannot write ' . NL_NETS . '). The node\'s disk may be full.';
                }
                else { header('Location: ./'); exit; }
            }
        } elseif ($do === 'delnet') {
            // delete one past net (its file in nets/; the logger tidies its own log of it later)
            $id = (string)($_POST['id'] ?? '');
            if (!preg_match(NL_ID_RE, $id) || ($act && $act[0] === $id)) $msg = 'That net cannot be deleted while it is running.';
            elseif (!is_file(nl_net_file($id)) || !@unlink(nl_net_file($id))) $msg = 'Could not delete that net.';
            else { header('Location: ./'); exit; }
        } elseif ($act && ($net = nl_load_net($act[0]))) {
            if ($op !== '' && isset($net['ops'][$op][1])) $fin($net, (array)$net['ops'][$op][1] + ['again' => true], './', false, true);   // this tap is already in
            if ($do === 'end') {
                $net['end'] = time();
                unset($net['summary'], $net['ops']);
                nl_summary($net);   // what it logged, for next time's regulars and fill-in
                if (!nl_save_net($net)) $msg = 'The net could not be saved, so it is still running. Check that the node\'s disk is not full, then press End Net again.';   // 0.8.24
                else {
                    $rgok = nl_regulars_add_rf($net);   // 0.8.13: tonight's RF check-ins go on My regulars
                    if (!@unlink(NL_NETS . '/active') && is_file(NL_NETS . '/active')) $msg = 'The net is saved, but it could not be closed. Press End Net again.';   // 0.8.32
                    else {
                    nl_chat_clear($net['id']);   // 0.8.28: the chat ends with the net
                    header('Location: roster.php?id=' . urlencode($net['id']) . ($rgok ? '' : '&regs=0')); exit;   // 0.8.32: not saved: the roster says so
                    }
                }
            } elseif ($do === 'walkin') {
                $c = nl_fix_call(nl_clean($_POST['call'] ?? '', 15));
                if ($c === '') { $msg = 'Type a call sign for the check-in.'; if ($ajax) $say(['ok' => false, 'why' => 'gone']); }
                elseif (!nl_real_call($c)) { $msg = $c . ' is not a full call sign, so it was not added.'; if ($ajax) $say(['ok' => false, 'why' => 'call']); }   // 0.8.31
                else {
                    // a call sign seen in an earlier net gets its name and place filled in
                    $kn = nl_known()[nl_callsign($c)] ?? null;
                    if ($kn && nl_clean($_POST['name'] ?? '') === '') $_POST['name'] = $kn['name'];
                    if ($kn && nl_clean($_POST['loc'] ?? '') === '') $_POST['loc'] = $kn['loc'];
                    // still no name: look it up online right now (QRZ if set up, else HamDB), so it shows at once
                    // what this node already knows is filled in at once (no internet); anything missing is
                    // looked up online by the page in the background right after, so net control never waits
                    $kw = nl_who($c);
                    if (nl_clean($_POST['name'] ?? '') === '') $_POST['name'] = $kw[0];
                    if (nl_clean($_POST['loc'] ?? '') === '') $_POST['loc'] = $kw[1] ?: $kw[2];
                    $wl = ['call' => $c, 'name' => nl_clean($_POST['name'] ?? ''), 'loc' => nl_clean($_POST['loc'] ?? ''),
                           'note' => nl_clean($_POST['note'] ?? ''), 'via' => (($_POST['via'] ?? 'RF') === 'RF' ? 'RF' : 'hand'), 'time' => max((int)$net['start'], $when)];
                    // One line per call sign: a call sign already on the list (waiting, checked in or checked out)
                    // never gets a second line. Waiting or checked out: that line is checked in now. Already
                    // checked in: nothing changes (blank name or town filled in). Two people pressing Add at the
                    // same moment are safe: every change waits its turn (nets/.lock), so the second one finds the first.
                    $dup = nl_find_walkin($net, $c);
                    $already = '';
                    $back = nl_link_back_in($net, $c);   // 0.8.24: checked out as a linked station, now back in
                    $go = $c;   // 0.8.3: the page jumps down to this call sign's line after Add
                    if ($dup !== null) {
                        $d = &$net['walkins'][$dup];
                        if (trim((string)($d['name'] ?? '')) === '' && $wl['name'] !== '') $d['name'] = $wl['name'];
                        if (trim((string)($d['loc'] ?? '')) === '' && $wl['loc'] !== '') $d['loc'] = $wl['loc'];
                        if (!empty($d['wait']) || !empty($d['out'])) {
                            if (!empty($d['wait'])) $d['time'] = max((int)$net['start'], $when);
                            unset($d['wait'], $d['out']);
                            nl_note_change($net, $d['call'] ?? $c, 'in');
                        } elseif ($back) nl_note_change($net, $d['call'] ?? $c, 'in');
                        else $already = nl_callsign($d['call'] ?? '') ?: strtoupper((string)($d['call'] ?? ''));
                        $go = strtoupper((string)($d['call'] ?? $c));
                        unset($d);
                    } else {
                        nl_add_line($net, $wl);
                        nl_note_change($net, $c, $back ? 'in' : 'add');
                    }
                    $fin($net, ['go' => $go] + ($already !== '' ? ['already' => $already] : []),
                        './?rf=1&go=' . rawurlencode($go) . ($already !== '' ? '&already=' . rawurlencode($already) : ''));   // the RF box is ready for the next call sign
                }
            } elseif ($do === 'rfout') {
                // an RF (typed-in) check-in checks out: the time out is stamped now. Tap again = back in.
                // 0.8.8: a checked-in linked station (EchoLink, AllStar, web) checks out the same way.
                $keys = array_slice(array_filter(explode(',', (string)($_POST['key'] ?? ''))), 0, 20);
                $out = !empty($_POST['out']);
                $lc = (string)($_POST['call'] ?? ''); $lch = false; $hit = false;
                foreach ($keys as $k) if ($k[0] !== 'w' && preg_match('/^[0-9A-Za-z-]{1,20}$/', $k) && !empty($net['edits'][$k]['ci'])) {
                    $hit = true;
                    $e = &$net['edits'][$k];
                    if ($out && empty($e['co'])) { $e['co'] = $when; $lch = true; }
                    elseif (!$out && !empty($e['co'])) { unset($e['co']); $lch = true; }
                    unset($e);
                }
                if ($lch) nl_note_change($net, $lc, $out ? 'out' : 'in');
                foreach ($keys as $k) if (($wi = nl_tapped_line($net, $k, $lc)) !== null) {
                    $hit = true;
                    $w = &$net['walkins'][$wi];
                    $wc = (string)($w['call'] ?? '');
                    if (!empty($w['wait'])) { if (!$out) { unset($w['wait'], $w['out']); $w['time'] = max((int)$net['start'], $when); nl_note_change($net, $wc, 'in'); } }   // on the list: Check in now
                    elseif ($out) { if (empty($w['out'])) { nl_note_change($net, $wc, 'out'); $w['out'] = max((int)($w['time'] ?? 0), $when, 1); } }
                    elseif (!empty($w['out'])) { unset($w['out']); nl_note_change($net, $wc, 'in'); }
                    unset($w);
                }
                $fin($net, $hit ? [] : ['ok' => false, 'why' => 'gone'], './', $hit);
            } elseif ($do === 'ci') {
                // tap to mark a linked station as an official check-in (tap again to take it back)
                $keys = array_slice(array_filter(explode(',', (string)($_POST['key'] ?? ''))), 0, 20);
                $on = !empty($_POST['on']);
                $was = false;
                foreach ($keys as $k) if (preg_match('/^[0-9A-Za-z-]{1,20}$/', $k)) { $was = $was || !empty($net['edits'][$k]['ci']); $net['edits'][$k] = array_merge($net['edits'][$k] ?? [], ['ci' => $on]); unset($net['edits'][$k]['co']); }
                if ($keys && $was !== $on) nl_note_change($net, (string)($_POST['call'] ?? ''), $on ? 'in' : 'undo');
                $fin($net);
            } elseif ($do === 'trivia') {
                // a trivia point for a correct answer (d=1), or one taken back (d=-1). The page sends it in the
                // background (ajax=1) so there is no reload; without JavaScript it is a normal form.
                // 0.8.6: two screens (net control and a helper) tapping the same station for one answer count once:
                // a +1 for a call sign within NL_TRIVIA_GAP seconds of the last +1 (from any screen) is not added.
                // Every change waits its turn (nets/.lock), so two taps at the same moment are safe too.
                $tc = nl_callsign((string)($_POST['call'] ?? '')); $td = (int)($_POST['d'] ?? 1) < 0 ? -1 : 1; $dup = false;
                if (!isset($net['tvlast']) || !is_array($net['tvlast'])) $net['tvlast'] = [];
                // 0.8.17: a checked-out station is out of the trivia game: no more points (it keeps the ones it has).
                // Its button is gone; this catches a tap from a screen that has not refreshed yet.
                $tvout = false;
                if ($tc !== '' && $td > 0) foreach (nl_roster($net, true, false)['rows'] as $x) if (nl_callsign($x['call']) === $tc && !empty($x['rfout'])) $tvout = true;
                if ($tvout) $sc = nl_trivia_score($net, $tc);
                elseif ($tc !== '' && $td > 0 && abs($when - (int)($net['tvlast'][$tc] ?? 0)) < NL_TRIVIA_GAP) { $dup = true; $sc = nl_trivia_score($net, $tc); }
                else {
                    $sc = nl_trivia_add($net, $tc, $td);
                    if ($sc !== null) {
                        if ($td > 0) $net['tvlast'][$tc] = max($when, (int)($net['tvlast'][$tc] ?? 0)); else unset($net['tvlast'][$tc]);   // taken back: a new tap counts at once
                        nl_note_change($net, $tc, $td > 0 ? 'trivia' : 'untrivia');
                    }
                }
                $fin($net, ['ok' => $sc !== null, 'score' => (int)$sc, 'dup' => $dup] + ($tvout ? ['out' => true] : []) + ($sc === null ? ['why' => 'gone'] : []), './', $sc !== null && !$dup && !$tvout);
            } elseif ($do === 'trivia_set') {
                $ok = nl_save_setting('trivia', !empty($_POST['on']) ? 'on' : 'off');   // only hides or shows the column; scores are kept
                if ($ok) { header('Location: ./'); exit; }
                $msg = NL_NOSAVE;
            } elseif ($do === 'sync_set') {
                $ok = nl_save_setting('sync', !empty($_POST['on']) ? 'on' : 'off');   // only the flash and banner; changes are noted either way
                if ($ok) { header('Location: ./'); exit; }
                $msg = NL_NOSAVE;
            } elseif ($do === 'sort') {
                $ok = nl_save_setting('sort', ($_POST['by'] ?? '') === 'name' ? 'name' : 'time');   // remembered for the next nets too
                if ($ok) { header('Location: ./'); exit; }
                $msg = NL_NOSAVE;
            } elseif ($do === 'merge') {
                $net['merge'] = !empty($_POST['on']);
                $ok = nl_save_net($net);
                if ($ok) { header('Location: ./'); exit; }
                $msg = NL_NOSAVE;
            } elseif ($do === 'edit') {
                $keys = array_slice(array_filter(explode(',', (string)($_POST['key'] ?? ''))), 0, 20);
                $vals = ['call' => nl_fix_call(nl_clean($_POST['call'] ?? '', 15)), 'name' => nl_clean($_POST['name'] ?? ''),
                         'loc' => nl_clean($_POST['loc'] ?? ''), 'note' => nl_clean($_POST['note'] ?? '')];
                // one line can stand for several (one line per call sign): change them all.
                // Delete: a typed check-in is removed; a linked station is left off this net's list and roster
                // (its link times stay in the log, so nothing else changes).
                $del = !empty($_POST['remove']);
                // a call sign fixed with Edit and no name typed: look the new call sign up right away
                if (!$del && $vals['call'] !== '') {   // known on this node: filled in at once; otherwise looked up in the background
                    $kw = nl_who($vals['call']);
                    if ($vals['name'] === '') $vals['name'] = $kw[0];
                    if ($vals['loc'] === '') $vals['loc'] = $kw[1] ?: $kw[2];
                }
                $oc = (string)($_POST['oldcall'] ?? ''); $hit = false;
                foreach ($keys as $k) {
                    if ($k[0] === 'w' && ctype_digit(substr($k, 1))) {
                        if (($wi = nl_tapped_line($net, $k, $oc)) === null) continue;   // deleted or changed on another screen meanwhile
                        $hit = true;
                        if ($del) nl_drop_line($net, $wi);
                        else { foreach ($vals as $f => $v) $net['walkins'][$wi][$f] = $v; unset($net['walkins'][$wi]['lk']); }
                    } elseif (preg_match('/^[0-9A-Za-z-]{1,20}$/', $k)) {
                        $hit = true;
                        $net['edits'][$k] = $del ? array_merge($net['edits'][$k] ?? [], ['hide' => true, 'ci' => false])
                                                 : array_merge($net['edits'][$k] ?? [], $vals, ['hide' => false]);
                    }
                }
                if (!$hit) $fin($net, ['ok' => false, 'why' => 'gone'], './', false);
                if (!$del && $vals['call'] !== '') nl_trivia_move($net, (string)($_POST['oldcall'] ?? ''), $vals['call']);   // points follow the fixed call sign
                if ($del && $keys) nl_note_change($net, (string)($_POST['oldcall'] ?? '') ?: (string)($_POST['call'] ?? ''), 'del');
                // My regulars, after the net is saved (0.8.32): when the net cannot be saved, this list stays as it is too
                $regs = function ($url) use ($del, $keys, $vals) {
                    $old = (string)($_POST['oldcall'] ?? '');
                    if ($del) return $keys && !nl_regulars_remove($old ?: (string)($_POST['call'] ?? '')) ? [['noregs' => true], './?regs=0'] : [[], $url];   // 0.8.13: off My regulars too
                    // 0.8.14: Add to My regulars (the call sign and name in the box; a name already there is kept unless one is typed)
                    if (empty($_POST['addreg']) || ($rc = nl_callsign($vals['call'] ?: $old)) === '') return [[], $url];
                    $rl = nl_my_regulars();
                    $rn = $vals['name'] !== '' ? $vals['name'] : nl_real_name($rc);   // the name in the box, else the looked-up name (QRZ or HamDB)
                    if (!isset($rl[$rc]) || $rn !== '') $rl[$rc] = $rn !== '' ? $rn : ($rl[$rc] ?? '');
                    return nl_save_my_regulars($rl) ? [['reg' => $rc], './?reg=' . rawurlencode($rc)] : [['noregs' => true], './?regs=0'];
                };
                $fin($net, [], './', true, false, $regs);
            }
        }
    }
}

$in = nl_logged_in();
$act = $in ? nl_active() : null;
$net = $act ? nl_load_net($act[0]) : null;

// ---------------------------------------------------------------- the live list (also sent alone for the page's auto-refresh)
function live_table(array $net) {
    global $ROWS;
    $r = nl_roster($net);
    $rows = $ROWS = $r['rows'];
    $myRegs = nl_my_regulars();   // 0.8.14: the Edit box shows whether a station is on My regulars
    $tv = nl_trivia_on();
    if (nl_sort_mode() === 'name') $rows = nl_sort_by_name($rows);
    // 0.8.29 (Jerry's ask): whoever has left goes to the bottom, the newest at the very end; back on = back in their place
    $left = array_filter($rows, function ($x) { return $x['gone']; });
    usort($left, function ($a, $b) { return $a['lo'] <=> $b['lo']; });
    $rows = array_merge(array_values(array_filter($rows, function ($x) { return !$x['gone']; })), $left);
    $on = 0; $ci = 0; $nw = 0; foreach ($rows as $x) { if ($x['on'] || !empty($x['linked'])) $on++; if ($x['ci']) $ci++; if (!empty($x['new'])) $nw++; }
    ob_start();
    echo '<p class="count"><b>' . $ci . '</b> checked in, <b>' . $on . '</b> linked now, <b>' . count($rows) . '</b> stations in all' . ($nw ? ', <b class="newc">' . $nw . ' new</b>' : '') . '. Updated ' . h(date('g:i:s A')) . '.</p>';
    echo '<p class="dim">Tap <b>Check in</b> when a linked station checks in on the air. Lines put on the list ahead of time are not checked in until you tap their <b>Check in</b>. Tap a checked-in station\'s green <b>&#10003;</b> to check them out (tap <b>Out</b> to check back in). This works for RF, EchoLink and AllStar.</p>';
    if (!$rows) { echo '<p class="dim">No one yet. Stations show up here a few seconds after they link to node ' . h($net['node']) . '.</p>'; return ob_get_clean(); }
    echo '<table class="list live"><thead><tr><th>#</th><th></th><th>Call</th><th>Name</th><th>Location</th><th>Node</th><th>In</th><th>Out</th><th>Min</th><th></th>' . ($tv ? '<th class="tvh">Trivia</th>' : '') . '<th class="endc">Call</th></tr></thead><tbody>';
    // the link that came on last, for the notice at the top
    $newest = function ($l) {
        usort($l, function ($a, $b) { return (int)substr(strrchr($b, '@'), 1) <=> (int)substr(strrchr($a, '@'), 1); });
        $n = (string)strstr($l[0] ?? '', '@', true);
        return preg_match('/^3[0-9]{6}$/', $n) ? 'EchoLink' : (ctype_digit($n) ? 'AllStar ' . $n : 'web');
    };
    $i = 0;
    foreach ($rows as $x) {
        $i++;
        $cls = $x['on'] ? 'on' : ($x['hand'] ? 'hand' . (!empty($x['rfout']) ? ' rfout' : '') . (!empty($x['waiting']) ? ' waiting' : '') : 'left' . (!empty($x['rfout']) ? ' rfout' : ''));
        $call = $x['call'] !== '' ? '<a href="https://www.qrz.com/db/' . rawurlencode($x['call']) . '" target="_blank" rel="noopener">' . h($x['call']) . '</a>' : '<span class="dim">?</span>';
        $tok = '<input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '"><input type="hidden" name="do" value="ci"><input type="hidden" name="key" value="' . h(implode(',', $x['keys'])) . '"><input type="hidden" name="call" value="' . h($x['call']) . '">';
        $rfk = h(implode(',', array_filter($x['keys'], function ($k) { return $k[0] === 'w'; })));
        $rft = '<input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '"><input type="hidden" name="do" value="rfout"><input type="hidden" name="key" value="' . $rfk . '"><input type="hidden" name="call" value="' . h($x['call']) . '">';
        $rfa = '<input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '"><input type="hidden" name="do" value="rfout"><input type="hidden" name="key" value="' . h(implode(',', $x['keys'])) . '"><input type="hidden" name="call" value="' . h($x['call']) . '">';
        $rfl = strpos($x['via'], 'RF') !== false ? 'RF' : 'In';
        if ($x['hand'] && !empty($x['waiting'])) $cib = '<form method="post">' . $rft . '<button class="ci" title="Not in yet. Tap when they are on the air">Check in<small>out now</small></button></form>';
        elseif ($x['hand'] && !empty($x['rfout'])) $cib = '<form method="post">' . $rft . '<button class="ci out" title="Checked out. Tap to check back in">Out<small>tap = back in</small></button></form>';
        elseif ($x['hand']) $cib = '<form method="post">' . $rft . '<input type="hidden" name="out" value="1"><button class="ci yes" title="Checked in. Tap to check out">&#10003; ' . $rfl . '<small>tap = out</small></button></form>';
        // 0.8.8: linked stations (EchoLink, AllStar, web) check out like RF once checked in
        // 0.8.29: every connection of theirs is gone: a red "Left", whatever they were. A tap does what it did before
        elseif ($x['gone'] && !empty($x['rfout'])) $cib = '<form method="post">' . $rfa . '<button class="ci out gone" title="Checked out, and has left (not linked any more). Tap to check back in">Left<small>checked out</small></button></form>';
        elseif ($x['ci'] && !empty($x['rfout'])) $cib = '<form method="post">' . $rfa . '<button class="ci out" title="Checked out. Tap to check back in">Out<small>tap = back in</small></button></form>';
        elseif ($x['ci'] && $x['gone']) $cib = '<form method="post">' . $rfa . '<input type="hidden" name="out" value="1"><button class="ci yes gone" title="Checked in, and has left (not linked any more). Tap to check out">Left<small>&#10003; checked in</small></button></form>';
        elseif ($x['gone']) $cib = '<form method="post">' . $tok . '<input type="hidden" name="on" value="1"><button class="ci gone" title="Has left (not linked any more), was not checked in. Tap to check in">Left<small>tap = check in</small></button></form>';
        elseif ($x['ci']) $cib = '<form method="post">' . $rfa . '<input type="hidden" name="out" value="1"><button class="ci yes" title="Checked in. Tap to check out">&#10003; In<small>tap = out</small></button></form>';
        else $cib = '<form method="post">' . $tok . '<input type="hidden" name="on" value="1"><button class="ci">Check in</button></form>';
        if (!empty($x['new'])) $call .= ' <span class="newtag">New</span>';
        if (!empty($x['justin'])) $call .= ' <span class="justtag">' . ($x['back'] ? 'Back on' : 'Just in: tap Check in') . '</span>';
        // a typed-in line with no name or town that was not asked about yet: the page looks it up in the background
        $lkk = ($x['hand'] && empty($x['lk']) && nl_callsign($x['call']) !== '' && ($x['name'] === '' || $x['loc'] === '')) ? implode(',', array_filter($x['keys'], function ($k) { return $k[0] === 'w'; })) : '';
        echo '<tr' . ($lkk !== '' ? ' data-lk="' . h($lkk) . '"' : '') . ' class="' . $cls . ($x['ci'] ? ' isci' : '') . (!empty($x['new']) ? ' isnew' : '') . (!empty($x['justin']) ? ' justin" data-n="' . h($x['name']) . '" data-v="' . h($newest($x['lnk'])) : '') . '" data-j="' . h(implode(',', $x['lnk'])) . '" data-k="' . h(implode(',', $x['keys'])) . '" data-c="' . h(strtoupper($x['call'])) . '"><td>' . $i . '</td><td>' . $cib . '</td><td>' . $call . ($x['note'] !== '' ? '<div class="note">' . h($x['note']) . '</div>' : '') . '</td>';
        echo '<td>' . h($x['name']) . '</td><td>' . h($x['loc']) . '</td>';
        echo '<td>' . ($x['hand'] ? '<span class="via">' . h($x['via']) . '</span>' : h($x['act'] ? implode(', ', $x['act']) : $x['via'])) . '</td>';   // 0.8.29: only what is on now ("web" goes away when the phone app does); left = all of it
        echo '<td>' . (!empty($x['waiting']) ? '' : h(nl_time($x['in']))) . '</td><td>' . ($x['on'] ? '<b>on now</b>' : (!empty($x['waiting']) ? '<span class="dim">not in yet</span>' : h(nl_time($x['out'])))) . '</td>';
        echo '<td>' . h($x['mins'] === null ? '' : $x['mins']) . '</td>';
        echo '<td><button type="button" class="small" data-edit="' . h(json_encode(['key' => implode(',', $x['keys']), 'call' => $x['call'], 'name' => $x['name'], 'loc' => $x['loc'], 'note' => $x['note'], 'reg' => isset($myRegs[nl_callsign($x['call'])])])) . '">Edit</button></td>';
        if ($tv) {
            // trivia: the big green button shows the correct answers so far; each tap adds one. The small minus takes one back.
            $tc = nl_callsign($x['call']);
            if ($tc === '' || !empty($x['waiting']) || !$x['ci'] || !empty($x['rfout'])) echo '<td class="tvc"></td>';   // 0.8.4: only after Check in, never just for being linked; 0.8.17: none once checked out (points kept)
            else {
                $sc = nl_trivia_score($net, $tc);
                $tvl = NL_TRIVIA_GAP - (time() - (int)($net['tvlast'][$tc] ?? 0));   // 0.8.7: seconds left in the 15 that the button stays blue
                echo '<td class="tvc"><form method="post" class="tvf">' . '<input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '"><input type="hidden" name="do" value="trivia"><input type="hidden" name="call" value="' . h($tc) . '">'
                   . '<button class="tv' . ($sc ? ' has' : '') . ($tvl > 0 ? ' recent" data-left="' . $tvl : '') . '" name="d" value="1" title="Correct answer: tap to add 1 for ' . h($tc) . '">&#10003; <b>' . $sc . '</b></button>'
                   . '<button class="tvm" name="d" value="-1" title="Take 1 back (tapped by mistake)" aria-label="Take one trivia point back from ' . h($tc) . '"' . ($sc ? '' : ' disabled') . '>&minus;</button></form></td>';
            }
        }
        // 0.8.11: the call sign again at the right end (plain text), so a tap out there lands on the right line
        // 0.8.12: the name in small letters just above it, to read at a glance
        echo '<td class="endc">' . ($x['name'] !== '' ? '<small>' . h($x['name']) . '</small>' : '') . h($x['call']) . '</td>';
        echo '</tr>';
    }
    echo '</tbody></table>';
    if ($r['gaps']) {
        foreach ($r['gaps'] as $g) echo '<p class="warn">Not logged from ' . h(nl_time($g[0])) . ' to ' . h(nl_time($g[1])) . ' (the node or the logger restarted).</p>';
    }
    return ob_get_clean();
}

// tap-to-check-in buttons for RF regulars from earlier nets (each button sends its call sign as an RF check-in)
function regulars_html(array $rows) {
    // (0.6.2) the old tap-to-check-in buttons are gone: last time's call signs are put on the list,
    // not checked in, when the net starts, and each line has its own Check in button.
    return '';
}

// 0.8.22: who is talking right now (asked about once a second by the page)
// 0.8.25: the same answer carries the net's save number: when it changed, the page gets the new list at once
if ($in && $net && ($_GET['part'] ?? '') === 'talk') {
    if (session_status() === PHP_SESSION_ACTIVE) session_write_close();   // never hold up the other requests
    header('Content-Type: application/json'); header('Cache-Control: no-store');
    echo json_encode(nl_talk($net) + ['sv' => (int)($net['sv'] ?? 0)]);
    exit;
}
// 0.8.27: the one request that keeps a screen up to date ("long poll"). The page says which list it has (v) and who
// it shows as talking (k). Nothing new: the answer waits here, up to 5 seconds, looking about 7 times a second.
// The moment anything changes the answer goes out with the new list in it, so there is no second trip.
// It only reads: no lock is held, and the login session is let go first, so a tap never waits for it.
if (($_GET['part'] ?? '') === 'sync') {
    if (session_status() === PHP_SESSION_ACTIVE) session_write_close();
    header('Content-Type: application/json');
    if (!$in) { echo '{"login":true}'; exit; }
    if (!$net || $net['id'] !== ($_GET['net'] ?? '')) { echo '{"ended":true}'; exit; }
    nl_screen_on($_GET['pid'] ?? '');   // 0.8.28: this screen is on; the chat's newest message (c) and the screens counted (s) wait here too (a page opened before 0.8.28 does not send them)
    $c = max(0, (int)($_GET['c'] ?? 0));
    $till = microtime(true) + min(5, max(0, (int)($_GET['hold'] ?? 0)));
    for (;;) {
        $v = nl_list_sig($net);   // worked out before the list, so a change in between is seen the next time
        $k = nl_talk($net)['k'];
        $ch = nl_chat_news($net['id']);
        if ($v !== ($_GET['v'] ?? '') || implode(',', $k) !== ($_GET['k'] ?? '') || (isset($_GET['s']) && ($ch['no'] > $c || (string)$ch['on'] !== $_GET['s'])) || microtime(true) >= $till) break;
        usleep(150000);
        clearstatcache();
        $a = nl_active();
        if (!$a || $a[0] !== $net['id']) { echo '{"ended":true}'; exit; }
        $net = nl_load_net($net['id']) ?: $net;
    }
    $o = ['v' => $v, 'k' => $k, 'chat' => $ch['no'] > $c ? nl_chat_since($net['id'], $c) : $ch];
    if ($v !== ($_GET['v'] ?? '')) {
        $t = live_table($net);
        $o['full'] = ['table' => $t, 'regs' => regulars_html($ROWS), 'trivia' => nl_trivia_on() ? nl_trivia_box($net, $ROWS) : '', 'sync' => nl_sync_info($net)];
    }
    if (extension_loaded('zlib') && !ini_get('zlib.output_compression')) ob_start('ob_gzhandler');   // about a tenth of the size on a slow link
    echo json_encode($o);
    exit;
}
if ($in && $net && ($_GET['part'] ?? '') === 'table') {   // (pages opened before 0.8.27 still ask for this)
    if (session_status() === PHP_SESSION_ACTIVE) session_write_close();
    header('Content-Type: application/json');
    $t = live_table($net);
    echo json_encode(['table' => $t, 'regs' => regulars_html($ROWS), 'trivia' => nl_trivia_on() ? nl_trivia_box($net, $ROWS) : '', 'sync' => nl_sync_info($net)]);
    exit;
}

// ---------------------------------------------------------------- page
nl_page_head($net ? $net['name'] . ' - Net Logger' : 'Net Logger');
echo '<header><h1>Net Logger</h1>' . nl_ver_html();
if ($in) echo '<a class="hlink" href="regulars.php">My regulars</a>';
if ($in) echo '<form method="post" class="logout"><input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '"><button name="do" value="logout" class="link">Log out</button></form>';
echo '</header><main>';
if ($msg !== '') echo '<p class="warn">' . h($msg) . '</p>';
if ($in && $msg === '' && ($rg = nl_callsign($_GET['reg'] ?? '')) !== '') echo '<p class="ok">' . h($rg) . ' is on My regulars now.</p>';   // 0.8.14
if ($in && $msg === '' && !empty($_GET['nosave'])) echo '<p class="warn">' . h(NL_NOSAVE) . '</p>';   // 0.8.32
if ($in && $msg === '' && ($_GET['regs'] ?? '') === '0') echo '<p class="warn">' . h(NL_NOREGS) . '</p>';   // 0.8.32
if ($in && $msg === '' && ($al = nl_callsign($_GET['already'] ?? '')) !== '') echo '<p class="warn">' . h($al) . ' was already checked in. Nothing was added (one line per call sign).</p>';
$tok = '<input type="hidden" name="csrf" value="' . h($_SESSION['csrf'] ?? '') . '">' . ($net ? '<input type="hidden" name="net" value="' . h($net['id']) . '">' : '');

if (!$in) {
    echo '<form method="post" class="box"><h2>Log in</h2><input type="hidden" name="do" value="login">';
    echo '<label>Password <input type="password" name="pw" autofocus autocomplete="current-password"></label> <button>Log in</button></form>';
} elseif ($net) {
    $mins = (int)floor((time() - $net['start']) / 60);
    // the page settings. 0.8.23: one thin line in small print at the very top (Jerry's pick), so the net box,
    // RF check-in, Search and Trivia leaders under it can all stay on the screen
    echo '<div class="box settings" aria-label="Settings">';
    $merge = !isset($net['merge']) || $net['merge'];
    echo '<form method="post" class="switch">' . $tok . '<input type="hidden" name="do" value="merge"><input type="hidden" name="on" value="' . ($merge ? '' : '1') . '">';
    echo 'One line per call sign: <b>' . ($merge ? 'On' : 'Off') . '</b> <button class="small">' . ($merge ? 'Show every node' : 'Turn on') . '</button></form>';
    echo '<p class="switch">Sound when someone links in: <b id="sndstate">On</b> <button type="button" class="small" id="sndbtn">Turn off</button></p>';
    // 0.8.22: go to the line of who is talking (kept on this phone/computer, like the sound)
    echo '<p class="switch">Go to who is talking: <b id="tgostate">On</b> <button type="button" class="small" id="tgobtn">Turn off</button></p>';
    $tvOn = nl_trivia_on();
    echo '<form method="post" class="switch">' . $tok . '<input type="hidden" name="do" value="trivia_set"><input type="hidden" name="on" value="' . ($tvOn ? '' : '1') . '">';
    echo 'Trivia scores: <b>' . ($tvOn ? 'On' : 'Off') . '</b> <button class="small">' . ($tvOn ? 'Turn off' : 'Turn on') . '</button>' . ($tvOn ? '' : ' <span class="dim">(scores already given are kept)</span>') . '</form>';
    $syOn = nl_sync_on();
    echo '<form method="post" class="switch">' . $tok . '<input type="hidden" name="do" value="sync_set"><input type="hidden" name="on" value="' . ($syOn ? '' : '1') . '">';
    echo 'Sync notices: <b>' . ($syOn ? 'On' : 'Off') . '</b> <button class="small">' . ($syOn ? 'Turn off' : 'Turn on') . '</button> <span class="dim">(a line flashes when a helper on another screen adds or checks in a call sign)</span></form>';
    $byName = nl_sort_mode() === 'name';
    echo '<form method="post" class="switch">' . $tok . '<input type="hidden" name="do" value="sort"><input type="hidden" name="by" value="' . ($byName ? 'time' : 'name') . '">';
    echo 'Sort: <b>' . ($byName ? 'by first name (A to Z)' : 'order they came in') . '</b> <button class="small">' . ($byName ? 'Sort by time in' : 'Sort by first name') . '</button></form>';
    // 0.8.26: End Net is at the very end of this line, red, as small as the other buttons (Jerry's pick), so the net box has more room for the notes
    echo '<form method="post" class="switch endnet" onsubmit="return confirm(\'End the net now?\')">' . $tok . '<button name="do" value="end" class="small end">End Net</button></form>';
    echo '</div>';
    echo '<div class="stick">';
    echo '<section class="box running"><h2>' . h($net['name']) . '</h2>';
    echo '<p>Started ' . h(date('D M j, g:i A', $net['start'])) . ' on node ' . h($net['node']) . ' (' . $mins . ' min ago)';
    if (!empty($net['netcontrol'])) echo '. Net control: <b>' . h($net['netcontrol']) . '</b>';
    echo '.</p>';
    // 0.8.0 blue note (a helper's change, a trivia point already given): 0.8.21 shows it here, in the white space
    // right of "Net control" (Jerry's pick). Scrolled down, it floats at the top of the screen as before.
    // 0.8.23: all the notes (blue, green, yellow) sit together in the white space right of "Net control",
    // and this box stays on the screen with RF check-in, Search and Trivia leaders
    echo '<div class="notes">';
    // 0.8.24: shown when the page cannot reach the node, so an old list is never taken for a live one
    echo '<div id="offnote" class="offnote" role="alert" hidden></div>';
    // 0.8.27: taps that could not be sent yet (they are kept and sent by themselves)
    echo '<div id="waitnote" class="offnote waitnote" role="status" hidden></div>';
    // 0.8.29: the notes that come and go have their own place, so the list under it never moves when one shows
    echo '<div class="pops"><div class="popin">';
    // 0.8.18: "just connected" notice (AllStar / EchoLink only), 5 seconds, yellow since 0.8.21
    echo '<p id="joined" class="joined" role="status" hidden></p>';
    echo '<div id="syncnote" class="syncnote" role="status" aria-live="polite" hidden></div>';
    echo '</div></div>';
    echo '</div>';
    echo '</section>';
    $sig = nl_list_sig($net);
    $live = live_table($net);
    // 0.8.3: RF check-in, Search call sign (half as wide) and Trivia leaders side by side (one under the other on a phone)
    echo '<div class="pair">';
    // RF check-ins: stations on the repeater are not nodes, so Asterisk cannot see them. Net control types the call sign here.
    echo '<form method="post" class="box rf">' . $tok . '<input type="hidden" name="do" value="walkin"><input type="hidden" name="via" value="RF">';
    echo '<label>RF check-in (through the repeater) <span class="row"><input name="call" maxlength="15" autocapitalize="characters" autocomplete="off" placeholder="Call sign" list="calls" required' . (!empty($_GET['rf']) && empty($_GET['go']) ? ' autofocus' : '') . '>';
    echo '<button>Add</button></span></label><p class="dim">Type the call sign and press Add (or Enter): they are checked in now. Your regulars are already on the list: just tap their <b>Check in</b>.</p></form>';
    echo nl_chat_html();   // 0.8.28: right end of the row on a computer, under RF check-in on a phone
    // find a call sign in a long list: filters right here in the browser (no page load), kept through the 10-second refresh
    echo '<div class="box findbox"><label for="sq">Search call sign</label><span class="row"><input type="search" id="sq" maxlength="15" autocapitalize="characters" autocomplete="off" autocorrect="off" spellcheck="false" placeholder="Like 4JL" enterkeyhint="search">';
    echo '<button type="button" class="small" id="sqx">Clear</button></span><p class="dim" id="sqn">Shows only the stations that match. Clear the box to see everyone.</p></div>';
    // who is winning the trivia (refreshed with the list)
    echo '<section class="box trivia" id="trivbox">' . (nl_trivia_on() ? nl_trivia_box($net, $ROWS) : '') . '</section>';
    echo '</div>';
    echo '</div>';   // .stick
    echo '<form method="post" class="box regbox" id="regs">' . $tok . '<input type="hidden" name="do" value="walkin"><input type="hidden" name="via" value="RF"><div id="regin">' . regulars_html($ROWS) . '</div></form>';
    echo '<section id="live" data-net="' . h($net['id']) . '" data-v="' . h($sig) . '" data-sync="' . h(json_encode(nl_sync_info($net))) . '" data-nc="' . h(nl_nc_call($net)) . '">' . $live . '</section>';
    // fill-in list for the call sign boxes: everyone seen in earlier nets
    echo '<datalist id="calls">';
    foreach (nl_known() as $c => $v) echo '<option value="' . h($c) . '">' . h(trim($v['name'] . ', ' . $v['loc'], ', ')) . '</option>';
    echo '</datalist>';
    echo '<details class="box"><summary>Add a check-in with more details</summary><form method="post" class="grid">' . $tok . '<input type="hidden" name="do" value="walkin">';
    echo '<label>Call sign <input name="call" maxlength="15" autocapitalize="characters" list="calls" required></label><label>Name <input name="name" maxlength="60" placeholder="filled in if known"></label>';
    echo '<label>Location <input name="loc" maxlength="60"></label><label>Note <input name="note" maxlength="60" placeholder="mobile, traffic, short time"></label>';
    echo '<label>How they checked in <select name="via"><option value="RF">RF (repeater)</option><option value="hand">Other (phone, late, by email)</option></select></label>';
    echo '<button>Add</button></form></details>';
    echo '<dialog id="ed"><form method="post" class="grid">' . $tok . '<input type="hidden" name="do" value="edit"><input type="hidden" name="key"><input type="hidden" name="oldcall">';
    echo '<h3>Fix this check-in</h3><label>Call sign <input name="call" maxlength="15"></label><label>Name <input name="name" maxlength="60"></label>';
    echo '<label>Location <input name="loc" maxlength="60"></label><label>Note <input name="note" maxlength="60"></label>';
    echo '<div><button>Save</button> <button type="button" class="link" onclick="this.closest(\'dialog\').close()">Cancel</button></div>';
    // 0.8.14: one tap puts this station on My regulars (saves the call sign and name shown above, and any fix typed)
    echo '<div class="regrow"><button name="addreg" value="1" class="addreg" id="regbtn">Add to My regulars</button> <span class="dim" id="regis" hidden>&#10003; Already on My regulars</span></div>';
    echo '<div class="delrow"><button name="remove" value="1" class="del" id="delbtn">Delete this check-in</button>';
    echo '<p class="dim">Takes this line off tonight\'s list and the roster. Use it for a call sign typed in by mistake.</p></div></form></dialog>';
} else {
    $c = nl_conf();
    echo '<form method="post" class="box grid">' . $tok . '<input type="hidden" name="do" value="start"><h2>Start a net</h2>';
    // 0.8.9: the net name box keeps the last name typed (e.g. 2 CENT NET) until someone types a new one
    $lastName = (string)(nl_settings()['netname'] ?? '');
    if ($lastName === '') foreach (nl_all_nets() as $pn) { $lastName = (string)($pn['name'] ?? ''); break; }   // before 0.8.9: the newest saved net
    echo '<label>Net name <input name="name" maxlength="60" placeholder="Tuesday Night Net" value="' . h($lastName) . '" required></label>';
    echo '<label>Net control <input name="nc" maxlength="15" autocapitalize="characters" value="' . h($c['NETCONTROL'] ?? '') . '"></label>';
    if (count($c['NODES']) > 1) {
        echo '<label>Node <select name="node">';
        foreach ($c['NODES'] as $n) echo '<option>' . h($n) . '</option>';
        echo '</select></label>';
    } elseif ($c['NODES']) {
        echo '<input type="hidden" name="node" value="' . h($c['NODES'][0]) . '"><p>Node ' . h($c['NODES'][0]) . '</p>';
    } else {
        echo '<p class="warn">No node is set in ' . h(NL_CONF) . '. Run the installer again.</p>';
    }
    echo '<button class="start">Start Net</button><p class="dim">Stations that link (AllStar, EchoLink, web) are logged, but are not checked in until you tap their <b>Check in</b>.</p></form>';
    // past nets, newest first, with a search box (date, net name or call sign)
    $q = trim((string)($_GET['q'] ?? ''));
    $all = array_values(array_filter(nl_all_nets(), function ($n) { return !empty($n['end']); }));
    echo '<section class="box"><h2>Past nets</h2>';
    if ($all) {
        echo '<form method="get" class="search"><input name="q" value="' . h($q) . '" placeholder="Search: net name, call sign, or date like Dec 6" autocapitalize="off">';
        echo '<button>Search</button>' . ($q !== '' ? ' <a href="./">Show all</a>' : '') . '</form>';
    }
    if ($q !== '') {
        $qq = strtolower($q);
        $all = array_values(array_filter($all, function ($n) use ($qq) {
            $hay = strtolower($n['name'] . ' ' . date('D M j Y F l n/j/Y Y-m-d', $n['start']));
            if (strpos($hay, $qq) !== false) return true;
            foreach (nl_summary($n) as $l) if (strtolower($l[0]) === $qq || ($l[1] !== '' && strpos(strtolower($l[1]), $qq) !== false)) return true;
            return false;
        }));
    }
    $shown = array_slice($all, 0, 40);
    if (!$all) echo '<p class="dim">' . ($q !== '' ? 'No net matches that.' : 'None yet.') . '</p>';
    else {
        echo '<ul class="past">';
        foreach ($shown as $n) {
            $cnt = count(array_unique(array_map(function ($l) { return $l[0]; }, nl_summary($n))));
            $label = date('D M j, Y g:i A', $n['start']) . ' - ' . $n['name'];
            echo '<li><a href="roster.php?id=' . h(urlencode($n['id'])) . '">' . h($label) . '</a> <span class="dim">(' . $cnt . ' stations)</span>';
            echo ' <form method="post" class="inl" onsubmit="return confirm(' . h(json_encode('Delete this net for good?' . "\n\n" . $label . "\n\nIts roster will be gone. This cannot be undone.")) . ')">' . $tok
               . '<input type="hidden" name="do" value="delnet"><input type="hidden" name="id" value="' . h($n['id']) . '"><button class="small del">Delete</button></form></li>';
        }
        echo '</ul>';
        if (count($all) > count($shown)) echo '<p class="dim">Showing the newest ' . count($shown) . ' of ' . count($all) . '. Search to find older nets.</p>';
    }
    echo '</section>';
}
echo '</main>';
if ($net) { echo nl_chat_js(); ?>
<script>
(function () {
  var ed = document.getElementById('ed');
  document.addEventListener('click', function (e) {
    var b = e.target.closest('[data-edit]'); if (!b) return;
    var d = JSON.parse(b.getAttribute('data-edit')), f = ed.querySelector('form');
    ['key', 'call', 'name', 'loc', 'note'].forEach(function (k) { f.elements[k].value = d[k] || ''; });
    f.elements.oldcall.value = d.call || '';
    document.getElementById('regbtn').hidden = !!d.reg; document.getElementById('regis').hidden = !d.reg;   // 0.8.14
    ed.showModal();
  });
  // Delete asks first, and names the call sign
  document.getElementById('delbtn').addEventListener('click', function (e) {
    var c = ed.querySelector('form').elements.call.value || 'this check-in';
    if (!confirm('Delete ' + c + ' from tonight\'s net?\n\nIt comes off the list and the roster.')) e.preventDefault();
  });
  // a short beep and a flash when a station links in after the net started (sound can be turned off; kept on this phone/computer)
  var seen = null, snd = localStorage.getItem('nlSound') !== 'off', ac = null;
  // 0.8.20: the page reloads after every Add, Check in or Out. The stations already announced are kept
  // for this tab (with the time), so one that connected just before the reload still gets its notice and
  // beep after it. Only a list saved in the last 60 seconds is used (a page opened fresh announces nobody).
  var seenKey = 'nlSeen' + ((document.getElementById('live') || { getAttribute: function () { return ''; } }).getAttribute('data-net') || '');
  try {
    var sv = JSON.parse(sessionStorage.getItem(seenKey) || 'null');
    if (sv && typeof sv.t === 'number' && Date.now() - sv.t < 60000 && sv.k && typeof sv.k === 'object') seen = sv.k;
  } catch (e) {}
  function showSnd() { document.getElementById('sndstate').textContent = snd ? 'On' : 'Off'; document.getElementById('sndbtn').textContent = snd ? 'Turn off' : 'Turn on'; }
  document.getElementById('sndbtn').addEventListener('click', function () { snd = !snd; localStorage.setItem('nlSound', snd ? 'on' : 'off'); showSnd(); if (snd) beep(); });
  function beep() {
    try {
      ac = ac || new (window.AudioContext || window.webkitAudioContext)();
      var o = ac.createOscillator(), g = ac.createGain();
      o.frequency.value = 880; g.gain.value = 0.15; o.connect(g); g.connect(ac.destination);
      o.start(); o.stop(ac.currentTime + 0.25);
    } catch (e) {}
  }
  // 0.8.21: a station that just linked in is bright yellow for 5 seconds (kept through the list's redraws).
  // 0.8.29 (Jerry's ask): then the yellow and the "Just in" tag fade away in 1.5 seconds, like the green of who is
  // talking, so with several linking in the yellow is always the newest. (It stayed pale yellow until Check in.)
  // Told apart by the link and the time it linked (data-j), not by the line: before, someone who left and came on
  // again got no notice while the same call sign had another link on (Jerry's own nodes and the phone app).
  var brightAt = {}, JN_MS = 6500, heard = {};
  try { if (seen) brightAt = JSON.parse(sessionStorage.getItem(seenKey)).b || {}; } catch (e) {}
  function links(tr) { return (tr.getAttribute('data-j') || '').split(',').filter(Boolean); }
  function justIn() {
    var now = {}, ring = false, who = [], t = Date.now(), away = document.hidden && seen;
    document.querySelectorAll('#live tr[data-j]').forEach(function (tr) {
      var ks = links(tr), isNew = false, at = 0, just = tr.classList.contains('justin');
      ks.forEach(function (k) {
        now[k] = 1;
        if (!seen || seen[k] || !just) return;
        isNew = true; if (!heard[k]) { heard[k] = 1; ring = true; }
        if (!away) brightAt[k] = t;
      });
      if (away) return;
      if (isNew) who.push(tr);
      ks.forEach(function (k) { if (brightAt[k] && t - brightAt[k] < JN_MS) at = Math.max(at, brightAt[k]); });
      if (just && at) { if (!tr.classList.contains('flash')) tr.style.setProperty('--jn', (at - t) + 'ms'); setTimeout(justIn, at + JN_MS - t + 20); }   // a redrawn line picks up where it was
      tr.classList.toggle('flash', just && at > 0);
    });
    if (ring && snd) beep();
    if (away) return;   // nobody is looking (another tab or window is in front): beep now, show it when they are back
    if (who.length) joined(who);
    seen = now;
    Object.keys(brightAt).forEach(function (k) { if (t - brightAt[k] >= JN_MS) delete brightAt[k]; });
    try { sessionStorage.setItem(seenKey, JSON.stringify({ t: t, k: now, b: brightAt })); } catch (e) {}
  }
  document.addEventListener('visibilitychange', function () { if (!document.hidden) justIn(); });
  // 0.8.18: a station that just connected over the internet (AllStar or EchoLink, never RF) is named for 5 seconds
  // in the blank space under End Net. Their line still waits for net control to tap Check in, as before.
  // 0.8.19: 5 seconds. Each station gets its own line and its own 5 seconds, so when two or three connect
  // close together they are stacked one under the other and none is cut short (up to 4 lines).
  function joined(rows) {
    var j = document.getElementById('joined'); if (!j) return;
    var h2 = document.querySelector('.box.running h2'), net = h2 ? h2.textContent : 'the net';
    rows.forEach(function (tr) {
      var d = document.createElement('span'), b = document.createElement('b');
      b.textContent = tr.getAttribute('data-c') || 'A station';   // no call sign known yet: the node number shows in ( )
      var n = tr.getAttribute('data-n') || '', v = tr.getAttribute('data-v') || '';
      var tx = document.createElement('span'); tx.style.display = 'inline';
      // 0.8.21: the line number they are on in the list (Jerry's ask), beside the call sign
      var no = tr.cells && tr.cells[0] ? tr.cells[0].textContent.trim() : '';
      if (/^[0-9]+$/.test(no)) { var ln = document.createElement('span'); ln.className = 'ln'; ln.textContent = 'Line ' + no; tx.appendChild(ln); tx.appendChild(document.createTextNode(' ')); }
      tx.appendChild(b);
      tx.appendChild(document.createTextNode((n ? ' ' + n : '') + ' just connected to the ' + net + (v ? ' (' + v + ')' : '')));
      d.appendChild(tx);
      // 0.8.21: "Show line" takes the page to their line (it stays in its place in the list) and lights it up
      var k = tr.getAttribute('data-k'), go = document.createElement('button');
      go.type = 'button'; go.className = 'go'; go.textContent = 'Show line';
      go.addEventListener('click', function () {
        var r = null; document.querySelectorAll('#live tr.justin, #live tr[data-k]').forEach(function (x) { if (!r && x.getAttribute('data-k') === k) r = x; });
        if (r) { r.scrollIntoView({ block: 'center', behavior: 'smooth' }); r.classList.remove('flash'); void r.offsetWidth; links(r).forEach(function (x) { brightAt[x] = Date.now(); }); justIn(); }   // yellow again from the start
      });
      d.appendChild(go);
      j.appendChild(d);
      while (j.children.length > 4) j.removeChild(j.firstChild);   // more than 4 at once: the newest 4 (the notice stays in its space)
      setTimeout(function () { d.remove(); if (!j.firstChild) j.hidden = true; }, 5000);
    });
    j.hidden = !j.firstChild;
    floatJoined();
  }
  // 0.8.21: scrolled down so the net box is off the screen (phone): the notes float at the top of the screen.
  // 0.8.29: all of them together, one under the other (before, each floated by itself and the yellow one covered the blue one)
  function floatJoined() {
    var s = document.querySelector('.box.running'), n = document.querySelector('.box.running .notes');
    if (s && n) n.classList.toggle('float', s.getBoundingClientRect().bottom < 0);
  }
  addEventListener('scroll', floatJoined, { passive: true });
  // 0.8.22: who is talking. The node tells the page at once (0.8.27) which stations linked STRAIGHT to the node are
  // keyed up (never a hub or anyone behind one: the node cannot tell who that is). Their line turns green with
  // a "Talking" tag for 5 seconds, then fades (0.8.23: the green bar at the top is gone). When someone starts
  // talking, the page goes to their line, but only if nobody touched the page in the last 5 seconds (so it
  // never moves while you type or tap). "Go to who is talking" turns that off on this phone/computer.
  var talkK = [], talkGo = localStorage.getItem('nlTalkGo') !== 'off', lastTouch = 0;
  ['pointerdown', 'keydown', 'wheel', 'touchstart'].forEach(function (ev) { addEventListener(ev, function () { lastTouch = Date.now(); }, { passive: true, capture: true }); });
  function showTgo() { document.getElementById('tgostate').textContent = talkGo ? 'On' : 'Off'; document.getElementById('tgobtn').textContent = talkGo ? 'Turn off' : 'Turn on'; }
  document.getElementById('tgobtn').addEventListener('click', function () { talkGo = !talkGo; localStorage.setItem('nlTalkGo', talkGo ? 'on' : 'off'); showTgo(); });
  showTgo();
  // 0.8.23 (Jerry's pick): no bar at the top. When someone keys up, their line is green with the Talking tag
  // for 5 seconds, then the green fades out (in about 1.5 seconds) even if they are still talking. Each new
  // key-up starts it again. The page goes to their line as before.
  var talkFrom = {}, TALK_MS = 6500, NC = document.getElementById('live').getAttribute('data-nc') || '';
  function applyTalk(fresh) {
    var t = Date.now(), jump = null;
    fresh.forEach(function (k) { talkFrom[k] = t; });
    Object.keys(talkFrom).forEach(function (k) { if (talkK.indexOf(k) < 0) delete talkFrom[k]; });
    document.querySelectorAll('#live tr[data-k]').forEach(function (tr) {
      var ks = (tr.getAttribute('data-k') || '').split(','), from = 0;
      ks.forEach(function (k) { if (talkFrom[k] && t - talkFrom[k] < TALK_MS) from = Math.max(from, talkFrom[k]); });
      var on = from > 0;
      if (on && !tr.classList.contains('talking')) tr.style.setProperty('--tk', -(t - from) + 'ms');   // a redrawn line picks up where it was
      tr.classList.toggle('talking', on);
      var tag = tr.querySelector('.talktag');
      if (on && !tag) { tag = document.createElement('span'); tag.className = 'talktag'; tag.textContent = '\uD83C\uDF99 Talking'; tr.cells[2].appendChild(tag); }
      if (!on && tag) tag.remove();
      if (on && !jump && ks.some(function (k) { return fresh.indexOf(k) >= 0; }) && !(NC && plain(tr.getAttribute('data-c')) === NC)) jump = tr;   // 0.8.30: never to net control's own line
    });
    if (jump && talkGo && t - lastTouch > 5000 && !ed.open) jump.scrollIntoView({ block: 'center', behavior: 'smooth' });
  }
  setInterval(function () { if (Object.keys(talkFrom).length) applyTalk([]); }, 500);   // the green ends by itself
  function talking(list) {
    var k = (list || []).map(String), fresh = k.filter(function (x) { return talkK.indexOf(x) < 0; });
    talkK = k; applyTalk(fresh);
  }
  // 0.8.3: after an RF Add the page goes down to that station's line and lights it up for 2 seconds.
  // The cursor still waits in the RF box (without scrolling back up), ready for the next call sign.
  var goCall = '', goUntil = 0;
  function relight() {   // the list is redrawn every few seconds: keep the light on that line until the 2 seconds are up
    var lit = Date.now() < goUntil, tr = null;
    document.querySelectorAll('#live tr[data-c]').forEach(function (r) {
      var me = lit && !tr && r.getAttribute('data-c') === goCall;
      if (me) tr = r;
      r.classList.toggle('gohere', me);
    });
    return tr;
  }
  (function () {
    var u = new URL(location.href), go = (u.searchParams.get('go') || '').toUpperCase();
    if (!go) return;
    u.searchParams.delete('go');
    try { history.replaceState(null, '', u.pathname + u.search + u.hash); } catch (e) {}   // a reload does not jump again
    goCall = go; goUntil = Date.now() + 2000;
    var tr = relight();
    if (tr && !tr.hidden) tr.scrollIntoView({ block: 'center' });
    setTimeout(relight, 2050);
    var rf = document.querySelector('form.box.rf input[name=call]');
    if (rf) { try { rf.focus({ preventScroll: true }); } catch (e) { rf.focus(); if (tr) tr.scrollIntoView({ block: 'center' }); } }
  })();
  // Search call sign: hides rows that do not match. The text is kept on this phone/computer for this tab,
  // so the 10-second refresh and the Sort/switch buttons do not wipe it. Tapping Check in clears it for the next station.
  var sq = document.getElementById('sq'), sqn = document.getElementById('sqn'), sqHelp = sqn.textContent;
  try { sq.value = sessionStorage.getItem('nlFind') || ''; } catch (e) {}
  function find() {
    var q = sq.value.toUpperCase().replace(/[^A-Z0-9\/]/g, ''), n = 0, all = 0, hit = null;
    document.querySelectorAll('#live tr[data-c]').forEach(function (tr) {
      all++;
      var show = !q || tr.getAttribute('data-c').replace(/[^A-Z0-9\/]/g, '').indexOf(q) >= 0;
      tr.hidden = !show; tr.classList.toggle('found', !!q && show);
      if (show) { n++; if (!hit) hit = tr; }
    });
    sqn.textContent = q ? (n ? n + ' of ' + all + ' stations match "' + q + '". Clear the box to see everyone.' : 'No station matches "' + q + '". Clear the box to see everyone.') : sqHelp;
    sqn.className = q && !n ? 'warn' : 'dim';
    return hit;
  }
  function saveFind() { try { if (sq.value) sessionStorage.setItem('nlFind', sq.value); else sessionStorage.removeItem('nlFind'); } catch (e) {} }
  sq.addEventListener('input', function () { saveFind(); find(); });
  sq.addEventListener('keydown', function (e) { if (e.key === 'Enter') { e.preventDefault(); var h = find(); if (h) h.scrollIntoView({ block: 'center' }); } });
  document.getElementById('sqx').addEventListener('click', function () { sq.value = ''; saveFind(); find(); sq.focus(); });
  document.getElementById('live').addEventListener('submit', function (e) {
    if (!sq.value) return;
    sq.value = ''; saveFind(); find();
    var tr = e.target.closest('tr'); if (tr) tr.scrollIntoView({ block: 'center' });   // everyone is back on the list: stay with this line
  });
  find();
  showSnd(); justIn();
  // names and towns for call signs just typed in: asked in the background (up to 3 at once), then the list is
  // refreshed at once. Net control can keep typing the next call sign meanwhile.
  var CALL_US = new RegExp(<?= json_encode(NL_CALL_US) ?>), CALL_DX = new RegExp(<?= json_encode(NL_CALL_DX) ?>), CALL_ANY = new RegExp(<?= json_encode(NL_CALL_ANY) ?>);
  var csrf = (document.querySelector('input[name=csrf]') || {}).value || '', asking = {}, busy = 0;
  function lookups() {
    document.querySelectorAll('#live tr[data-lk]').forEach(function (tr) {
      var k = tr.getAttribute('data-lk').split(',')[0], c = tr.getAttribute('data-c');
      if (!k || asking[k + c] || busy >= 3) return;
      asking[k + c] = 1; busy++;
      var b = new URLSearchParams(); b.append('do', 'lookup'); b.append('csrf', csrf); b.append('key', k); b.append('call', c);
      fetch('./', { method: 'POST', body: b, credentials: 'same-origin', cache: 'no-store' })
        .then(function () { busy--; }, function () { busy--; });   // the new name comes with the next list
    });
  }
  // 0.8.24: "Not updating": when no answer has come from the node for about 15 seconds (25 before 0.8.27), a red note says so and
  // since when the list is old. It goes away by itself with the next answer. Time the page was asleep (phone
  // locked, another tab) does not count.
  var lastGood = Date.now(), lastTick = Date.now(), OFF_MS = 15000;
  function gotAnswer() { lastGood = Date.now(); document.getElementById('offnote').hidden = true; }
  function offCheck() {
    var t = Date.now(), n = document.getElementById('offnote');
    if (t - lastTick > 15000 || document.hidden) { if (n.hidden) lastGood = t; }
    lastTick = t;
    if (t - lastGood < OFF_MS || !n.hidden) return;
    n.textContent = 'Not updating: this page cannot reach the node. The list is from ' + new Date(lastGood).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }) + '. It keeps trying.';
    n.hidden = false; floatJoined();
  }
  setInterval(offCheck, 2000);
  document.addEventListener('visibilitychange', function () { if (!document.hidden) { lastTick = 0; offCheck(); wake(); } });
  // 0.8.24: a brand-new call sign gets its name a moment after Add, and its line then moves to its A to Z place:
  // the page goes along and lights it up again, unless someone already touched the page (typed, tapped, scrolled).
  var goLine = -1, goLoad = Date.now();
  function goRow() { var r = null; if (goCall) document.querySelectorAll('#live tr[data-c]').forEach(function (x) { if (!r && x.getAttribute('data-c') === goCall) r = x; }); return r; }
  function goFollow() {
    var r = goRow(), i = r ? r.rowIndex : -1;
    if (goLine >= 0 && i >= 0 && i !== goLine && lastTouch <= goLoad && !r.hidden && Date.now() - goLoad < 15000) {
      goUntil = Date.now() + 2000; relight(); r.scrollIntoView({ block: 'center' }); setTimeout(relight, 2050);
    }
    goLine = i;
  }
  goFollow();
  var lastSv = 0;   // 0.8.25: the save number of the list on the screen
  // Helper sync: this browser's own id (kept on this phone/computer) goes with every change it sends.
  // Each new list compares the net's change numbers: lines someone ELSE added or checked in flash about
  // 2 seconds, with a short note at the top. Changes made here never flash here.
  var me = null, live = document.getElementById('live'), revKey = 'nlRev' + live.getAttribute('data-net'), lastRev = null, flashUntil = {};
  try { me = localStorage.getItem('nlMe'); } catch (e) {}
  if (!me || !/^[a-z0-9]{8,32}$/.test(me)) {
    try { me = sessionStorage.getItem('nlMe'); } catch (e) {}
    if (!me || !/^[a-z0-9]{8,32}$/.test(me)) {
      var a = new Uint8Array(8);
      try { crypto.getRandomValues(a); } catch (e) { for (var i = 0; i < 8; i++) a[i] = Math.floor(Math.random() * 256); }
      me = 'b' + Array.prototype.map.call(a, function (x) { return ('0' + x.toString(16)).slice(-2); }).join('');
    }
    try { localStorage.setItem('nlMe', me); } catch (e) { try { sessionStorage.setItem('nlMe', me); } catch (e2) {} }
  }
  // 0.8.27: keeping up to date. One request is always waiting at the node; the moment anything changes it answers
  // with the new list in it, and the next one goes out. A request that gets stuck is given up after 9 seconds.
  // When the node cannot be reached: try again after 0.5, 1, 2, 4, then every 5 seconds.
  var NET = live.getAttribute('data-net'), ver = live.getAttribute('data-v') || '', cur = null, again = 0, fails = 0, leaving = false;
  function leave() { if (!leaving) { leaving = true; location.reload(); } }   // the net ended or the login ran out
  function drop() { if (cur) { cur.dead = true; clearTimeout(cur.t); if (cur.ab) cur.ab.abort(); cur = null; } }
  function ask() {
    clearTimeout(again); drop();
    if (leaving) return;
    var me1 = { ab: window.AbortController ? new AbortController() : null, at: Date.now() }; cur = me1;
    me1.t = setTimeout(function () { bad(me1); }, 9000);
    fetch('./?part=sync&hold=5&net=' + NET + '&v=' + encodeURIComponent(ver) + '&k=' + encodeURIComponent(talkK.join(',')) + (window.nlChat ? nlChat.ask() : ''), { credentials: 'same-origin', cache: 'no-store', signal: me1.ab ? me1.ab.signal : undefined })
      .then(function (r) { if (!r.ok) throw 0; return r.text(); })
      .then(function (t) {
        if (me1.dead) return;
        var d; try { d = JSON.parse(t); } catch (e) { leave(); return; }
        cur = null; clearTimeout(me1.t); fails = 0; gotAnswer();
        if (d.login || d.ended) { leave(); return; }
        again = setTimeout(ask, 10);
        if (d.full) { ver = d.v; list = d.full; if (list.sync) lastSv = list.sync.sv; draw(); }
        talking(d.k);
        if (window.nlChat) nlChat.news(d.chat);   // 0.8.28
      }, function () { bad(me1); });
  }
  function bad(m) {
    if (m.dead) return;
    if (cur === m) drop();
    again = setTimeout(ask, [500, 1000, 2000, 4000, 5000][Math.min(fails++, 4)]);
  }
  function wake() { fails = 0; ask(); qFails = 0; clearTimeout(qT); send(); }   // the phone woke up or the internet is back: do not wait
  addEventListener('online', wake);
  addEventListener('pageshow', function (e) { if (e.persisted) wake(); });
  // The list is never replaced while a finger or the mouse button is down on it (the tap would be lost).
  // The newest list waits and is put up as soon as the button is let go.
  var list = { table: live.innerHTML, regs: document.getElementById('regin').innerHTML, trivia: document.getElementById('trivbox').innerHTML, sync: null }, press = 0, waiting = false;
  live.addEventListener('pointerdown', function () { press = Date.now(); }, true);
  ['pointerup', 'pointercancel'].forEach(function (ev) { addEventListener(ev, function () { if (press) setTimeout(letGo, 60); }, true); });
  // Two people tap Check in for the same station: the first tap turns the button on both screens, and the second
  // finger, already on its way, would then check the station out. So a button that was just turned by the OTHER
  // screen does not listen for 1.5 seconds.
  var flipAt = {}, mineAt = {};
  function faces() { var f = {}; live.querySelectorAll('tr[data-c]').forEach(function (tr) { var b = tr.querySelector('button.ci'); if (b) f[tr.getAttribute('data-c')] = /\bout\b/.test(b.className) ? 'out' : /\byes\b/.test(b.className) ? 'in' : 'no'; }); return f; }
  function letGo() { press = 0; if (waiting) draw(); }
  function draw() {
    if (press && Date.now() - press < 3000) { waiting = true; setTimeout(function () { if (waiting && press && Date.now() - press >= 3000) letGo(); }, 3050); return; }
    waiting = false;
    var was = faces();
    // 0.8.24: on a phone the list slides sideways: it stays where it was slid to (before, each redraw put it back)
    var lt = document.querySelector('#live table.live'), slid = lt ? lt.scrollLeft : 0;
    live.innerHTML = list.table;
    if (slid && (lt = document.querySelector('#live table.live'))) lt.scrollLeft = slid;
    document.getElementById('regin').innerHTML = list.regs;
    document.getElementById('trivbox').innerHTML = list.trivia || '';
    done = done.filter(function (o) { return o.sv > lastSv && Date.now() - o.did < 15000; });   // the list has these now
    overlay();
    var is = faces(), t0 = Date.now();
    Object.keys(is).forEach(function (c) { if (was[c] && was[c] !== is[c] && t0 - (mineAt[c] || 0) > 3000) flipAt[c] = t0; });
    find(); justIn(); lookups(); if (list.sync) sync(list.sync); goNow(); relight(); goFollow(); tvBlue(); applyTalk([]);
  }
  // 0.8.27: every tap (Check in, Out, Add, trivia, Edit) shows at once, then waits its turn in a line that is sent
  // in the background, one after the other, in the order tapped. The line is kept through a reload. Without an
  // answer a tap is sent again; it has its own id, so the node never counts it twice. A tap that could not be
  // sent for 2 minutes is dropped, and the page says so.
  var Q_KEEP = 120000, q = [], done = [], sending = false, qFails = 0, qT = 0, qKey = 'nlQ' + NET, qNo = 0, tapped = {}, lastBtn = null, myNote = {};
  try { q = (JSON.parse(sessionStorage.getItem(qKey) || '[]') || []).filter(function (o) { return o && o.id && o.b; }); } catch (e) { q = []; }
  function keepQ() { try { if (q.length) sessionStorage.setItem(qKey, JSON.stringify(q)); else sessionStorage.removeItem(qKey); } catch (e) {} }
  function send() {
    if (sending || !q.length || leaving) return;
    var o = q[0], p = new URLSearchParams(o.b), over = false;
    p.set('csrf', csrf); p.set('ajax', '1'); p.set('op', o.id); p.set('net', NET); p.set('src', me); p.set('age', Math.max(0, Date.now() - o.at));
    sending = true;
    var ab = window.AbortController ? new AbortController() : null;
    var t = setTimeout(function () { if (ab) ab.abort(); fail(); }, 10000);
    function fail() { if (over) return; over = true; clearTimeout(t); sending = false; qT = setTimeout(send, [500, 1000, 2000, 4000, 5000][Math.min(qFails++, 4)]); }
    fetch('./', { method: 'POST', body: p, credentials: 'same-origin', cache: 'no-store', signal: ab ? ab.signal : undefined })
      .then(function (r) { if (!r.ok) throw 0; return r.json(); })
      .then(function (j) {
        if (over) return;
        if (!j || typeof j.ok !== 'boolean') { fail(); return; }
        over = true; clearTimeout(t); sending = false; qFails = 0;
        if (j.why === 'login' || j.why === 'csrf' || j.why === 'ended') { leave(); return; }   // the line is kept; the next page sends it or says it was not used
        q.shift(); keepQ();
        if (j.ok && !j.dup && !j.out) { o.sv = j.sv; o.did = Date.now(); if (j.sv > lastSv) done.push(o); }
        else draw();   // not used: the button goes back to what the node has
        answer(o, j); qTick(); send();
      }, fail);
  }
  function answer(o, j) {
    if (myNote[o.id]) { if (!j.ok || j.dup || j.out) unNote(myNote[o.id]); delete myNote[o.id]; }   // not counted after all
    var c = o.b.call || o.b.oldcall || 'That station';
    if (j.why === 'gone') addNote(c + ': that line was changed or deleted on another screen, so your tap was not used. Look at the list and tap again.', false, 8000);
    else if (j.why === 'call') notCall(c);
    else if (j.why === 'lock') addNote(c + ': ' + <?= json_encode(NL_NOLOCK) ?>, false, 10000);
    else if (j.why === 'save') addNote(c + ' could not be saved. The node\'s disk may be full.', false, 10000);
    else if (j.out) tvNote(c, c + ' is checked out, so no more trivia points. The points they have are kept.');
    else if (j.dup) tvDup(c, 0);
    if (j.already) addNote(j.already + ' was already checked in. Nothing was added (one line per call sign).', false, 6000);
    if (j.noregs) addNote(c + ': ' + <?= json_encode(NL_NOREGS) ?>, false, 10000);   // 0.8.32
    if (j.reg) addNote(j.reg + ' is on My regulars now.', false, 6000);
    if (j.go && j.ok) { goCall = String(j.go).toUpperCase(); goWant = Date.now(); goNow(); }
  }
  // the line of the call sign just added: go there and light it up, but never pull the page away from the next call sign being typed
  var goWant = 0;
  function goNow() {
    if (!goWant) return;
    if (Date.now() - goWant > 15000) { goWant = 0; return; }
    var r = goRow(); if (!r) return;
    var rf = document.querySelector('form.box.rf input[name=call]'), typing = rf && rf.value !== '';
    goWant = 0; goLoad = Date.now(); goLine = r.rowIndex; goUntil = Date.now() + 2000; relight(); setTimeout(relight, 2050);
    if (!r.hidden && !typing) r.scrollIntoView({ block: 'center' }); else if (typing) goLoad = 0;
  }
  // a tap whose answer got lost may be in the list already: it is not shown a second time
  function overlay() { var has = (list.sync && list.sync.ops) || []; done.concat(q).forEach(function (o) { if (has.indexOf(o.id) < 0) show(o); }); }
  // what a waiting tap does to the line on this screen, before the node has answered
  function show(o) {
    var b = o.b, tr = null, ks = (b.key || '').split(',');
    live.querySelectorAll('tr[data-k]').forEach(function (x) {
      if (tr) return;
      if (b.key ? x.getAttribute('data-k').split(',').some(function (k) { return ks.indexOf(k) >= 0; }) : plain(x.getAttribute('data-c')) === plain(b.call)) tr = x;
    });
    if (!tr) return;
    if (b.do === 'trivia') {
      var n = tr.querySelector('button.tv b'), bt = tr.querySelector('button.tv'), m = tr.querySelector('button.tvm'); if (!n) return;
      var v = Math.max(0, (parseInt(n.textContent, 10) || 0) + (b.d === '-1' ? -1 : 1));
      n.textContent = v; bt.classList.toggle('has', v > 0); m.disabled = v === 0;
      if (b.d === '-1') bt.classList.remove('recent'); else if (!bt.classList.contains('recent')) { bt.classList.add('recent'); bt.setAttribute('data-left', '15'); tvBlue(); }
    } else if (b.do === 'edit') { if (b.remove) tr.classList.add('going'); }
    else {
      var out = b.do === 'rfout' && !!b.out, f = tr.cells[1].querySelector('form'), g = f && f.querySelector('button.ci'); if (!g) return;
      var rf = b.do === 'walkin' || f.elements['do'].value === 'rfout' && (tr.classList.contains('waiting') || /RF/.test(tr.cells[5].textContent));
      f.elements['do'].value = 'rfout';
      var ou = f.querySelector('input[name=out]'), on = f.querySelector('input[name=on]'); if (on) on.remove();
      if (out) { if (ou) ou.remove(); } else if (!ou) { ou = document.createElement('input'); ou.type = 'hidden'; ou.name = 'out'; ou.value = '1'; f.appendChild(ou); }
      g.className = 'ci ' + (out ? 'out' : 'yes'); g.textContent = out ? 'Out' : '\u2713 ' + (rf ? 'RF' : 'In');
      var sm = document.createElement('small'); sm.textContent = out ? 'tap = back in' : 'tap = out'; g.appendChild(sm);
      tr.classList.remove('waiting', 'justin', 'flash'); tr.classList.add('isci'); tr.classList.toggle('rfout', out);
      var tag = tr.querySelector('.justtag'); if (tag) tag.remove();
      var ny = tr.cells[7] && tr.cells[7].querySelector('.dim'); if (ny) ny.remove();   // "not in yet"
    }
  }
  // taps still waiting: said on the page after 3 seconds, dropped after 2 minutes
  function qTick() {
    var t = Date.now(), n = document.getElementById('waitnote'), gone = [];
    q = q.filter(function (o, i) { if (t - o.at < Q_KEEP || (sending && i === 0)) return true; gone.push(o.b.call || o.b.oldcall || '?'); return false; });
    if (gone.length) { keepQ(); draw(); addNote('No answer from the node for 2 minutes. Check these lines and tap again if needed: ' + gone.join(', '), false, 60000); }
    var old = q.length && t - q[0].at > 3000;
    if (old) n.textContent = 'Slow connection: ' + (q.length === 1 ? '1 tap is' : q.length + ' taps are') + ' waiting (' + q.slice(0, 4).map(function (o) { return o.b.call || o.b.oldcall || '?'; }).join(', ') + (q.length > 4 ? ', ...' : '') + '). Sent by itself as soon as the node answers.';
    if (n.hidden === !!old) { n.hidden = !old; floatJoined(); }
  }
  setInterval(qTick, 1000);
  document.addEventListener('click', function (e) { var b = e.target.closest && e.target.closest('button'); if (b) lastBtn = b; }, true);
  document.addEventListener('submit', function (e) {
    var f = e.target; if (e.defaultPrevented || !window.fetch || !window.URLSearchParams || !f.elements) return;
    var btn = e.submitter || (lastBtn && lastBtn.form === f ? lastBtn : null), p = {};
    new FormData(f).forEach(function (v, k) { p[k] = String(v); });
    if (btn && btn.name) p[btn.name] = btn.value;
    if (p['do'] === 'end' && q.length) { e.preventDefault(); addNote('Still sending your last tap. Press End Net again in a moment.', false, 6000); return; }
    if (['walkin', 'rfout', 'ci', 'trivia', 'edit'].indexOf(p['do']) < 0) {
      // End Net, a setting or Log out: the browser is on its way to the next page. The waiting request must not answer
      // "the net has ended" now and reload this page instead of the roster. (Still here after 15 seconds: go on.)
      leaving = true; clearTimeout(again); drop();
      setTimeout(function () { leaving = false; ask(); send(); }, 15000);
      return;
    }
    e.preventDefault();
    delete p.csrf; delete p.src; delete p.net;
    var t = Date.now();
    if (p['do'] === 'rfout' || p['do'] === 'ci') {   // the button turns at once: a nervous double tap must not check in and right out again
      if (t - (tapped[p.key] || 0) < 500) return;
      var pc = (p.call || '').toUpperCase();
      if (t - (flipAt[pc] || 0) < 1500) { addNote(pc + ' was just changed on the other screen, so your tap was not used. Tap again if you still want to.', false, 5000); return; }
      mineAt[pc] = t;
      tapped[p.key] = t;
    }
    if (p['do'] === 'trivia') {
      if (!p.d) p.d = '1';
      var tv = f.querySelector('button.tv');
      if (p.d !== '-1' && tv.classList.contains('recent')) { tvDup(p.call, tv.tvEnd); return; }   // 0.8.29: still blue = that answer already counted; not sent again
      if (p.d === '-1' && !(parseInt(tv.textContent.replace(/[^0-9]/g, ''), 10) > 0)) return;   // already 0
      tv.classList.remove('pop'); void f.offsetWidth; if (p.d !== '-1') tv.classList.add('pop');
    }
    if (p['do'] === 'walkin') {
      if (!(p.call || '').trim()) return;
      if (!realCall(p.call)) {   // 0.8.31: not sent, and it stays in the box, marked, to type over or fix
        notCall(p.call.trim().toUpperCase());
        var bx = f.querySelector('input[name=call]:not([type=hidden])'); if (bx) { bx.focus({ preventScroll: true }); bx.select(); bx.classList.remove('nocall'); void bx.offsetWidth; bx.classList.add('nocall'); }
        return;
      }
      p.call = p.call.trim().toUpperCase(); mineAt[p.call] = t;
      f.reset(); if (f.classList.contains('rf')) { var c = f.querySelector('input[name=call]'); c.value = ''; try { c.focus({ preventScroll: true }); } catch (er) { c.focus(); } }
    }
    if (p['do'] === 'edit') { ed.close(); }
    var o = { id: me.slice(0, 20) + '-' + t.toString(36) + '-' + (qNo++).toString(36) + Math.floor(Math.random() * 1e6).toString(36), at: t, b: p };
    // 0.8.29 (Jerry's ask): your own trivia tap says so at the top too, at once, in the same words as the other
    // screen gets.
    q.push(o); keepQ(); show(o);
    if (p['do'] === 'trivia' && (!list.sync || list.sync.on)) {
      var w = p.d === '-1' ? 'untrivia' : 'trivia', x = who(plain(p.call), w);
      myNote[o.id] = addNote(x[0] + ' ' + WHAT[w] + x[1], false, 6000, 'tv ' + plain(p.call));
    }
    send();
  });
  // 0.8.7: a trivia button stays blue for the 15 seconds after a point (given here or on another screen),
  // so everyone sees that answer already counted. The node says how many seconds are left (data-left).
  function tvBlue() {
    live.querySelectorAll('button.tv.recent[data-left]').forEach(function (bt) {
      var s = parseInt(bt.getAttribute('data-left'), 10) || 0;
      bt.removeAttribute('data-left'); bt.tvEnd = Date.now() + s * 1000;
      setTimeout(function () { bt.classList.remove('recent'); }, s * 1000);
    });
  }
  function tvNote(c, t) { return addNote(t, false, 4000, 'tv ' + plain(c)); }
  // one box, with the seconds that are really left, counting down
  function tvDup(c, end) {
    if (!end) live.querySelectorAll('tr[data-c]').forEach(function (tr) { var b = tr.querySelector('button.tv.recent'); if (b && plain(tr.getAttribute('data-c')) === plain(c)) end = b.tvEnd; });
    function text() { var s = Math.ceil(((end || 0) - Date.now()) / 1000); return c + ' already got that point. Counted once.' + (s > 0 ? ' ' + s + (s === 1 ? ' second' : ' seconds') + ' left.' : ''); }
    var d = tvNote(c, text());
    d.count = setInterval(function () { if (d.parentNode) d.textContent = text(); else clearInterval(d.count); }, 250);
  }
  document.addEventListener('submit', function (e) {   // every form on the page says which browser sent it
    var f = e.target; if (!f || (f.method || '').toLowerCase() !== 'post') return;
    var s = f.querySelector('input[name=src]');
    if (!s) { s = document.createElement('input'); s.type = 'hidden'; s.name = 'src'; f.appendChild(s); }
    s.value = me;
  }, true);
  try { var st = sessionStorage.getItem(revKey); if (st !== null && /^[0-9]+$/.test(st)) lastRev = parseInt(st, 10); } catch (e) {}
  // 0.8.21: the note says plainly what happened to whom, with the station's name and (trivia) the new score,
  // like "KD4ABC Alan was given a trivia point (now 5)" (Jerry's wording)
  var WHAT = { add: 'was added', 'in': 'was checked in', undo: 'check-in was taken back', del: 'was deleted', trivia: 'was given a trivia point', untrivia: 'had a trivia point taken back' };
  function who(c, what) {
    var tr = null; live.querySelectorAll('tr[data-c]').forEach(function (r) { if (!tr && plain(r.getAttribute('data-c')) === c) tr = r; });
    var nm = tr && tr.querySelector('td.endc small') ? ' ' + tr.querySelector('td.endc small').textContent : '';
    var sc = (what === 'trivia' || what === 'untrivia') && tr && tr.querySelector('button.tv b') ? ' (now ' + tr.querySelector('button.tv b').textContent + ')' : '';
    return [c + nm, sc];
  }
  function tidyCall(w) { return w.replace(/-[A-Z0-9]{1,2}$/, '').replace(/^([A-Z])0(?=[0-9][A-Z]{1,4}$)/, '$1O'); }
  // the call sign on a line, read as the node does (nl_callsign): VP9/K4JLB and K4JLB/M are K4JLB
  function plain(c) {
    var p = String(c || '').toUpperCase().trim().split(/[\s,]/)[0].split('/').map(tidyCall);
    return p.filter(function (w) { return CALL_ANY.test(w) || CALL_DX.test(w); })[0] || p[0];
  }
  // 0.8.31 (Jerry's ask): only a whole call sign is checked in, never just "JLB" (same test as nl_real_call on the node)
  function realCall(s) {
    s = String(s).trim().toUpperCase();
    return [s.split(/[\s,]+/)[0], s.replace(/[\s._]+/g, '')].some(function (v) {
      return v.split('/').some(function (w) {
        w = tidyCall(w);
        return CALL_US.test(w) || CALL_DX.test(w);
      });
    });
  }
  function notCall(c) { addNote(c + ' is not a full call sign, so it was not added.', false, 8000, 'notcall'); }
  document.addEventListener('input', function (e) { if (e.target.classList) e.target.classList.remove('nocall'); });   // typing again: the red goes away
  function applyFlash() {
    var now = Date.now();
    live.querySelectorAll('tr[data-c]').forEach(function (tr) {
      var u = flashUntil[plain(tr.getAttribute('data-c'))];
      tr.classList.toggle('synced', !!u && u > now);
    });
  }
  function sync(s) {
    if (!s || typeof s.rev !== 'number') return;
    if (typeof s.sv === 'number') lastSv = s.sv;
    var mine = lastRev, said = [];
    if (lastRev === null || s.rev < lastRev) mine = s.rev;   // first look at this net (or a new net): nothing to flash
    if (s.on) (s.chg || []).forEach(function (c) {
      if (!c || c[0] <= mine || c[1] === me) return;
      if (c[3] !== 'del') flashUntil[c[2]] = Date.now() + 2200;
      if (c[3] === 'out') return;   // 0.8.25 (Jerry's ask): no note for a check-out; the line itself still shows it
      var w = who(c[2], c[3]);
      said.push([w[0] + ' ' + (WHAT[c[3]] || 'was changed') + w[1], c[3] === 'in' || c[3] === 'add' || c[3] === 'undo', /trivia/.test(c[3]) ? 'tv ' + c[2] : '']);
    });
    lastRev = s.rev;
    try { sessionStorage.setItem(revKey, String(lastRev)); } catch (e) {}
    applyFlash();
    if (said.length) {
      said.slice(-3).forEach(function (x) { addNote(x[0], x[1], 6000, x[2]); });   // 0.8.21: 6 seconds (was 4)
      setTimeout(applyFlash, 2300);   // take the outline off again
    }
  }
  // 0.8.25: each note has its own color (check-ins green, trivia points and the rest blue) and its own time on the
  // screen. Changes now come in one by one within a second, so a new note stands beside the last one, never over it.
  // 0.8.29 (Jerry's ask): one box for one thing. The same note again (or, for trivia, the same station again: key)
  // goes in the box that is already there, with its time started over.
  function addNote(t, ci, ms, key) {
    var n = document.getElementById('syncnote'), d = null;
    key = key || t;
    [].forEach.call(n.children, function (x) { if (x.noteKey === key) d = x; });
    if (d) { clearTimeout(d.noteT); clearInterval(d.count); } else { d = document.createElement('span'); d.noteKey = key; n.appendChild(d); }
    d.className = 'sn' + (ci ? ' chk' : ''); d.textContent = t;
    while (n.children.length > 3) n.removeChild(n.firstChild);   // the newest 3
    n.hidden = false; floatJoined();
    d.noteT = setTimeout(function () { unNote(d); }, ms);
    return d;
  }
  function unNote(d) { var n = document.getElementById('syncnote'); d.remove(); if (!n.firstChild) n.hidden = true; }
  try { list.sync = JSON.parse(live.getAttribute('data-sync')); sync(list.sync); } catch (e) {}
  tvBlue();
  lookups();
  overlay(); ask(); send();   // taps kept from before a reload go out now
})();
</script>
<?php }
if ($in) { ?>
<script>
// 0.8.27: taps still waiting when their net ended (or another one started) are never put in another net: say so once
(function () {
  try {
    var l = document.getElementById('live'), now = 'nlQ' + (l ? l.getAttribute('data-net') : ''), no = [];
    Object.keys(sessionStorage).forEach(function (k) {
      if (k.indexOf('nlQ') !== 0 || k === now) return;
      (JSON.parse(sessionStorage.getItem(k) || '[]') || []).forEach(function (o) { no.push((o.b && (o.b.call || o.b.oldcall)) || '?'); });
      sessionStorage.removeItem(k);
    });
    if (!no.length) return;
    var p = document.createElement('p'); p.className = 'warn'; p.id = 'notused';
    p.textContent = 'That net has ended. ' + (no.length === 1 ? 'This tap was' : 'These taps were') + ' still waiting and not used: ' + no.join(', ') + '.';
    document.querySelector('main').prepend(p);
  } catch (e) {}
})();
</script>
<?php }
echo '</body></html>';
