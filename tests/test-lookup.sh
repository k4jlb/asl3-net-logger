#!/bin/bash
# Tests the instant name lookup of the web page (Add / Edit) against fake HamDB and QRZ sites
# on 127.0.0.1. Never goes online, changes nothing outside a temp folder.
#   bash tests/test-lookup.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); PORT=$((20000 + RANDOM % 20000))
python3 "$here/fake-sites.py" "$PORT" "$T/posts.log" & SRV=$!
trap 'kill $SRV 2>/dev/null; rm -rf "$T"' EXIT
for i in 1 2 3 4 5 6 7 8 9 10; do (exec 3<>/dev/tcp/127.0.0.1/$PORT) 2>/dev/null && break; sleep 0.3; done
export no_proxy=127.0.0.1 NO_PROXY=127.0.0.1 http_proxy= https_proxy= HTTP_PROXY= HTTPS_PROXY=
export NL_TEST_HAMDB_URL=http://127.0.0.1:$PORT NL_TEST_QRZ_URL=http://127.0.0.1:$PORT/xml/current/
export NL_TEST_QRZ_CONF=$T/qrz.conf NL_TEST_QRZ_KEY=$T/qrz-session
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
look() { php -r 'require $argv[1]; $r = nl_lookup_now($argv[2]); echo $r === null ? "NULL" : implode("|", $r);' "$here/../src/web/common.php" "$1" 2>&1; }

# 1. no QRZ login: HamDB answers (through its "moved" redirect too)
[ "$(look K7RTP)" = "Robert Poore|Rogersville, TN" ] && ok "HamDB name and town" || bad "HamDB name and town: $(look K7RTP)"
[ "$(look K44KOY)" = "|" ] && ok "unknown call sign: blank, no error" || bad "unknown call sign: $(look K44KOY)"
[ "$(look 'not a call')" = "NULL" ] && ok "not a call sign: nothing asked" || bad "not a call sign"
[ ! -e "$T/posts.log" ] && ok "QRZ not asked without a login" || bad "QRZ not asked without a login"

# 2. QRZ login set up: QRZ first, password sent in the POST body
printf '# net-logger-installer-v1\nQRZ_USER="K4JLB"\nQRZ_PASS="p@ss "word"\n' > "$T/qrz.conf"
[ "$(look KO4OBY)" = "Nick Gamotis|Quinton, VA" ] && ok "QRZ name and town" || bad "QRZ name and town: $(look KO4OBY)"
[ "$(cat "$T/qrz-session")" = KEY10123456789abcdef ] && ok "QRZ session key kept" || bad "QRZ session key kept"
[ "$(look KO4OBY)" = "Nick Gamotis|Quinton, VA" ] && [ "$(grep -c username "$T/posts.log")" = 1 ] && ok "logged in only once" || bad "logged in only once"
# 3. QRZ does not know it: HamDB fills in
[ "$(look K7RTP)" = "Robert Poore|Rogersville, TN" ] && ok "QRZ not found: HamDB used" || bad "QRZ not found: HamDB used: $(look K7RTP)"
# 4. QRZ session ended: logs in again by itself
echo OLDKEY0123456789 > "$T/qrz-session"
[ "$(look KO4OBY)" = "Nick Gamotis|Quinton, VA" ] && ok "expired session: logged in again" || bad "expired session: $(look KO4OBY)"
# 5. wrong QRZ password: HamDB still answers
printf 'QRZ_USER="K4JLB"\nQRZ_PASS="wrong"\n' > "$T/qrz.conf"; rm -f "$T/qrz-session"
[ "$(look KO4OBY)" = "Nicholas Gamotis|Quinton, VA" ] && ok "bad QRZ login: HamDB used" || bad "bad QRZ login: $(look KO4OBY)"
# 6. no site answers: null, and quickly
kill $SRV; wait $SRV 2>/dev/null; s=$(date +%s)
[ "$(look W1AW)" = "NULL" ] && ok "offline: no answer" || bad "offline: $(look W1AW)"
[ $(( $(date +%s) - s )) -le 9 ] && ok "offline: gave up quickly" || bad "offline: too slow"
# 6b. (offline part is above) see test 8 for a name known without a town
# 7. the password never appears in an address
grep -q 'password' "$T/posts.log" && ! grep -q 'p@ss' <(grep -v '"password"' "$T/posts.log") && ok "password only in POST body" || bad "password only in POST body"

# 8. a name the node already knows (StumpyWare) but no town: the town is looked up, the known name kept
python3 "$here/fake-sites.py" "$PORT" "$T/posts.log" & SRV=$!
for i in 1 2 3 4 5 6 7 8 9 10; do (exec 3<>/dev/tcp/127.0.0.1/$PORT) 2>/dev/null && break; sleep 0.3; done
rm -f "$T/qrz.conf"
know() { php -r 'require $argv[1]; $r = nl_lookup_now($argv[2], [$argv[3], "", ""]); echo $r === null ? "NULL" : implode("|", $r);' "$here/../src/web/common.php" "$1" "$2" 2>&1; }
[ "$(know K7RTP 'Robert A Poore')" = "Robert A Poore|Rogersville, TN" ] && ok "known name, no town: town looked up, name kept" || bad "known name, no town: $(know K7RTP 'Robert A Poore')"
[ "$(know K44KOY 'Some One')" = "Some One|" ] && ok "known name, town not found: name kept" || bad "known name, town not found: $(know K44KOY 'Some One')"

echo; [ $fail = 0 ] && echo "All lookup tests passed." || { echo "Some lookup tests FAILED."; exit 1; }
