#!/bin/bash
# Tests the background logger against a fake Asterisk. Changes nothing outside a temp folder.
#   bash tests/test-poll.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/base/nets" "$T/base/live" "$T/base/lookup" "$T/fake/hamdb"
export NL_BASE=$T/base NL_ASTERISK=$here/fake-asterisk.sh FAKE_DIR=$T/fake NL_ONCE=1
export NL_ASTDB_SYS=$T/none/astdb.txt NL_CURL=$here/fake-curl.sh NL_LOOKUP_URL=https://api.example NL_NAMEFILES=$T/fake/people.txt NL_NODELISTS=$T/fake/astdb.txt
: > "$T/fake/astdb.txt"
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
round() { bash "$here/../src/net-logger-poll.sh"; }
ID=20261208-190000; EV=$T/base/live/$ID.events

# 1. no net started: nothing written, Asterisk not asked
round; [ -z "$(ls "$T/base/live")" ] && ok "idle when no net" || bad "idle when no net"

# 2. bad active file is ignored
echo "../../etc 1234" > "$T/base/nets/active"; round
[ -z "$(ls "$T/base/live")" ] && ok "rejects a bad net id" || bad "rejects a bad net id"

# 3. start: two already linked (one T, one R), own node left out, monitor link from lstats added
echo "$ID 684973" > "$T/base/nets/active"
printf '************************* CONNECTED NODES *************************\n\nT684971, R2000, T684973\n' > "$T/fake/nodes.txt"
printf 'NODE  PEER  RECONNECTS  DIRECTION  CONNECT TIME  CONNECT STATE\n----\n684971  1.2.3.4  0  OUT  00:01:00:000  ESTABLISHED\n55555  5.6.7.8  0  IN  00:00:10:000  ESTABLISHED\n66666  5.6.7.9  0  IN  00:00:01:000  CONNECTING\n' > "$T/fake/lstats.txt"
round
grep -q " START 684973$" "$EV" && ok "START line" || bad "START line"
for n in 684971 2000 55555; do grep -q " J $n$" "$EV" && ok "joined $n" || bad "joined $n"; done
grep -q " J 684973$" "$EV" && bad "own node logged" || ok "own node not logged"
grep -q " J 66666$" "$EV" && bad "half-open link logged" || ok "half-open link not logged"

# 4. Asterisk does not answer: nobody is marked as left
rm "$T/fake/nodes.txt"; round
grep -q " L " "$EV" && bad "missed answer marked leaves" || ok "missed answer changes nothing"

# 5. one leaves, an EchoLink station joins (call sign saved)
printf '*** CONNECTED NODES ***\n\nT684971, T3123456\n' > "$T/fake/nodes.txt"; : > "$T/fake/lstats.txt"
printf '123456|KD4XYZ-L|1.1.1.1\n' > "$T/fake/echolink.txt"
round
grep -q " L 2000$" "$EV" && ok "left 2000" || bad "left 2000"
grep -q " L 55555$" "$EV" && ok "left 55555" || bad "left 55555"
grep -q " J 3123456$" "$EV" && ok "EchoLink joined" || bad "EchoLink joined"
grep -qx "3123456|KD4XYZ-L" "$T/base/live/$ID.names" && ok "EchoLink call saved" || bad "EchoLink call saved"
[ "$(grep -c " J 684971$" "$EV")" = 1 ] && ok "no double join" || bad "no double join"

# 6. restart after a long stop: GAP line, no second START
sed -i "1s/.*/$(( $(date +%s) - 600 ))/" "$T/base/live/$ID.now"; round
grep -q " GAP " "$EV" && ok "GAP after restart" || bad "GAP after restart"
[ "$(grep -c START "$EV")" = 1 ] && ok "one START only" || bad "one START only"

# 7. <NONE>: everyone left
printf '*** CONNECTED NODES ***\n\n<NONE>\n' > "$T/fake/nodes.txt"; round
grep -q " L 3123456$" "$EV" && ok "all left on <NONE>" || bad "all left on <NONE>"

# ---------------------------------------------------------------- name lookup
CACHE=$T/base/lookup/names.txt
calls() { grep -c "^$1$" "$T/fake/curl.log" 2>/dev/null || true; }
ID2=20261209-190000; EV2=$T/base/live/$ID2.events
echo "$ID2 684973" > "$T/base/nets/active"
printf '684971|K4JLB|Car node|Ohio\n55555|K7RTP|Home|Mesa AZ\n66666|W9NOPE||\n' > "$T/fake/astdb.txt"
printf 'K4JLB|Jerry\n' > "$T/fake/people.txt"
printf '{"hamdb":{"version":"1","callsign":{"call":"K7RTP","fname":"ROBERT","mi":"T","name":"PARKER","addr2":"MESA","state":"AZ","country":"United States"},"messages":{"status":"OK"}}}' > "$T/fake/hamdb/K7RTP.json"
printf '{"hamdb":{"version":"1","callsign":{"call":"NOT_FOUND","fname":"NOT_FOUND","name":"NOT_FOUND"},"messages":{"status":"NOT_FOUND"}}}' > "$T/fake/hamdb/W9NOPE.json"

