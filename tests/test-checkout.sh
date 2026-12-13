#!/bin/bash
# Tests check out for linked stations (0.8.8): an EchoLink or AllStar station that net control checked in
# checks out with a tap on its green check, like RF, and a tap on Out checks it back in. Private AllStar
# nodes (4 digits or fewer, like 1100) are left off the list. Runs the real pages from a temp copy, never goes online.
#   bash tests/test-checkout.sh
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
ID=20261213-190000
NOW=$(date +%s)
cat > "$T/base/nets/$ID.json" <<J
{"id":"$ID","name":"Checkout Net","node":"684973","netcontrol":"K4JLB","start":$((NOW-900)),"edits":{"3049999":{"call":"WA1TDH"}},
 "walkins":[{"call":"K4JLB","name":"Jerry Boggs","loc":"","note":"","via":"RF","time":$((NOW-800))},
            {"call":"WA1TDH","name":"James T Harriman","loc":"","note":"","via":"RF","time":$((NOW-900)),"wait":true},
            {"call":"KQ4SKK","name":"Oliver Gee","loc":"Tuscaloosa, AL","note":"","via":"RF","time":$((NOW-900)),"wait":true}]}
J
# EchoLink 3123456 and AllStar 2000 linked and still on; private node 1100 linked too
printf '%s J 3123456\n%s J 2000\n%s J 1100\n%s J 3049999\n' $((NOW-700)) $((NOW-650)) $((NOW-600)) $((NOW-550)) > "$T/base/live/$ID.events"
echo "$ID 684973" > "$T/base/nets/active"
page() {
  local f=$1 q=$2; shift 2
  php -d session.save_path="$T/sess" -r '
    session_name("netlogger"); session_id("aaaaaaaa11"); session_start(); $_SESSION["ok"] = 1; $_SESSION["csrf"] = "tok";
    $f = $argv[1]; parse_str($argv[2], $_GET); $p = array_slice($argv, 3);
    $_SERVER["REQUEST_METHOD"] = $p ? "POST" : "GET"; $_SERVER["REQUEST_URI"] = "/";
    foreach ($p as $kv) { $e = explode("=", $kv, 2); $_POST[$e[0]] = $e[1] ?? ""; }
    if ($p) $_POST["csrf"] = "tok";
    include $f;' "$T/web/$f" "$q" "$@" 2>&1
}
# row <key> <field>: that field of the roster line holding this key
row() { php -r 'include $argv[1]; $n = nl_load_net($argv[2]); foreach (nl_roster($n)["rows"] as $x) if (in_array($argv[3], $x["keys"], true)) { echo json_encode($x[$argv[4]] ?? null); exit; } echo "none";' "$T/web/common.php" "$ID" "$1" "$2"; }
table() { page index.php 'part=table' | php -r 'echo json_decode(stream_get_contents(STDIN), true)["table"];'; }

# 1. private node 1100 is not on the list; 2000 and EchoLink are
[ "$(row 1100 call)" = none ] && ok "private node 1100 left off the list" || bad "private node 1100 left off the list"
[ "$(row 2000 on)" = true ] && ok "AllStar 2000 is on the list" || bad "AllStar 2000 is on the list"
[ "$(row 3123456 on)" = true ] && ok "EchoLink is on the list" || bad "EchoLink is on the list"

# 1b. 0.8.13: lines carried over from last time are not "RF" until they come in
[ "$(row w2 via)" = '""' ] && ok "waiting KQ4SKK shows no RF" || bad "waiting KQ4SKK shows no RF ($(row w2 via))"
[ "$(row 3049999 via)" = '"EchoLink"' ] && ok "waiting WA1TDH linked on EchoLink shows EchoLink only" || bad "via for WA1TDH ($(row 3049999 via))"
[ "$(row w1 via)" = '"EchoLink"' ] && ok "one line for WA1TDH" || bad "one line for WA1TDH ($(row w1 via))"
page index.php '' do=rfout key=w2 >/dev/null
[ "$(row w2 via)" = '"RF"' ] && ok "tap Check in on KQ4SKK: now RF" || bad "tap Check in on KQ4SKK: now RF ($(row w2 via))"

