<?php
// net-logger-installer-v1
// ASL3 Net Logger - My regulars: the stations net control already knows (one call sign per line, a name after it if wanted).
// They are never tagged New, they pop up while typing, and they can show as tap buttons for RF check-ins.
require __DIR__ . '/common.php';
nl_require_login();
header('Cache-Control: no-store');
header('X-Frame-Options: DENY');

$msg = '';
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    if (!nl_csrf_ok()) $msg = 'The page was out of date. Please try again.';
    else {
        $list = nl_parse_regulars($_POST['list'] ?? '');
        $lock = nl_lock();
        // 0.8.32: only what was changed on this page, so stations added meanwhile (End Net, the other screen) stay
        if (isset($_POST['was'])) $list = nl_merge_regulars(nl_my_regulars(), nl_parse_regulars($_POST['was']), $list);
        if (!$lock) $msg = NL_NOLOCK;
        elseif (nl_save_my_regulars($list)) { header('Location: regulars.php?saved=' . count($list)); exit; }
        else $msg = 'Could not save the list (cannot write ' . NL_NETS . ').';
    }
}

nl_page_head('My regulars - Net Logger');
echo '<header><h1>Net Logger</h1>' . nl_ver_html() . '</header><main>';
echo '<p><a href="./">&larr; Back to the net</a></p>';
if ($msg !== '') echo '<p class="warn">' . h($msg) . '</p>';
if (isset($_GET['saved'])) echo '<p class="ok">Saved. ' . (int)$_GET['saved'] . ' call signs on your list.</p>';
$cur = nl_my_regulars();
$text = '';
foreach ($cur as $c => $n) $text .= $c . ($n !== '' ? ' ' . $n : '') . "\n";
$was = $text;
if ($msg !== '' && isset($_POST['list'])) { $text = (string)$_POST['list']; $was = (string)($_POST['was'] ?? $was); }   // not saved: the typing stays
echo '<form method="post" class="box grid"><input type="hidden" name="was" value="' . h($was) . '"><input type="hidden" name="csrf" value="' . h($_SESSION['csrf']) . '">';
echo '<h2>My regulars (' . count($cur) . ')</h2>';
echo '<p>Type or paste the stations that check in with you, <b>one per line</b>: the call sign, then a name if you want.</p>';
echo '<p class="dim">People on this list are never marked <span class="newtag">New</span>. They pop up when you type in the RF box, and the RF ones can show as tap buttons. Anyone who was on an earlier net is already known; you only need to add the rest. RF check-ins are added here when you press End Net, and a call sign you delete from the net list with Edit comes off this list too.</p>';
echo '<textarea name="list" rows="14" autocapitalize="characters" spellcheck="false">' . h($text) . '</textarea>';
echo '<button>Save my regulars</button></form>';
echo '</main></body></html>';
