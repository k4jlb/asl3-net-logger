<?php
// net-logger-installer-v1
// ASL3 Net Logger - the roster of one net, ready to print, or as a spreadsheet file (?csv=1).
// Two lists: "Checked in" (stations net control marked, and every RF check-in typed in), then
// "Also linked" (stations that linked but did not check in), leaving out quick visits under ?min= minutes.
require __DIR__ . '/common.php';
nl_require_login();
header('Cache-Control: no-store');

$net = nl_load_net($_GET['id'] ?? '');
$msg = ($_GET['regs'] ?? '') === '0' ? 'The net is saved. But ' . NL_NOREGS : '';   // 0.8.32, from End Net
if (!$net) { http_response_code(404); nl_page_head('Not found'); echo '<main><p>That net was not found. <a href="./">Back</a></p></main></body></html>'; exit; }
// marking a station as checked in (or taking it back) after the net, from this page
if ($_SERVER['REQUEST_METHOD'] === 'POST' && ($_POST['do'] ?? '') === 'ci' && nl_csrf_ok()) {
    // 0.8.32: one change at a time, on the net as it is now, so two people marking stations never undo each other.
    // The copy read before the lock is never saved: the net may have been deleted on another screen meanwhile.
    $lock = nl_lock(); $id = $net['id'];
    $now = $lock ? nl_load_net($id) : null;
    if ($lock && !$now) { http_response_code(404); nl_page_head('Not found'); echo '<main><p>That net was deleted on another screen, so nothing was changed. <a href="./">Back</a></p></main></body></html>'; exit; }
    if ($now) {
        foreach (array_slice(array_filter(explode(',', (string)($_POST['key'] ?? ''))), 0, 20) as $k)
            if (preg_match('/^[0-9A-Za-z-]{1,20}$/', $k)) {
                $now['edits'][$k] = array_merge($now['edits'][$k] ?? [], ['ci' => !empty($_POST['on'])]);
                unset($now['edits'][$k]['co']);   // 0.8.32: a check-out from before is over, as on the live list
            }
        if (nl_save_net($now)) { header('Location: ' . ($_SERVER['REQUEST_URI'] ?? 'roster.php?id=' . urlencode($id))); exit; }
    }
    $msg = $lock ? NL_NOSAVE : NL_NOLOCK;
}
$all = !empty($_GET['all']);   // every node on its own line, instead of one line per call sign
$MINS = [0, 2, 5, 10, 15, 30];
$min = isset($_GET['min']) && in_array((int)$_GET['min'], $MINS, true) ? (int)$_GET['min'] : 5;
$r = nl_roster($net, $all ? false : null);
$sort = in_array($_GET['sort'] ?? '', ['name', 'time'], true) ? $_GET['sort'] : nl_sort_mode();
$rows = $sort === 'name' ? nl_sort_by_name($r['rows']) : $r['rows'];
$rows = array_values(array_filter($rows, function ($x) { return empty($x['waiting']); }));   // put on the list but never checked in: not on the roster
$end = $net['end'] ?? 0;
$ci = array_values(array_filter($rows, function ($x) { return $x['ci']; }));
$linked = array_values(array_filter($rows, function ($x) { return !$x['ci']; }));
$short = array_values(array_filter($linked, function ($x) use ($min) { return (int)$x['mins'] < $min; }));
$linkedShown = array_values(array_filter($linked, function ($x) use ($min) { return (int)$x['mins'] >= $min; }));

$tv = !empty(array_filter((array)($net['trivia'] ?? [])));   // trivia was played at this net: show the scores
$how = function ($x) { return $x['echolink'] ? 'EchoLink' : $x['via']; };

