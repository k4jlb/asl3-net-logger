<?php
// net-logger-installer-v1
// ASL3 Net Logger - the roster of one net, ready to print, or as a spreadsheet file (?csv=1).
require __DIR__ . '/common.php';
nl_require_login();
header('Cache-Control: no-store');

$net = nl_load_net($_GET['id'] ?? '');
if (!$net) { http_response_code(404); nl_page_head('Not found'); echo '<main><p>That net was not found. <a href="./">Back</a></p></main></body></html>'; exit; }
$r = nl_roster($net);
$rows = $r['rows'];
$end = $net['end'] ?? 0;

if (!empty($_GET['csv'])) {
    header('Content-Type: text/csv; charset=utf-8');
    header('Content-Disposition: attachment; filename="net-' . $net['id'] . '.csv"');
    $o = fopen('php://output', 'w');
    $cell = function ($v) { $v = (string)$v; return preg_match('/^[=+\-@]/', $v) ? "'" . $v : $v; };   // no spreadsheet formulas
    fputcsv($o, ['#', 'Call', 'Name', 'Location', 'Node / how', 'Time in', 'Time out', 'Minutes', 'Note']);
    $i = 0;
    foreach ($rows as $x) {
        $i++;
        fputcsv($o, array_map($cell, [$i, $x['call'], $x['name'], $x['loc'], $x['echolink'] ? 'EchoLink ' . substr($x['key'], 1) : $x['via'],
                     date('H:i', $x['in']), $x['out'] ? date('H:i', $x['out']) : '', $x['mins'] ?? '', $x['note']]));
    }
    fclose($o);
    exit;
}

nl_page_head($net['name'] . ' roster');
echo '<main class="roster">';
echo '<p class="noprint"><a href="./">&larr; Net Logger</a> &nbsp; <button onclick="window.print()">Print</button> &nbsp; <a href="roster.php?id=' . h(urlencode($net['id'])) . '&amp;csv=1">Save as spreadsheet (CSV)</a></p>';
echo '<h1>' . h($net['name']) . '</h1>';
echo '<p>' . h(date('l, F j, Y', $net['start'])) . ' &nbsp;|&nbsp; ' . h(nl_time($net['start'])) . ' to ' . ($end ? h(nl_time($end)) : '<b>still running</b>');
if ($end) echo ' (' . (int)round(($end - $net['start']) / 60) . ' min)';
echo ' &nbsp;|&nbsp; Node ' . h($net['node']);
if (!empty($net['netcontrol'])) echo ' &nbsp;|&nbsp; Net control: <b>' . h($net['netcontrol']) . '</b>';
echo '</p><p><b>' . count($rows) . '</b> check-ins</p>';
echo '<table class="list"><thead><tr><th>#</th><th>Call</th><th>Name</th><th>Location</th><th>Node / how</th><th>In</th><th>Out</th><th>Min</th><th>Note</th></tr></thead><tbody>';
$i = 0;
foreach ($rows as $x) {
    $i++;
    echo '<tr><td>' . $i . '</td><td><b>' . h($x['call'] ?: '?') . '</b></td><td>' . h($x['name']) . '</td><td>' . h($x['loc']) . '</td>';
    echo '<td>' . h($x['via']) . '</td>';
    echo '<td>' . h(nl_time($x['in'])) . '</td><td>' . h($x['on'] ? 'on' : nl_time($x['out'])) . '</td><td>' . h($x['mins'] ?? '') . '</td><td>' . h($x['note']) . '</td></tr>';
}
echo '</tbody></table>';
foreach ($r['gaps'] as $g) echo '<p class="warn">Not logged from ' . h(nl_time($g[0])) . ' to ' . h(nl_time($g[1])) . ' (the node or the logger restarted).</p>';
echo '<p class="foot">Logged by ASL3 Net Logger ' . h(NL_VERSION) . '. Linked stations are logged by node (a node with several people on it counts once). RF check-ins through the repeater were typed in by net control and show "RF".</p>';
echo '</main></body></html>';