# 8. a new station with no name anywhere is looked up once and kept
printf '*** CONNECTED NODES ***\n\nT55555\n' > "$T/fake/nodes.txt"; : > "$T/fake/lstats.txt"; round
grep -q "^K7RTP|Robert Parker|Mesa, AZ|[0-9]*$" "$CACHE" && ok "looked up K7RTP and saved the name" || bad "looked up K7RTP and saved the name"

# 9. a station StumpyWare already has a name for is not looked up
printf '*** CONNECTED NODES ***\n\nT55555, T684971\n' > "$T/fake/nodes.txt"; round
[ "$(calls K4JLB)" = 1 ] && ok "known name: looked up once, for the town" || bad "known name: looked up once, for the town"

# 10. the same call sign is never asked twice (leaves and links again)
printf '*** CONNECTED NODES ***\n\n<NONE>\n' > "$T/fake/nodes.txt"; round
printf '*** CONNECTED NODES ***\n\nT55555\n' > "$T/fake/nodes.txt"; round
[ "$(calls K7RTP)" = 1 ] && ok "asked only once" || bad "asked only once ($(calls K7RTP))"

# 11. not found is kept too (never asked again), with no name
printf '*** CONNECTED NODES ***\n\nT55555, T66666\n' > "$T/fake/nodes.txt"; round
grep -q "^W9NOPE|||[0-9]*$" "$CACHE" && ok "not-found kept" || bad "not-found kept"
printf '*** CONNECTED NODES ***\n\nT55555\n' > "$T/fake/nodes.txt"; round
printf '*** CONNECTED NODES ***\n\nT55555, T66666\n' > "$T/fake/nodes.txt"; round
[ "$(calls W9NOPE)" = 1 ] && ok "not-found not asked again" || bad "not-found not asked again"

# 12. no internet: nothing is saved, so it can be asked later
printf '*** CONNECTED NODES ***\n\nT55555, T66666, T3222222\n' > "$T/fake/nodes.txt"
printf '222222|KB1OFF-R|1.1.1.1\n' > "$T/fake/echolink.txt"; round
[ "$(calls KB1OFF)" = 1 ] && ok "EchoLink call sign looked up" || bad "EchoLink call sign looked up"
grep -q "^KB1OFF|" "$CACHE" && bad "offline answer saved" || ok "offline: nothing saved"

# 13. an RF check-in typed by net control is looked up too
printf '{"id":"%s","walkins":[{"call":"N0RF","name":""}]}' "$ID2" > "$T/base/nets/$ID2.json"
printf '{"hamdb":{"callsign":{"call":"N0RF","fname":"ANN","name":"O\x27BRIEN-SMITH","addr2":"TORONTO","state":"ON","country":"Canada"},"messages":{"status":"OK"}}}' > "$T/fake/hamdb/N0RF.json"
round
grep -q "^N0RF|Ann O'Brien-Smith|Toronto, ON|" "$CACHE" && ok "typed RF check-in looked up" || bad "typed RF check-in looked up"

# 13b. a typed check-in that already has a name (the page looked it up on Add) is not asked again
printf '{"id":"%s","walkins":[{"call":"K1HAS","name":"Already Named","loc":"Kingsport, TN"}]}' "$ID2" > "$T/base/nets/$ID2.json"; touch -d '+3 sec' "$T/base/nets/$ID2.json"; round
[ "$(calls K1HAS)" = 0 ] && ok "typed check-in with name and town not looked up again" || bad "typed check-in with name and town not looked up again"

# 13c. a typed check-in with a name (e.g. from StumpyWare) but no town IS looked up, for the town
printf 'K1TOWN|Known Name\n' >> "$T/fake/people.txt"
printf '{"hamdb":{"version":"1","callsign":{"call":"K1TOWN","fname":"JERRY","mi":"W","name":"TOMLINSON","addr2":"KINGSPORT","state":"TN","country":"United States"},"messages":{"status":"OK"}}}' > "$T/fake/hamdb/K1TOWN.json"
printf '{"id":"%s","walkins":[{"call":"K1TOWN","name":"Known Name","loc":""}]}' "$ID2" > "$T/base/nets/$ID2.json"; touch -d '+4 sec' "$T/base/nets/$ID2.json"; round
grep -q "^K1TOWN|Jerry Tomlinson|Kingsport, TN|" "$CACHE" && ok "name known, no town: town looked up" || bad "name known, no town: town looked up"

