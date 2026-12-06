#!/bin/bash
# Tests the background logger against a fake Asterisk. Changes nothing outside a temp folder.
#   bash tests/test-poll.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/base/nets" "$T/base/live" "$T/fake"
export NL_BASE=$T/base NL_ASTERISK=$here/fake-asterisk.sh FAKE_DIR=$T/fake NL_ONCE=1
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

echo; [ $fail = 0 ] && echo "All poll tests passed." || { echo "Some poll tests FAILED."; exit 1; }
