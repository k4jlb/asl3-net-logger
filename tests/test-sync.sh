#!/bin/bash
# Tests helper sync (0.8.0): two people (two browsers, two logins) on the same net.
# One line per call sign (never two, even when both press Add at the same moment), each change noted
# with who made it, and the Sync notices switch. Runs the real pages from a temp copy, never goes online.
#   bash tests/test-sync.sh
# The flash itself runs in the browser: tests/test-sync-browser.js checks it (needs php and Playwright).
set -u
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

mkdir -p "$T/web" "$T/base/nets" "$T/base/live" "$T/base/lookup" "$T/sess"
cp "$here"/../src/web/*.php "$T/web/"
sed -i "s|^const NL_BASE  = '/var/lib/net-logger';|const NL_BASE  = '$T/base';|; s|@VERSION@|9.9.9|; s|^const NL_CONF  = '/etc/net-logger.conf';|const NL_CONF  = '$T/net-logger.conf';|" "$T/web/common.php"
echo 'NODES="684973"' > "$T/net-logger.conf"
grep -q "NL_BASE  = '$T/base'" "$T/web/common.php" || { echo "FAIL could not point the test copy at the temp folder"; exit 1; }
ID=20261210-190000
NOW=$(date +%s)
cat > "$T/base/nets/$ID.json" <<J
{"id":"$ID","name":"Sync Net","node":"684973","netcontrol":"K4JLB","start":$((NOW-600)),"edits":{},
 "walkins":[{"call":"K4JLB","name":"Jerry Boggs","loc":"","note":"","via":"RF","time":$((NOW-500))},
            {"call":"KB1WAIT","name":"Not In","loc":"","note":"","via":"RF","time":$((NOW-600)),"wait":true}]}
J
echo "$ID 684973" > "$T/base/nets/active"
# page <session> <script> [GET-query] [POST key=value ...]: like a browser logged in as that session
page() {
  local sid=$1 f=$2 q=$3; shift 3
  php -d session.save_path="$T/sess" -r '
    session_name("netlogger"); session_id($argv[1]); session_start(); $_SESSION["ok"] = 1; $_SESSION["csrf"] = "tok";
    $f = $argv[2]; parse_str($argv[3], $_GET); $p = array_slice($argv, 4);
    $_SERVER["REQUEST_METHOD"] = $p ? "POST" : "GET"; $_SERVER["REQUEST_URI"] = "/";
    foreach ($p as $kv) { $e = explode("=", $kv, 2); $_POST[$e[0]] = $e[1] ?? ""; }
    if ($p) $_POST["csrf"] = $_POST["csrf"] ?? "tok";
    include $f;' "$sid" "$T/web/$f" "$q" "$@" 2>&1
}
A=aaaaaaaa11; B=bbbbbbbb22
add() { page "$1" index.php '' do=walkin via=RF call="$2" src="$3" "${@:4}"; }
lines() { php -r '$n = json_decode(file_get_contents($argv[1]), true); $k = 0; foreach ($n["walkins"] as $w) if (strtoupper(preg_split("/[\s\/]/", $w["call"])[0]) === $argv[2]) $k++; echo $k;' "$T/base/nets/$ID.json" "$1"; }
js() { php -r '$n = json_decode(file_get_contents($argv[1]), true); echo json_encode(eval("return " . $argv[2] . ";"));' "$T/base/nets/$ID.json" "$1"; }

# 1. Jerry (A) adds a call sign: one line, noted as an Add by A
add sa K7XYZ $A >/dev/null
[ "$(lines K7XYZ)" = 1 ] && ok "A adds K7XYZ: one line" || bad "A adds K7XYZ: one line"
[ "$(js '$n["chg"][0]')" = "[1,\"$A\",\"K7XYZ\",\"add\"]" ] && ok "change noted: number 1, by A, Add" || bad "change noted ($(js '$n["chg"] ?? null'))"

# 2. the helper (B) types the same call sign (any case, /M): no second line, B is told it was already in
add sb k7xyz/m $B >/dev/null
[ "$(lines K7XYZ)" = 1 ] && ok "B types k7xyz/m: still one line" || bad "B types k7xyz/m: still one line ($(lines K7XYZ))"
grep -q "&already=' . rawurlencode(\$already)" "$T/web/index.php" && ok "B is sent back with an 'already checked in' note" || bad "already note in the redirect"
[ "$(js '$n["rev"]')" = 1 ] && ok "nothing changed: no new change noted" || bad "nothing changed: no new change noted"
o=$(page sb index.php 'already=K7XYZ')
[[ $o == *'K7XYZ was already checked in. Nothing was added'* ]] && ok "the page shows the 'already checked in' note" || bad "already note on the page"

# 3. B types a call sign that is waiting on the list: that line is checked in, no second line
add sb kb1wait $B >/dev/null
[ "$(lines KB1WAIT)" = 1 ] && ok "waiting call typed by B: one line" || bad "waiting call typed by B: one line"
[ "$(js 'empty($n["walkins"][1]["wait"])')" = true ] && ok "waiting line is now checked in" || bad "waiting line is now checked in"
[ "$(js 'end($n["chg"])')" = "[2,\"$B\",\"KB1WAIT\",\"in\"]" ] && ok "noted as Checked in by B" || bad "noted as Checked in by B ($(js 'end($n["chg"])'))"

# 4. names never merge lines: a different call sign with the same name gets its own line
add sa W1AW $A name="Jerry Boggs" >/dev/null
[ "$(lines W1AW)" = 1 ] && [ "$(lines K4JLB)" = 1 ] && ok "same name, different call sign: two lines" || bad "same name, different call sign"

# 5. checked out, then typed again: the same line is back in
page sa index.php '' do=rfout key=w0 out=1 src=$A >/dev/null
[ "$(js 'end($n["chg"])[3]')" = '"out"' ] && ok "check-out noted" || bad "check-out noted"
add sb K4JLB $B >/dev/null
[ "$(lines K4JLB)" = 1 ] && [ "$(js 'isset($n["walkins"][0]["out"])')" = false ] && ok "checked-out call typed again: same line back in" || bad "checked-out call typed again"

# 6. a linked station checked in by B is noted with its call sign; tapping it again (already in) notes nothing new
page sb index.php '' do=ci key=684999 on=1 call=N0LNK src=$B >/dev/null
r=$(js '$n["rev"]'); page sb index.php '' do=ci key=684999 on=1 call=N0LNK src=$B >/dev/null
[ "$(js 'end($n["chg"])')" = "[$r,\"$B\",\"N0LNK\",\"in\"]" ] && [ "$(js '$n["rev"]')" = "$r" ] && ok "linked station check-in noted once" || bad "linked station check-in noted once"

# 7. both press Add for the same new call sign at the same moment (5 rounds, 2 at once): never two lines
for i in 1 2 3 4 5; do
  add sa N${i}RACE $A >/dev/null & add sb n${i}race $B >/dev/null & wait
done
r=1; for i in 1 2 3 4 5; do [ "$(lines N${i}RACE)" = 1 ] || r=0; done
[ $r = 1 ] && ok "Add at the same moment from two screens: one line each time" || bad "race: duplicate lines"
[ "$(js 'count(array_unique(array_column($n["chg"], 0))) === count($n["chg"])')" = true ] && ok "change numbers never repeat" || bad "change numbers repeat"

# 8. the refresh tells each screen the changes; no browser id (no JavaScript) still gets an id from its login
o=$(page sa index.php 'part=table')
php -r '$d = json_decode($argv[1], true); exit(isset($d["sync"]) && $d["sync"]["on"] === true && is_int($d["sync"]["rev"]) && count($d["sync"]["chg"]) > 5 ? 0 : 1);' "$o" && ok "refresh carries the sync info" || bad "refresh carries the sync info"
add sc K9NOJS '' >/dev/null
[[ $(js 'end($n["chg"])[1]') == '"s'* ]] && ok "no browser id: the login's id is used" || bad "no browser id ($(js 'end($n["chg"])'))"
o=$(page sa index.php '')
[[ $o == *'id="live" data-net="'$ID'" data-v="'*'" data-sync="'* && $o == *'id="syncnote"'* ]] && ok "page carries the sync info and the note box" || bad "page carries the sync info"

# 9. a delete is noted; only the last 40 changes are kept
wk=w$(js 'array_search("W1AW", array_column($n["walkins"], "call"))'); page sa index.php '' do=edit key=$wk remove=1 oldcall=W1AW src=$A >/dev/null
[ "$(js 'end($n["chg"])')" = "[$(js '$n["rev"]'),\"$A\",\"W1AW\",\"del\"]" ] && [ "$(lines W1AW)" = 0 ] && [ "$(lines K7XYZ)" = 1 ] && ok "delete noted" || bad "delete noted"
for i in $(seq 1 45); do page sa index.php '' do=rfout key=w0 out=$((i % 2)) src=$A >/dev/null; done
[ "$(js 'count($n["chg"])')" = 40 ] && ok "only the last 40 changes kept" || bad "only the last 40 changes kept ($(js 'count($n["chg"])'))"

# 10. Sync notices switch: on by default, off is saved on the node, changes are still noted
[[ $(page sa index.php '') == *'Sync notices: <b>On</b>'* ]] && ok "Sync notices: on by default" || bad "Sync notices: on by default"
page sb index.php '' do=sync_set src=$B >/dev/null
[[ $(page sa index.php '') == *'Sync notices: <b>Off</b>'* ]] && ok "switched off (saved on the node, both screens)" || bad "switched off"
o=$(page sa index.php 'part=table'); php -r '$d = json_decode($argv[1], true); exit($d["sync"]["on"] === false ? 0 : 1);' "$o" && ok "refresh says off" || bad "refresh says off"
r=$(js '$n["rev"]'); add sb K0OFF $B >/dev/null
[ "$(js '$n["rev"]')" = $((r + 1)) ] && ok "switched off: changes still noted (only the flash stops)" || bad "switched off: changes still noted"
page sb index.php '' do=sync_set on=1 src=$B >/dev/null
[[ $(page sa index.php '') == *'Sync notices: <b>On</b>'* ]] && ok "switched back on" || bad "switched back on"

# 11. the roster after End Net is not changed by any of this
page sa index.php '' do=end src=$A >/dev/null
o=$(page sa roster.php "id=$ID&min=0")
[[ $o == *K7XYZ* && $o != *'Fatal'* && $o != *'Warning'* ]] && ok "roster fine after the net" || bad "roster fine after the net"
[ "$(grep -o '"K7XYZ"' "$T/base/nets/$ID.json" | wc -l)" -ge 1 ] && [ "$(php -r '$n = json_decode(file_get_contents($argv[1]), true); $k = 0; foreach ($n["summary"] as $l) if ($l[0] === "K7XYZ") $k++; echo $k;' "$T/base/nets/$ID.json")" = 1 ] && ok "K7XYZ once on the saved roster" || bad "K7XYZ once on the saved roster"

echo; [ $fail = 0 ] && echo "All sync tests passed." || { echo "Some sync tests FAILED."; exit 1; }