# 14. a name typed in My regulars is never looked up
printf 'W1REG Bob\n' > "$T/base/nets/regulars.txt"
printf '{"id":"%s","walkins":[{"call":"W1REG"}]}' "$ID2" > "$T/base/nets/$ID2.json"; touch -d '+5 sec' "$T/base/nets/$ID2.json"; round
[ "$(calls W1REG)" = 1 ] && ok "My regulars call typed in: looked up once for the town" || bad "My regulars call typed in: looked up once for the town"

# 15. turned off in the settings file (LOOKUP="off"): no lookups; the old page switch is ignored now
echo 'LOOKUP="off"' > "$T/net-logger.conf"; export NL_CONF=$T/net-logger.conf
printf '{"id":"%s","walkins":[{"call":"K1OFF"}]}' "$ID2" > "$T/base/nets/$ID2.json"; touch -d '+10 sec' "$T/base/nets/$ID2.json"; round
[ "$(calls K1OFF)" = 0 ] && ok "lookup turned off in the settings file" || bad "lookup turned off in the settings file"
echo '{"sort":"time","lookup":"off"}' > "$T/base/nets/settings.json"; echo 'NODES="684973"' > "$NL_CONF"
printf '{"id":"%s","walkins":[{"call":"K1ON"}]}' "$ID2" > "$T/base/nets/$ID2.json"; touch -d '+15 sec' "$T/base/nets/$ID2.json"; round
[ "$(calls K1ON)" -ge 1 ] && ok "old page switch ignored: lookup stays on" || bad "old page switch ignored: lookup stays on"
rm -f "$T/base/nets/settings.json"; unset NL_CONF

# 15a. after a restart, a station that was already linked is looked up too
printf '{"hamdb":{"version":"1","callsign":{"call":"WA1TDH","fname":"JAMES","name":"HARRIMAN","addr2":"BOSTON","state":"MA","country":"United States"},"messages":{"status":"OK"}}}' > "$T/fake/hamdb/WA1TDH.json"
printf '77777|WA1TDH||\n' >> "$T/fake/astdb.txt"
printf '%s\n77777\n' "$(date +%s)" > "$T/base/live/$ID2.now"
printf '*** CONNECTED NODES ***\n\nT77777\n' > "$T/fake/nodes.txt"
printf '{"id":"%s","walkins":[]}' "$ID2" > "$T/base/nets/$ID2.json"   # (K1ON etc. above are not in line again)
echo "$ID2 684973" > "$T/base/nets/active"; round
grep -q "^WA1TDH|James Harriman|Boston, MA|" "$CACHE" && ok "already-linked station looked up after restart" || bad "already-linked station looked up after restart"

# 15b. RF check-ins of an earlier net that still have no name are looked up when the logger starts
rm -f "$T/base/nets/active"
printf '{"id":"20261201-190000","walkins":[{"call":"KO4OBY","name":""}]}' > "$T/base/nets/20261201-190000.json"
printf '{"hamdb":{"version":"1","callsign":{"call":"KO4OBY","fname":"Nicholas","mi":"A","name":"Gamotis","addr2":"Quinton","state":"VA","country":"United States"},"messages":{"status":"OK"}}}' > "$T/fake/hamdb/KO4OBY.json"
round
grep -q "^KO4OBY|Nicholas Gamotis|Quinton, VA|" "$CACHE" && ok "earlier net's RF check-in looked up at start" || bad "earlier net's RF check-in looked up at start"
round
[ "$(calls KO4OBY)" = 1 ] && ok "earlier net's call sign asked only once" || bad "earlier net's call sign asked only once ($(calls KO4OBY))"
rm -f "$T/base/nets/20261201-190000.json"
echo "$ID2 684973" > "$T/base/nets/active"

# 15c. the old HamDB address (no /v1/) gives no names: the logger must use the /v1/ address
grep -q "^K7RTP|Robert" "$CACHE" && ok "uses HamDB /v1/ address" || bad "uses HamDB /v1/ address"