# 2. linked, not checked in: Out tap does nothing (linked is not checked in)
page index.php '' do=rfout key=3123456 call=K1ECH out=1 >/dev/null
[ "$(row 3123456 rfout)" = false ] && ok "not checked in: cannot be checked out" || bad "not checked in: cannot be checked out"

# 3. Check in, then the green check shows "tap = out"
page index.php '' do=ci key=3123456 on=1 >/dev/null
[ "$(row 3123456 ci)" = true ] && ok "EchoLink checked in" || bad "EchoLink checked in"
t=$(table)
[[ $t == *'value="3123456"><input type="hidden" name="call" value=""><input type="hidden" name="out" value="1"><button class="ci yes" title="Checked in. Tap to check out">&#10003; In<small>tap = out</small>'* ]] \
  && ok "green check says tap = out" || bad "green check says tap = out"

# 4. tap the green check: Out, time out stamped, still checked in for the roster, noted for helpers
page index.php '' do=rfout key=3123456 call=K1ECH out=1 >/dev/null
[ "$(row 3123456 rfout)" = true ] && ok "EchoLink checked out" || bad "EchoLink checked out"
[ "$(row 3123456 ci)" = true ] && ok "still counts as checked in on the roster" || bad "still counts as checked in"
o=$(row 3123456 out); [ "$o" -ge "$NOW" ] 2>/dev/null && ok "time out stamped" || bad "time out stamped ($o)"
[ "$(row 3123456 on)" = false ] && ok "no longer shows on now" || bad "no longer shows on now"
t=$(table)
[[ $t == *'<button class="ci out" title="Checked out. Tap to check back in">Out<small>tap = back in</small>'* ]] && ok "Out button shows" || bad "Out button shows"
[[ $t == *'<td class="endc"><small>Jerry Boggs</small>K4JLB</td></tr>'* ]] && ok "name above the call sign at the end of the line (0.8.12)" || bad "name and call sign at the end of the line"
[[ $t == *'<b>3</b> checked in, <b>3</b> linked now'* ]] && ok "still counted as linked now" || bad "still counted as linked now"
c=$(php -r '$n = json_decode(file_get_contents($argv[1]), true); echo end($n["chg"])[3];' "$T/base/nets/$ID.json")
[ "$c" = out ] && ok "change noted as Checked out" || bad "change noted as Checked out ($c)"

# 5. tap Out: back in
page index.php '' do=rfout key=3123456 >/dev/null
[ "$(row 3123456 rfout)" = false ] && ok "tap Out: back in" || bad "tap Out: back in"
[ "$(row 3123456 on)" = true ] && ok "shows on now again" || bad "shows on now again"

# 6. AllStar node works the same
page index.php '' do=ci key=2000 on=1 >/dev/null
page index.php '' do=rfout key=2000 out=1 >/dev/null
[ "$(row 2000 rfout)" = true ] && ok "AllStar node checked out" || bad "AllStar node checked out"

# 7. RF still works as before
page index.php '' do=rfout key=w0 out=1 >/dev/null
[ "$(row w0 rfout)" = true ] && ok "RF still checks out" || bad "RF still checks out"
page index.php '' do=rfout key=w0 >/dev/null
[ "$(row w0 rfout)" = false ] && ok "RF still checks back in" || bad "RF still checks back in"

# 8. End Net: the roster shows the check-out time for the AllStar node
page index.php '' do=end >/dev/null
r=$(page roster.php "id=$ID")
[[ $r == *'Checked in'* || $r == *'checked in'* ]] && ok "roster opens" || bad "roster opens"
o=$(row 2000 out); [ "$o" -ge "$NOW" ] 2>/dev/null && [ "$o" -le "$(date +%s)" ] && ok "roster keeps the check-out time" || bad "roster keeps the check-out time ($o)"

[ $fail = 0 ] && echo "All check-out tests passed." || { echo "Some check-out tests FAILED."; exit 1; }