if (!empty($_GET['csv'])) {
    // the spreadsheet has every station, with a "Checked in" column, so nothing is lost
    header('Content-Type: text/csv; charset=utf-8');
    header('Content-Disposition: attachment; filename="net-' . $net['id'] . '.csv"');
    $o = fopen('php://output', 'w');
    $cell = function ($v) { $v = (string)$v; return preg_match('/^[=+\-@]/', $v) ? "'" . $v : $v; };   // no spreadsheet formulas
    fputcsv($o, ['#', 'Checked in', 'New', 'Call', 'Name', 'Location', 'Node / how', 'Time in', 'Time out', 'Minutes', 'Note', 'Trivia']);
    $i = 0;
    foreach (array_merge($ci, $linked) as $x) {
        $i++;
        fputcsv($o, array_map($cell, [$i, $x['ci'] ? 'yes' : 'no', !empty($x['new']) ? 'yes' : '', $x['call'], $x['name'], $x['loc'], $x['echolink'] ? 'EchoLink ' . substr($x['key'], 1) : $x['via'],
                     date('H:i', $x['in']), $x['out'] ? date('H:i', $x['out']) : '', $x['mins'] ?? '', $x['note'], nl_trivia_score($net, $x['call']) ?: '']));
    }
    fclose($o);
    exit;
}

$self = function (array $set) use ($net, $all, $min) {
    global $sort;
    $q = ['id' => $net['id'], 'min' => $min, 'sort' => $sort] + ($all ? ['all' => 1] : []);
    foreach ($set as $k => $v) { if ($v === null) unset($q[$k]); else $q[$k] = $v; }
    return 'roster.php?' . http_build_query($q);
};
$table = function (array $list) use ($how, $tv, $net) {
    if (!$list) { echo '<p class="dim">None.</p>'; return; }
    echo '<table class="list"><thead><tr><th>#</th><th>Call</th><th>Name</th><th>Location</th><th>Node / how</th><th>In</th><th>Out</th><th>Min</th><th>Note</th>' . ($tv ? '<th>Trivia</th>' : '') . '</tr></thead><tbody>';
    $i = 0;
    foreach ($list as $x) {
        $i++;
        $btn = '';
        if (!$x['hand']) {
            $btn = '<form method="post" class="noprint inl"><input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '"><input type="hidden" name="do" value="ci">'
                 . '<input type="hidden" name="key" value="' . h(implode(',', $x['keys'])) . '">' . ($x['ci'] ? '<button class="ci yes" title="Move back to Also linked">&#10003;</button>'
                 : '<input type="hidden" name="on" value="1"><button class="ci">Check in</button>') . '</form> ';
        }
        $cl = trim((!empty($x['new']) ? 'isnew ' : '') . ($x['hand'] ? 'rf' : ''));
        echo '<tr' . ($cl !== '' ? ' class="' . $cl . '"' : '') . '><td>' . $i . '</td><td>' . $btn . '<b>' . h($x['call'] ?: '?') . '</b>' . (!empty($x['new']) ? ' <span class="newtag">New</span>' : '') . '</td><td>' . h($x['name']) . '</td><td>' . h($x['loc']) . '</td>';
        echo '<td>' . h($how($x)) . '</td><td>' . h(nl_time($x['in'])) . '</td><td>' . h($x['on'] ? 'on' : nl_time($x['out'])) . '</td><td>' . h($x['mins'] ?? '') . '</td><td>' . h($x['note']) . '</td>' . ($tv ? '<td><b>' . (nl_trivia_score($net, $x['call']) ?: '') . '</b></td>' : '') . '</tr>';
    }
    echo '</tbody></table>';
};

nl_page_head($net['name'] . ' roster');
echo '<main class="roster">';
if ($msg !== '') echo '<p class="warn">' . h($msg) . '</p>';
echo '<div class="noprint box"><p><a class="home" href="./">&larr; Start page</a> &nbsp; <button onclick="window.print()">Print</button> &nbsp; <a href="' . h($self(['csv' => 1])) . '">Save as spreadsheet (CSV)</a></p>';
echo '<p>Leave off stations that only linked for less than: ';
foreach ($MINS as $m) echo $m === $min ? ' <b>' . ($m ?: 'show all') . ($m ? ' min' : '') . '</b>' : ' <a href="' . h($self(['min' => $m])) . '">' . ($m ?: 'show all') . ($m ? ' min' : '') . '</a>';
echo '<br>Sort: <b>' . ($sort === 'name' ? 'by first name' : 'order they came in') . '</b> <a href="' . h($self(['sort' => $sort === 'name' ? 'time' : 'name'])) . '">' . ($sort === 'name' ? 'Sort by time in' : 'Sort by first name') . '</a>';
echo '<br><a href="' . h($self(['all' => $all ? null : 1])) . '">' . ($all ? 'One line per call sign' : 'Show every node on its own line') . '</a></p></div>';