# 15d. no StumpyWare and no AllStarLink node list on this node: the logger fetches its own node list,
# so a linked node still gets its call sign (and then its name and town)
rm -f "$T/base/nets/active"
for i in $(seq 1 30); do echo "6000$i|W0N$i|desc|Town $i"; done > "$T/fake/allmondb.txt"
echo "499999|N9SA|Standalone node|Somewhere, TN" >> "$T/fake/allmondb.txt"
round
grep -q "^499999|N9SA|" "$T/base/lookup/astdb.txt" && ok "own AllStarLink node list fetched" || bad "own AllStarLink node list fetched"
n1=$(grep -c ALLMONDB "$T/fake/curl.log"); round
[ "$(grep -c ALLMONDB "$T/fake/curl.log")" = "$n1" ] && ok "node list not fetched again while fresh" || bad "node list not fetched again while fresh"
printf '{"hamdb":{"version":"1","callsign":{"call":"N9SA","fname":"SAM","name":"ALONE","addr2":"KNOXVILLE","state":"TN","country":"United States"},"messages":{"status":"OK"}}}' > "$T/fake/hamdb/N9SA.json"
NL_NODELISTS="$T/base/lookup/astdb.txt" bash -c '
  ID3=20261210-190000; echo "$ID3 684973" > "$NL_BASE/nets/active"
  printf "*** CONNECTED NODES ***\n\nT499999\n" > "$FAKE_DIR/nodes.txt"; : > "$FAKE_DIR/lstats.txt"
  bash "$0"; bash "$0"; rm -f "$NL_BASE/nets/active"' "$here/../src/net-logger-poll.sh"
grep -q "^N9SA|Sam Alone|Knoxville, TN|" "$CACHE" && ok "linked node with no StumpyWare: name and town looked up" || bad "linked node with no StumpyWare: name and town looked up"

# 16. a net deleted on the web page: its old log is tidied up while idle; a kept net's log stays
rm -f "$T/base/nets/active" "$T/base/nets/$ID2.json"
echo '{}' > "$T/base/nets/$ID.json"
touch -d '-2 hours' "$T/base/live/$ID.events" "$T/base/live/$ID2.events"
round
[ -f "$T/base/live/$ID.events" ] && ok "kept net's log stays" || bad "kept net's log stays"
[ ! -e "$T/base/live/$ID2.events" ] && [ ! -e "$T/base/live/$ID2.now" ] && ok "deleted net's log tidied" || bad "deleted net's log tidied"

# 16b. the daily "newer version" check: saved once, not asked again while fresh, odd answers ignored
VF=$T/base/lookup/latest-version.txt
rm -f "$T/base/nets/active" "$VF"; echo "9.9.9" > "$T/fake/VERSION"
round
[ "$(cat "$VF" 2>/dev/null)" = "9.9.9" ] && ok "newest version saved" || bad "newest version saved"
n1=$(grep -c '^VERSION$' "$T/fake/curl.log"); round
[ "$(grep -c '^VERSION$' "$T/fake/curl.log")" = "$n1" ] && ok "version not asked again the same day" || bad "version not asked again the same day"
touch -d '-2 days' "$VF"; echo '<html>9.9.10</html>' > "$T/fake/VERSION"; round
[ "$(cat "$VF")" = "9.9.9" ] && ok "odd version answer ignored, old one kept" || bad "odd version answer ignored, old one kept"
rm -f "$T/fake/VERSION"; touch -d '-2 days' "$VF"; round
[ "$(cat "$VF")" = "9.9.9" ] && ok "no internet: old answer kept" || bad "no internet: old answer kept"
echo 'UPDATE_CHECK="off"' > "$T/conf"; echo "9.9.11" > "$T/fake/VERSION"; n1=$(grep -c '^VERSION$' "$T/fake/curl.log")
NL_CONF=$T/conf bash "$here/../src/net-logger-poll.sh"
[ "$(grep -c '^VERSION$' "$T/fake/curl.log")" = "$n1" ] && [ ! -e "$VF" ] && ok "UPDATE_CHECK=off: not asked, notice removed" || bad "UPDATE_CHECK=off: not asked, notice removed"
# the page header: red pulsing link only when GitHub has a higher number
cur=$(tr -d ' \r\n' < "$here/../VERSION")
hdr() { printf '%s\n' "$1" > "$T/latest"; NL_TEST_LATEST=$T/latest php -r '
  $s = file_get_contents($argv[1]); $s = str_replace("@VERSION@", $argv[2], $s);
  $f = sys_get_temp_dir() . "/nlc" . getmypid() . ".php"; file_put_contents($f, $s); include $f; unlink($f); echo nl_ver_html();' \
  "$here/../src/web/common.php" "$cur" 2>&1; }
o=$(hdr 99.0.0); [[ $o == *'class="ver upd"'*'#update'*'99.0.0 available'* ]] && ok "header: newer version shown in red with update link" || bad "header: newer version shown ($o)"
o=$(hdr "$cur"); [[ $o == '<span class="ver">'*'</span>' ]] && ok "header: same version, plain" || bad "header: same version, plain ($o)"
o=$(hdr 0.0.1); [[ $o != *upd* ]] && ok "header: older number on GitHub, plain" || bad "header: older number on GitHub, plain"
o=$(hdr '1.0<script>'); [[ $o != *upd* && $o != *script* ]] && ok "header: odd file ignored" || bad "header: odd file ignored"
grep -q 'prefers-reduced-motion' "$here/../src/web/style.css" && ok "pulse respects reduced motion" || bad "pulse respects reduced motion"

# 16b. sort: by first name when nothing was picked; stations with no name last, by call sign
o=$(php -r '
  $s = file_get_contents($argv[1]); $f = sys_get_temp_dir() . "/nls" . getmypid() . ".php"; file_put_contents($f, $s); include $f; unlink($f);
  $r = [["call"=>"W9ZZ","name"=>"","in"=>1],["call"=>"K1BB","name"=>"Zack Smith","in"=>2],["call"=>"N4AA","name"=>"","in"=>3],["call"=>"K4JLB","name"=>"jerry Boggs","in"=>4],["call"=>"W1AL","name"=>"Al Jones","in"=>5]];
  echo (is_readable(NL_NETS . "/settings.json") ? "skip" : nl_sort_mode()), " ", implode(",", array_column(nl_sort_by_name($r), "call"));' \
  "$here/../src/web/common.php" 2>&1)
case "$o" in skip*) ok "sort default (skipped: real settings file here)";; name\ *) ok "sort: first name is the default";; *) bad "sort: first name is the default ($o)";; esac
[ "${o#* }" = "W1AL,K4JLB,K1BB,N4AA,W9ZZ" ] && ok "sort: no name last, by call sign" || bad "sort: no name last, by call sign ($o)"
grep -q "'time' ? 'time' : 'name'" "$here/../src/web/common.php" && ok "sort: a saved 'time' choice is kept" || bad "sort: a saved 'time' choice is kept"

