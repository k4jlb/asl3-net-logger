#!/bin/bash
# Tests 0.8.27 on the real pages and the real background logger, from a temp copy (never goes online):
# taps that are sent twice count once, a tap never lands on another line or in another net, a wrong password
# holds nobody up, the waiting request answers at once, links are noticed sooner, and who gets in over Tailscale.
#   bash tests/test-0827.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'kill $(jobs -p) 2>/dev/null; wait 2>/dev/null; rm -rf "$T"' EXIT
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
is()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got: $1)"; }
has() { [[ $1 == *"$2"* ]] && ok "$3" || bad "$3 (got: ${1:0:300})"; }
B=$T/base; mkdir -p "$T/web" "$B/nets" "$B/live" "$B/lookup" "$T/sess" "$T/fake"
cp "$here"/../src/web/*.php "$T/web/"
sed -i "s|^const NL_BASE  = '/var/lib/net-logger';|const NL_BASE  = '$B';|; s|@VERSION@|9.9.9|; s|^const NL_CONF  = '/etc/net-logger.conf';|const NL_CONF  = '$T/net-logger.conf';|" "$T/web/common.php"
printf 'NODES="684973"\nLOOKUP="off"\n' > "$T/net-logger.conf"
php -r 'echo password_hash("test-pw", PASSWORD_DEFAULT);' > "$B/access.hash"
ID=20261210-190000; N=$B/nets/$ID.json; NOW=$(date +%s)
fresh() {
  printf '{"id":"%s","name":"Tap Net","node":"684973","netcontrol":"K4JLB","start":%s,"edits":{},"walkins":[{"call":"K1AAA","name":"A","loc":"x","via":"RF","time":%s,"wait":true},{"call":"K2BBB","name":"B","loc":"x","via":"RF","time":%s,"wait":true},{"call":"K3CCC","name":"C","loc":"x","via":"RF","time":%s,"wait":true}]}' "$ID" $((NOW-600)) $((NOW-600)) $((NOW-600)) $((NOW-600)) > "$N"
  echo "$ID 684973" > "$B/nets/active"
}
# page SID 'server vars' 'session vars' 'GET' [POST...]
page() {
  local sid=$1 sv=$2 se=$3 q=$4; shift 4
  php -d session.save_path="$T/sess" -r '
    session_name("netlogger"); session_id($argv[1]); session_start(); parse_str($argv[3], $s); foreach ($s as $k => $v) $_SESSION[$k] = $v; $_SESSION["csrf"] = $_SESSION["csrf"] ?? "tok";
    parse_str($argv[2], $x); foreach ($x as $k => $v) $_SERVER[$k] = $v; parse_str($argv[4], $_GET); $p = array_slice($argv, 5);
    $_SERVER["REQUEST_METHOD"] = $p ? "POST" : "GET";
    foreach ($p as $kv) { $e = explode("=", $kv, 2); $_POST[$e[0]] = $e[1] ?? ""; }
    if ($p) $_POST["csrf"] = $_POST["csrf"] ?? $_SESSION["csrf"];
    include $argv[0] === "" ? "" : getenv("PG");' "$sid" "$sv" "$se" "$q" "$@" 2>&1
}
export PG=$T/web/index.php
tap() { page host '' ok=1 '' ajax=1 src=aaaaaaaa11 net=$ID "$@"; }
js() { php -r '$n = json_decode(file_get_contents($argv[1]), true); echo json_encode(eval("return $argv[2];"));' "$N" "$1"; }

# 1. the same tap sent twice (the first answer got lost) counts once
fresh
tap do=rfout key=w0 call=K1AAA op=op-000001 >/dev/null
a=$(tap do=trivia call=K1AAA d=1 op=op-000002); b=$(tap do=trivia call=K1AAA d=1 op=op-000002)
has "$a" '"score":1,"dup":false' "trivia point counted"; has "$b" '"again":true' "same tap again: answered from the first time"
tap do=trivia call=K1AAA d=-1 op=op-000003 >/dev/null; tap do=trivia call=K1AAA d=1 op=op-000004 >/dev/null; tap do=trivia call=K1AAA d=-1 op=op-000003 >/dev/null
is "$(js '$n["trivia"]["K1AAA"]')" 1 "an old minus sent again does not take another point"
r=$(js '$n["rev"]'); tap do=walkin via=RF call=W1NEW op=op-000005 >/dev/null; tap do=walkin via=RF call=W1NEW op=op-000005 >/dev/null
is "$(js '[count($n["walkins"]), $n["rev"]]')" "[4,$((r+1))]" "Add sent twice: one line, one note"
tap do=trivia call=W1NEW d=1 op=op-000006 age=40000 >/dev/null; o=$(tap do=trivia call=W1NEW d=1 op=op-000007 age=20000)
has "$o" '"score":2,"dup":false' "two points tapped 20 seconds apart, both sent late: both count"
o=$(tap do=trivia call=W1NEW d=1 op=op-000008 age=19000); has "$o" '"dup":true' "two taps for one answer still count once"

# 2. a tap never lands on another line
fresh
tap do=edit key=w0 oldcall=K1AAA call=K1AAA remove=1 op=op-000011 >/dev/null
is "$(js 'array_keys($n["walkins"])')" "[1,2]" "a line deleted: the others keep their numbers"
tap do=rfout key=w1 call=K2BBB op=op-000012 >/dev/null
is "$(js '[!isset($n["walkins"][1]["wait"]), isset($n["walkins"][2]["wait"])]')" "[true,true]" "helper's old list, tap on K2BBB: K2BBB is checked in, K3CCC is not"
has "$(tap do=rfout key=w0 call=K1AAA op=op-000013)" '"why":"gone"' "tap on the deleted line: refused"
has "$(tap do=rfout key=w2 call=K9XYZ op=op-000014)" '"why":"gone"' "line number and call sign do not match: refused"
tap do=edit key=w2 oldcall=K3CCC call=K3CCC remove=1 op=op-000015 >/dev/null; tap do=walkin via=RF call=W2NEW op=op-000016 >/dev/null
is "$(js 'array_keys($n["walkins"])')" "[1,3]" "a deleted last line's number is never used again"
has "$(tap do=edit key=w1 oldcall=K7OLD call=K7OLD name=X op=op-000017)" '"why":"gone"' "Edit on a line changed meanwhile: refused"

# 3. a tap never lands in another net
is "$(page host '' ok=1 '' ajax=1 net=20261209-190000 do=walkin call=W3LATE op=op-000021)" '{"ok":false,"why":"ended"}' "tap for a net that ended: refused, next net untouched"
page host '' ok=1 '' net=20261209-190000 do=walkin call=W3LATE >/dev/null; is "$(js 'count($n["walkins"])')" 2 "same without JavaScript"
is "$(page zz '' '' '' ajax=1 net=$ID do=walkin call=W3LATE op=op-000022)" '{"ok":false,"why":"login"}' "not logged in: refused"

# 4. a wrong password holds nobody up
fresh; page bad1 '' '' '' do=login pw=nope >/dev/null & sleep 0.5
t=$(date +%s%N); tap do=rfout key=w0 call=K1AAA op=op-000031 >/dev/null; t=$(( ($(date +%s%N) - t) / 1000000 ))
[ $t -lt 900 ] && ok "tap while someone types a wrong password: $t ms" || bad "tap waited $t ms for a wrong password"

# 5. the waiting request
sync() { page host '' ok=1 "part=sync&net=$ID&hold=$1&v=$2&k=${3:-}"; }
v() { php -r 'echo json_decode($argv[1], true)["v"];' "$1"; }
until [ $(( $(date +%s) % 20 )) -lt 9 ]; do sleep 1; done   # not across the 20-second redraw
o=$(sync 0 x); has "$o" 'K2BBB' "unknown list: the whole list comes at once"; V=$(v "$o")
t=$(date +%s%N); o=$(sync 2 "$V"); t=$(( ($(date +%s%N) - t) / 1000000 ))
[[ $t -ge 1900 && $o != *full* ]] && ok "nothing new: waits, then a short answer" || bad "nothing new ($t ms, ${o:0:100})"
wake() { ( sleep 0.7; eval "$1" ) & t=$(date +%s%N); o=$(sync 5 "$V" "${K:-}"); t=$(( ($(date +%s%N) - t) / 1000000 )); [ $t -lt 1700 ] && has "$o" "$2" "$3 ($t ms)" || bad "$3 took $t ms"; }
wake 'tap do=rfout key=w1 call=K2BBB op=op-000041 >/dev/null' '"full"' "a tap on another screen wakes it, list included"; V=$(v "$o")
wake "echo '$NOW J 55553' >> $B/live/$ID.events" 55553 "a station linking in wakes it"; V=$(v "$o")
wake 'echo "$(date +%s) 0 55553" > $B/live/$ID.talk' '"k":["55553"]' "someone talking wakes it"
K=55553; wake 'rm $B/nets/active' '"ended":true' "End Net wakes it"

# 6. the logger looks at the links as soon as they change
fresh; rm -f "$B/live/"*; export NL_BASE=$B NL_ASTERISK=$here/fake-asterisk.sh FAKE_DIR=$T/fake NL_LOOKUP=off NL_ASTDB_SYS=$T/none NL_CURL=/bin/false
printf '*** CONNECTED NODES ***\n\n<NONE>\n' > "$T/fake/nodes.txt"; : > "$T/fake/lstats.txt"; printf 'RPT_RXKEYED=0\nRPT_ALINKS=0\nRPT_LINKS=0\n' > "$T/fake/xnode.txt"
bash "$here/../src/net-logger-poll.sh" >/dev/null 2>&1 & P=$!
sleep 2.5
printf '*** CONNECTED NODES ***\n\nT55553, T55554\n' > "$T/fake/nodes.txt"; printf 'RPT_RXKEYED=0\nRPT_ALINKS=1,55553TU\nRPT_LINKS=2,T55553,T55554\n' > "$T/fake/xnode.txt"
sleep 1.8; grep -q ' J 55553$' "$B/live/$ID.events" && grep -q ' J 55554$' "$B/live/$ID.events" && ok "links noticed within 2 seconds (every 5 before)" || bad "links noticed within 2 seconds"
printf '*** CONNECTED NODES ***\n\n<NONE>\n' > "$T/fake/nodes.txt"; printf 'RPT_RXKEYED=0\nRPT_ALINKS=0\nRPT_LINKS=0\n' > "$T/fake/xnode.txt"
sleep 1.8; grep -q ' L 55553$' "$B/live/$ID.events" && ok "leaving noticed within 2 seconds" || bad "leaving noticed"
kill $P; wait $P 2>/dev/null

# 7. who gets in without the password: only over this node's Tailscale, only while someone with the password is there
fresh; rm -f "$B"/nets/.in-*; export NL_TEST_TS_ADDR=100.101.102.103
TS='SERVER_ADDR=100.101.102.103&REMOTE_ADDR=100.90.1.2&HTTP_HOST=100.101.102.103'
inn() { [[ $(page "$1" "$2" '' '') == *'id="live"'* ]] && echo in || echo password; }
is "$(inn g1 "$TS")" password "nobody logged in: password"
page host '' ok=1 '' >/dev/null
is "$(inn g2 "$TS")" in "net control logged in: helper over Tailscale is let in"
is "$(ls "$B"/nets/.in-* | wc -l)" 1 "the helper does not count as net control"
is "$(inn g3 "${TS/100.90.1.2/192.168.1.5}")" password "home network: password"
is "$(inn g4 "${TS/100.90.1.2/8.8.8.8}")" password "internet: password"
is "$(inn g5 "${TS/100.90.1.2/100.128.1.2}")" password "100.128.x.x is not Tailscale: password"
is "$(inn g6 'SERVER_ADDR=100.70.1.1&REMOTE_ADDR=100.90.1.2&HTTP_HOST=100.70.1.1')" password "100.x address that is not on the Tailscale interface: password"
is "$(inn g7 "$TS&HTTP_X_FORWARDED_FOR=100.90.1.2")" password "through a proxy: password"
is "$(inn g8 "${TS%&HTTP_HOST*}&HTTP_HOST=evil.example.com")" password "under a strange web address: password"
is "$(inn g9 "${TS%&HTTP_HOST*}&HTTP_HOST=node1.tail1234.ts.net")" in "by its Tailscale name: let in"
is "$(NL_TEST_TS_ADDR= ; unset NL_TEST_TS_ADDR; inn g10 "$TS")" password "no Tailscale on this node: password"
touch -d '-11 min' "$B"/nets/.in-*
is "$(inn g11 "$TS")" password "net control gone for 11 minutes: a new helper needs the password"
still() { [[ $(page "$1" "$TS" 'ok=1&guest=1' '') == *'id="live"'* ]] && echo in || echo password; }
is "$(still g20)" in "a helper already in goes on with the running net"
rm "$B/nets/active"; [[ $(page g21 "$TS" 'ok=1&guest=1' '') == *'Log in</button>'* ]] && ok "no net running any more: that helper needs the password too" || bad "helper still in without a net"
fresh; page host '' ok=1 '' >/dev/null; page host '' ok=1 '' do=logout >/dev/null
is "$(ls "$B"/nets/.in-* 2>/dev/null | wc -l)" 0 "net control presses Log out: the door closes"
is "$(still g22)$(inn g23 "$TS")" passwordpassword "and the helper is out as well"

[ $fail = 0 ] && echo && echo "All 0.8.27 tests passed." || { echo; echo "Some 0.8.27 tests FAILED."; }
exit $fail