echo '<h1>' . h($net['name']) . '</h1>';
echo '<p>' . h(date('l, F j, Y', $net['start'])) . ' &nbsp;|&nbsp; ' . h(nl_time($net['start'])) . ' to ' . ($end ? h(nl_time($end)) : '<b>still running</b>');
if ($end) echo ' (' . (int)round(($end - $net['start']) / 60) . ' min)';
echo ' &nbsp;|&nbsp; Node ' . h($net['node']);
if (!empty($net['netcontrol'])) echo ' &nbsp;|&nbsp; Net control: <b>' . h($net['netcontrol']) . '</b>';
echo '</p>';

if ($tv) echo nl_trivia_box($net, $rows);
$nw = count(array_filter($rows, function ($x) { return !empty($x['new']); }));
echo '<h2 class="sec">Checked in: ' . count($ci) . '</h2>';
if ($nw) echo '<p><span class="newtag">New</span> = first time on this net log (' . $nw . ' tonight). Welcome them!</p>';
if (!$ci && $linked) echo '<p class="dim noprint">No linked station was marked as checked in. Use the Check in button on the net page while the net runs, or look at the list below.</p>';
$table($ci);

echo '<h2 class="sec">Also linked, did not check in: ' . count($linkedShown) . '</h2>';
$table($linkedShown);
if ($short) echo '<p class="dim">' . count($short) . ' more linked for less than ' . $min . ' minutes and are left off. <a class="noprint" href="' . h($self(['min' => 0])) . '">Show them</a></p>';

foreach ($r['gaps'] as $g) echo '<p class="warn">Not logged from ' . h(nl_time($g[0])) . ' to ' . h(nl_time($g[1])) . ' (the node or the logger restarted).</p>';
echo '<p class="noprint"><a class="home" href="./">&larr; Start page</a></p>';
echo '<p class="foot">Logged by ASL3 Net Logger ' . h(NL_VERSION) . '. Linked stations are logged by node (a node with several people on it counts once). RF check-ins through the repeater were typed in by net control and show "RF".</p>';
echo '</main>';
// Phones and browsers reopen the last page that was open. Coming back to this roster after
// 15 minutes or more away (tab reopened, reloaded, or brought back to the screen) goes to the
// start page instead, so the Net Logger always opens on the start page. A roster opened from
// the start page (End Net, past nets) shows as always.
echo '<script>(function () {
  var AWAY = 15 * 60 * 1000, K = "nlRosterSeen", hid = 0;
  function now() { return Date.now(); }
  function seen() { try { localStorage.setItem(K, String(now())); } catch (e) {} }
  function home() { location.replace("./"); }
  var t = "navigate";
  try { var nv = performance.getEntriesByType("navigation")[0]; if (nv && nv.type) t = nv.type; } catch (e) {}
  if (t === "reload" || t === "back_forward") {
    var last = 0; try { last = parseInt(localStorage.getItem(K) || "0", 10) || 0; } catch (e) {}
    if (last && now() - last >= AWAY) { home(); return; }
  }
  seen();
  window.addEventListener("pageshow", function (e) { if (e.persisted && hid && now() - hid >= AWAY) home(); });
  window.addEventListener("pagehide", function () { hid = now(); seen(); });
  document.addEventListener("visibilitychange", function () {
    if (document.visibilityState === "hidden") { hid = now(); seen(); }
    else if (hid && now() - hid >= AWAY) home();
    else hid = 0;
  });
})();</script></body></html>';