# 18. 0.8.22 who is talking: straight links keyed up are listed; a hub (nodes behind it) never is
echo "$ID 684973" > "$T/base/nets/active"
printf '*** CONNECTED NODES ***\n\nT612345, T29359, T1234, T3999111\n' > "$T/fake/nodes.txt"; : > "$T/fake/lstats.txt"
TK=$T/base/live/$ID.talk
printf 'Variables:\nRPT_RXKEYED=0\nRPT_ALINKS=3,612345TK,29359TK,3999111TU\nRPT_LINKS=4,T612345,T29359,T1234,T3999111\n' > "$T/fake/xnode.txt"
round; read -r tt rf rest < "$TK" 2>/dev/null
[[ $tt =~ ^[0-9]+$ && $rf == 0 && $rest == 612345 ]] && ok "talk: straight link keyed listed, hub left out ($(cat "$TK"))" || bad "talk: keyed list ($(cat "$TK" 2>&1))"
printf 'RPT_RXKEYED=1\nRPT_ALINKS=2,612345TU,3999111TK\nRPT_LINKS=2,T612345,T3999111\n' > "$T/fake/xnode.txt"
round; read -r tt rf rest < "$TK"
[[ $rf == 1 && $rest == 3999111 ]] && ok "talk: EchoLink keyed and RF heard ($(cat "$TK"))" || bad "talk: EchoLink + RF ($(cat "$TK"))"
printf 'RPT_RXKEYED=0\nRPT_ALINKS=1,612345CK\nRPT_LINKS=1,C612345\n' > "$T/fake/xnode.txt"
round; read -r tt rf rest < "$TK"
[[ $rf == 0 && -z ${rest:-} ]] && ok "talk: a link still connecting is never listed" || bad "talk: connecting link ($(cat "$TK"))"
rm -f "$T/fake/xnode.txt"; round
[ ! -e "$TK" ] && ok "talk: no answer from Asterisk: no talk file (nobody shown)" || bad "talk: no answer ($(cat "$TK"))"
NL_TALK=0 round; [ ! -e "$TK" ] && ok "talk: NL_TALK=0 does not look" || bad "talk: NL_TALK=0"

# 17. the web pages have no PHP errors
for f in "$here"/../src/web/*.php; do php -l "$f" >/dev/null 2>&1 && ok "php ok: $(basename "$f")" || bad "php error: $(basename "$f")"; done

echo; [ $fail = 0 ] && echo "All poll tests passed." || { echo "Some poll tests FAILED."; exit 1; }
