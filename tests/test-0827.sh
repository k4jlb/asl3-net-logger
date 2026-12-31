#!/bin/bash
# Tests 0.8.27 on the real pages and the real background logger, from a temp copy (never goes online):
# taps that are sent twice count once, a tap never lands on another line or in another net, a wrong password
# holds nobody up, the waiting request answers at once, links are noticed sooner, and the password is always asked.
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

# an answer that said "not counted" got lost: whatever happened meanwhile, the second try is still not counted
fresh; tap do=rfout key=w0 call=K1AAA op=op-000101 >/dev/null
tap do=trivia call=K1AAA d=1 op=op-000102 age=60000 >/dev/null; has "$(tap do=trivia call=K1AAA d=1 op=op-000103 age=58000)" '"dup":true' "second tap for one answer: not counted"
tap do=trivia call=K1AAA d=1 op=op-000104 age=20000 >/dev/null
o=$(tap do=trivia call=K1AAA d=1 op=op-000103 age=59000); is "$(js '$n["trivia"]["K1AAA"]')" 2 "sent again after the next question's point: still not counted"
tap do=rfout key=w0 call=K1AAA out=1 op=op-000105 >/dev/null; has "$(tap do=trivia call=K1AAA d=1 op=op-000106)" '"out":true' "point for a checked-out station: not counted"
tap do=rfout key=w0 call=K1AAA op=op-000107 >/dev/null; tap do=trivia call=K1AAA d=1 op=op-000106 age=1000 >/dev/null
is "$(js '$n["trivia"]["K1AAA"]')" 2 "sent again after the station is back in: still not counted"

# 2. a tap never lands on another line
fresh
tap do=edit key=w0 oldcall=K1AAA call=K1AAA remove=1 op=op-000011 >/dev/null
is "$(js 'array_column($n["walkins"], "n")')" "[1,2]" "a line deleted: the others keep their numbers"
tap do=rfout key=w1 call=K2BBB op=op-000012 >/dev/null
is "$(js '[!isset($n["walkins"][0]["wait"]), isset($n["walkins"][1]["wait"])]')" "[true,true]" "helper's old list, tap on K2BBB: K2BBB is checked in, K3CCC is not"
has "$(tap do=rfout key=w0 call=K1AAA op=op-000013)" '"why":"gone"' "tap on the deleted line: refused"
has "$(tap do=rfout key=w2 call=K9XYZ op=op-000014)" '"why":"gone"' "line number and call sign do not match: refused"
tap do=edit key=w2 oldcall=K3CCC call=K3CCC remove=1 op=op-000015 >/dev/null; tap do=walkin via=RF call=W2NEW op=op-000016 >/dev/null
is "$(js 'array_column($n["walkins"], "n")')" "[1,3]" "a deleted last line's number is never used again"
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

# 7. nobody gets in without the password, whatever address they come from
fresh; page host '' ok=1 '' >/dev/null
for a in 100.90.1.2 192.168.1.5 8.8.8.8; do [[ $(page "g${a//./}" "SERVER_ADDR=100.101.102.103&REMOTE_ADDR=$a" '' '') == *'name="pw"'* ]] && ok "from $a, net control logged in: password" || bad "from $a: no password asked"; done
page host '' ok=1 '' do=logout >/dev/null; [[ $(page host '' '' '') == *'name="pw"'* ]] && ok "after Log out: password" || bad "after Log out: still in"

# 8. going back to 0.8.26 in the middle of a net: that version finds lines by their place in the file
fresh; tap do=walkin via=RF call=K4DDD op=op-000081 >/dev/null; tap do=edit key=w1 oldcall=K2BBB call=K2BBB remove=1 op=op-000082 >/dev/null
is "$(php -r '$n = json_decode(file_get_contents($argv[1]), true); $k = array_search("K3CCC", array_column($n["walkins"], "call")); echo array_keys($n["walkins"])[$k] === $k ? "same" : "different";' "$N")" same "a line was deleted: place and number in the file agree, so 0.8.26 deletes the right one"
has "$(page host '' ok=1 "part=sync&net=$ID&hold=0&v=x&k=")" 'data-k=\"w2\" data-c=\"K3CCC\"' "and on the page K3CCC still has its own number"

[ $fail = 0 ] && echo && echo "All 0.8.27 tests passed." || { echo; echo "Some 0.8.27 tests FAILED."; }
exit $fail
