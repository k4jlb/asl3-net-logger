#!/bin/bash
# Tests 0.8.32: My regulars saved from a page opened a while ago keeps what was added meanwhile, two people marking
# stations on a finished roster, no change without the lock, and removing only our own service.
# Runs the real pages and the real installer's remove step on a temp copy. Never goes online.
#   bash tests/test-0832.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
mkdir -p "$T/web" "$T/base/nets" "$T/base/live" "$T/base/lookup" "$T/sess"
cp "$here"/../src/web/*.php "$T/web/"
sed -i "s|^const NL_BASE  = '/var/lib/net-logger';|const NL_BASE  = '$T/base';|; s|^const NL_CONF  = '/etc/net-logger.conf';|const NL_CONF  = '$T/net-logger.conf';|" "$T/web/common.php"
grep -q "NL_BASE  = '$T/base'" "$T/web/common.php" || { echo "FAIL could not point the test copy at the temp folder"; exit 1; }
printf 'NODES="684973"\nLOOKUP="off"\n' > "$T/net-logger.conf"
ID=20270101-190000; NOW=$(date +%s); N=$T/base/nets; R=$N/regulars.txt
# req <session> <page> <query> [name=value ...]: POST when values are given
req() {
  php -d session.save_path="$T/sess" -r '
    session_name("netlogger"); session_id($argv[1]); session_start(); $_SESSION["ok"] = 1; $_SESSION["csrf"] = "tok";
    $f = $argv[2]; parse_str($argv[3], $_GET); $p = array_slice($argv, 4);
    $_SERVER["REQUEST_METHOD"] = $p ? "POST" : "GET"; $_SERVER["REQUEST_URI"] = "/";
    foreach ($p as $kv) { $e = explode("=", $kv, 2); $_POST[$e[0]] = $e[1] ?? ""; }
    if ($p) $_POST["csrf"] = "tok";
    include $f;' "$1" "$T/web/$2" "${@:3}" 2>&1
}
A=aaaaaaaa11; B=bbbbbbbb22
list() { grep -v '^#' "$R" | tr '\n' ';'; }
was() { php -r 'preg_match("/name=\"was\" value=\"([^\"]*)\"/", stream_get_contents(STDIN), $m); echo html_entity_decode($m[1] ?? "MISSING", ENT_QUOTES);'; }

# 1. My regulars: B opens the page, A ends the net (adds W1NEW), B changes some lines and saves the old page
printf 'K4JLB Jerry\nW4OLD Sam\nW4KEEP Ann\nK4ABC Mary-Jane\n' > "$R"; sed -i 's/W4KEEP/W4KP/' "$R"
W=$(req $B regulars.php '' | was)
[[ $W == *'K4ABC Mary-Jane'* ]] && ok "the page carries the list it showed" || bad "the page carries the list ($W)"
echo "{\"id\":\"$ID\",\"name\":\"T\",\"node\":\"684973\",\"start\":$((NOW-900)),\"edits\":{},\"walkins\":[{\"call\":\"W1NEW\",\"name\":\"New One\",\"via\":\"RF\",\"time\":$((NOW-800))}]}" > "$N/$ID.json"
echo "$ID 684973" > "$N/active"
req $A index.php '' do=end >/dev/null
[[ $(list) == *'W1NEW New One;'* ]] && ok "End Net adds the RF check-in" || bad "End Net adds the RF check-in ($(list))"
req $B regulars.php '' "was=$W" $'list=K4JLB Jerry B\r\nW4KP Ann\r\nK4ABC Mary-Jane\r\nN4ADD Joe' >/dev/null
[ "$(list)" = 'K4ABC Mary-Jane;K4JLB Jerry B;N4ADD Joe;W1NEW New One;W4KP Ann;' ] && ok "old page saved: its changes are in, W1NEW stays, W4OLD is off" || bad "old page saved ($(list))"
W=$(req $B regulars.php '' | was)
grep -v W4KP "$R" > "$T/r" && cp "$T/r" "$R"   # Edit, Delete on the other screen
req $B regulars.php '' "was=$W" "list=$W" >/dev/null
[[ $(list) != *W4KP* ]] && ok "deleted on the other screen: an old page does not bring it back" || bad "old page brings it back ($(list))"
req $B regulars.php '' "was=$(req $B regulars.php '' | was)" $'list=W1NEW\nW1NEW Bob' >/dev/null
[ "$(list)" = 'W1NEW Bob;' ] && ok "lines taken off on the page go away" || bad "lines taken off ($(list))"

# 2. finished roster: two people mark different stations at the same moment, 15 rounds
lost=0
for i in $(seq 15); do
  echo "{\"id\":\"$ID\",\"name\":\"T\",\"node\":\"684973\",\"start\":$((NOW-900)),\"end\":$((NOW-60)),\"edits\":{},\"walkins\":[]}" > "$N/$ID.json"
  req $A roster.php id=$ID do=ci key=3001 on=1 >/dev/null & p=$!
  req $B roster.php id=$ID do=ci key=3002 on=1 >/dev/null & wait $p $!
  [ "$(php -r 'echo count(json_decode(file_get_contents($argv[1]), true)["edits"]);' "$N/$ID.json")" = 2 ] || lost=$((lost+1))
done
[ $lost = 0 ] && ok "roster: both marks are kept every time" || bad "roster: a mark was lost in $lost of 15 rounds"

# 2b. the net is deleted on another screen while a mark waits for the lock: it does not come back
sleep 0.1; ( flock 9; sleep 1; rm -f "$N/$ID.json" ) 9>> "$N/.lock" & p=$!
sleep 0.3; o=$(req $A roster.php id=$ID do=ci key=3001 on=1); wait $p
[ ! -e "$N/$ID.json" ] && [[ $o == *'was deleted on another screen'* ]] && ok "roster: a deleted net does not come back" || bad "roster: a deleted net came back"

# 2c. My regulars or the settings cannot be written whole: the old file stays, no leftovers, and End Net says so
printf 'K4JLB Jerry\n' > "$R"; echo '{"sort":"time"}' > "$N/settings.json"
o=$(bash -c 'trap "" XFSZ; ulimit -f 1; php -r "$1" "$2"' _ 'include $argv[1]; $l = []; for ($i = 0; $i < 400; $i++) $l["K" . ($i % 10) . "A" . chr(65 + intdiv($i, 26) % 26) . chr(65 + $i % 26)] = "A long name here";
  echo (int)nl_save_my_regulars($l), (int)nl_save_setting("netname", str_repeat("x", 9000));' "$T/web/common.php" 2>/dev/null)
[ "$o" = 00 ] && [ "$(list)" = 'K4JLB Jerry;' ] && [ "$(cat "$N/settings.json")" = '{"sort":"time"}' ] && ! ls "$N" | grep -q tmp && ok "a file that cannot be written whole never replaces the good one" || bad "half-written file ($o, $(list), $(ls "$N" | tr '\n' ' '))"
echo "{\"id\":\"$ID\",\"name\":\"T\",\"node\":\"684973\",\"start\":$((NOW-900)),\"edits\":{},\"walkins\":[{\"call\":\"W1NEW\",\"name\":\"New One\",\"via\":\"RF\",\"time\":$((NOW-800))}]}" > "$N/$ID.json"
[[ $(req $A roster.php "id=$ID&regs=0") == *'My regulars could not be updated'* && $(req $A roster.php id=$ID) != *'could not be updated'* ]] && ok "End Net: the roster says when My regulars was not updated" || bad "End Net: My regulars warning"

# 3. the lock cannot be had (a folder is in its place): nothing is changed anywhere, and it says so
rm -f "$N/.lock"; mkdir "$N/.lock"; echo "$ID 684973" > "$N/active"
echo "{\"id\":\"20261201-190000\",\"name\":\"Old\",\"node\":\"684973\",\"start\":$((NOW-90000)),\"end\":$((NOW-86400)),\"edits\":{},\"walkins\":[{\"call\":\"W4OLD\",\"name\":\"Sam\",\"via\":\"RF\",\"time\":$((NOW-89000))}]}" > "$N/20261201-190000.json"
b=$(cat "$N"/*.json "$R" | md5sum)
j=$(req $A index.php '' do=walkin via=RF call=W1AW ajax=1 op=abcdefgh1)
[ "$j" = '{"ok":false,"why":"lock"}' ] && ok "no lock: a tap is refused" || bad "no lock: a tap is refused ($j)"
[[ $(req $A index.php '' do=walkin via=RF call=W1AW) == *'Nothing was changed: the node could not lock'* ]] && ok "no lock: the main page says so" || bad "no lock: the main page says so"
[[ $(req $A roster.php id=$ID do=ci key=3003 on=1) == *'Nothing was changed: the node could not lock'* ]] && ok "no lock: the roster says so" || bad "no lock: the roster says so"
o=$(req $A regulars.php '' 'was=W1NEW Bob' 'list=W1TYPED X')
[[ $o == *'Nothing was changed: the node could not lock'* && $o == *'>W1TYPED X</textarea>'* ]] && ok "no lock: My regulars says so and keeps the typing" || bad "no lock: My regulars"
[ "$b" = "$(cat "$N"/*.json "$R" | md5sum)" ] && ok "no lock: no file was changed" || bad "no lock: a file was changed"
rmdir "$N/.lock"; req $A index.php '' >/dev/null
grep -q '"summary"' "$N/20261201-190000.json" && ok "an old net without a summary still gets one when the lock is free" || bad "old net gets its summary"

# 3a. portable and special call signs: whatever a check-in takes is known by the same call sign everywhere
o=$(php -r 'include $argv[1]; foreach (array_slice($argv, 2) as $c) echo nl_real_call($c) ? nl_callsign(nl_fix_call($c)) : "-", " "; print_r(array_keys(nl_parse_regulars("VP9/K4JLB Jerry")));' "$T/web/common.php" VP9/K4JLB K4JLB/M VP9/K4JLB/P VP9/K04YOB VI2025AB GB75RS 2E0ABC K4JLB/VP9 'KO4 YOB' K4JLB-L JLB VP9)
[[ $o == 'K4JLB K4JLB K4JLB KO4YOB VI2025AB GB75RS 2E0ABC K4JLB KO4YOB K4JLB - - '*'=> K4JLB'* ]] && ok "VP9/K4JLB, VI2025AB and the others are known by their call sign" || bad "call signs ($o)"
eval "$(sed -n '/^callsign() {/,/^}/p; /^callsign_part() {/,/^}/p' "$here/../src/net-logger-poll.sh")"
o=""; for c in VP9/K4JLB K4JLB/M K4JLB-L 'KN4TRV HUB' k4jlb JLB; do o+="$(callsign "$c") "; done
[ "$o" = 'K4JLB K4JLB K4JLB KN4TRV K4JLB  ' ] && ok "the logger reads them the same way" || bad "the logger reads them ($o)"
echo "$ID 684973" > "$N/active"; printf 'K4JLB Jerry\n' > "$R"
echo "{\"id\":\"$ID\",\"name\":\"T\",\"node\":\"684973\",\"start\":$((NOW-900)),\"edits\":{},\"walkins\":[]}" > "$N/$ID.json"
for c in VP9/K4JLB K4JLB k4jlb/m; do req $A index.php '' do=walkin via=RF "call=$c" >/dev/null; done
req $A index.php '' do=trivia call=K4JLB >/dev/null
o=$(php -r '$n = json_decode(file_get_contents($argv[1]), true); echo count($n["walkins"]), " ", json_encode($n["trivia"] ?? null);' "$N/$ID.json")
[ "$o" = '1 {"K4JLB":1}' ] && ok "VP9/K4JLB, then K4JLB: one line, and trivia counts" || bad "VP9/K4JLB one line ($o)"

# 3aa. Edit with Add to My regulars, or Delete, when the net cannot be saved (its file is too big for the room left): My regulars stays too
php -r '$n = json_decode(file_get_contents($argv[1]), true); $n["walkins"][0]["call"] = "W1NEW"; for ($i = 0; $i < 60; $i++) $n["edits"]["5000$i"] = ["note" => str_repeat("x", 50)]; file_put_contents($argv[1], json_encode($n));' "$N/$ID.json"
small() { bash -c 'trap "" XFSZ; ulimit -f 1; "$@"' _ php -d session.save_path="$T/sess" -r 'session_name("netlogger"); session_id("dddddddd44"); session_start(); $_SESSION["ok"] = 1; $_SESSION["csrf"] = "tok"; $f = $argv[1]; foreach (array_slice($argv, 2) as $kv) { $e = explode("=", $kv, 2); $_POST[$e[0]] = $e[1] ?? ""; } $_POST["csrf"] = "tok"; $_SERVER["REQUEST_METHOD"] = "POST"; include $f;' "$T/web/index.php" "$@" 2>/dev/null; }
printf 'K4JLB Jerry\n' > "$R"; j=$(small do=edit key=w0 oldcall=W1NEW call=W1NEW name=Bob addreg=1 ajax=1 op=abcdefgh5)
[[ $j == *'"why":"save"'* && $(list) == 'K4JLB Jerry;' ]] && ok "the net cannot be saved: nothing is added to My regulars" || bad "added to My regulars anyway ($j, $(list))"
printf 'W1NEW Bob\n' > "$R"; j=$(small do=edit key=w0 oldcall=W1NEW call=W1NEW remove=1 ajax=1 op=abcdefgh6)
[[ $j == *'"why":"save"'* && $(list) == 'W1NEW Bob;' ]] && ok "the net cannot be saved: nothing is taken off My regulars" || bad "taken off anyway ($j, $(list))"
j=$(req $A index.php '' do=edit key=w0 oldcall=W1NEW call=W1NEW name=Rob addreg=1 ajax=1 op=abcdefgh7)
[[ $j == *'"reg":"W1NEW"'* && $(list) == 'W1NEW Rob;' ]] && ok "the net is saved: My regulars too, and the page is told" || bad "add to My regulars ($j, $(list))"

# 3ab. roster: checked out in the net, moved to Also linked, then checked in again: the old check-out is gone
echo "{\"id\":\"$ID\",\"name\":\"T\",\"node\":\"684973\",\"start\":$((NOW-900)),\"end\":$((NOW-60)),\"edits\":{\"3001\":{\"call\":\"W1X\",\"ci\":true,\"co\":$((NOW-500))}},\"walkins\":[]}" > "$N/$ID.json"; rm "$N/active"
req $A roster.php id=$ID do=ci key=3001 >/dev/null; req $A roster.php id=$ID do=ci key=3001 on=1 >/dev/null
o=$(php -r 'echo json_encode(json_decode(file_get_contents($argv[1]), true)["edits"]);' "$N/$ID.json")
[ "$o" = '{"3001":{"call":"W1X","ci":true}}' ] && ok "roster: Check in again clears the old check-out" || bad "roster: old check-out ($o)"

# 3b. the disk is full while the net runs (no file can grow): every kind of change is refused, says so, and keeps the files whole
full() { bash -c 'trap "" XFSZ; ulimit -f 0; "${@}"' _ php -r '
    session_set_save_handler(new class implements SessionHandlerInterface { function open($a,$b):bool{return true;} function close():bool{return true;} function read($i):string|false{return "";} function write($i,$d):bool{return true;} function destroy($i):bool{return true;} function gc($m):int|false{return 0;} }, true);
    session_name("netlogger"); session_id("cccccccc33"); session_start(); $_SESSION["ok"] = 1; $_SESSION["csrf"] = "tok";
    $f = $argv[1]; parse_str($argv[2], $_GET); foreach (array_slice($argv, 3) as $kv) { $e = explode("=", $kv, 2); $_POST[$e[0]] = $e[1] ?? ""; }
    $_POST["csrf"] = "tok"; $_SERVER["REQUEST_METHOD"] = "POST"; $_SERVER["REQUEST_URI"] = "/"; include $f;' "$T/web/$1" "${@:2}" 2>&1 | cat; }
all() { (cd "$N" && ls -A | grep -v lock; cat *.json regulars.txt; [ ! -f active ] || cat active) | md5sum; }
echo "$ID 684973" > "$N/active"; printf 'K4JLB Jerry\n' > "$R"; echo '{"sort":"time"}' > "$N/settings.json"
echo "{\"id\":\"$ID\",\"name\":\"T\",\"node\":\"684973\",\"start\":$((NOW-900)),\"edits\":{},\"walkins\":[{\"call\":\"W1NEW\",\"name\":\"New One\",\"via\":\"RF\",\"time\":$((NOW-800))}]}" > "$N/$ID.json"
b=$(all); r=""
[[ $(full index.php '' do=walkin via=RF call=W1AW ajax=1 op=abcdefgh2) == '{"ok":false,"why":"save"'* ]] || r+=" add"
[[ $(full index.php '' do=trivia call=W1NEW ajax=1 op=abcdefgh3) == *'"ok":false,"why":"save"'* ]] || r+=" trivia"
for d in 'do=sort by=name' 'do=sync_set' 'do=trivia_set' 'do=merge'; do [[ $(full index.php '' $d) == *'could not be saved, so nothing was changed'* ]] || r+=" ${d// /_}"; done
[[ $(full index.php '' do=end) == *'could not be saved, so it is still running'* ]] || r+=" end"
[[ $(full roster.php id=$ID do=ci key=3001 on=1) == *'could not be saved, so nothing was changed'* ]] || r+=" roster"
[[ $(full regulars.php '' 'was=K4JLB Jerry' $'list=K4JLB Jerry\nW1X A') == *'Could not save the list'* ]] || r+=" regulars"
[ -z "$r" ] && ok "disk full: every change is refused and says so" || bad "disk full, not refused or not said:$r"
[ "$b" = "$(all)" ] && ok "disk full: every file is as it was, no leftovers" || bad "disk full: files changed ($(ls -A "$N" | tr '\n' ' '))"
rm "$N/active"; b=$(all); o=$(full index.php '' do=start node=684973 name=X)
[[ $o == *'Could not start the net'* && $b == "$(all)" ]] && ok "disk full: a net that cannot start leaves nothing behind" || bad "disk full: start"

# 3c. My regulars cannot be changed when a line is added to it or deleted from the list: the page is told
echo "$ID 684973" > "$N/active"; rm "$R"; mkdir "$R"; touch "$R/x"
[[ $(req $A index.php '' do=edit key=w0 oldcall=W1NEW call=W1NEW name=Bob addreg=1 ajax=1 op=abcdefgh4) == *'"noregs":true'* ]] && ok "Add to My regulars that fails is said" || bad "Add to My regulars that fails"
rm -r "$R"

# 3d. the background logger: disk full when a station links or leaves: written down later, never lost, no half lines
L=$T/logger; mkdir -p "$L/nets" "$L/live" "$L/lookup"; echo '20270101-200000 684973' > "$L/nets/active"; echo '{}' > "$L/nets/20270101-200000.json"
cat > "$T/ast" <<X
#!/bin/bash
case "\$2" in "rpt nodes"*) echo "CONNECTED NODES"; cat "$T/linked" ;; *) exit 1 ;; esac
X
chmod +x "$T/ast"; EV=$L/live/20270101-200000.events
poll() { bash -c 'trap "" XFSZ; ulimit -f $1; shift; "$@"' _ "$1" env NL_BASE="$L" NL_ASTERISK="$T/ast" NL_ONCE=1 NL_CURL=/none NL_CONF=/none NL_NAMEFILES= NL_NODELISTS= bash "$here/../src/net-logger-poll.sh" 2>/dev/null; }
echo T50001 > "$T/linked"; poll 0; [ ! -s "$EV" ] && ok "logger, disk full at the start: nothing half written" || bad "logger at the start"
poll 100; grep -q 'J 50001' "$EV" && grep -q 'START 684973' "$EV" && ok "logger: room again: start and station are written down" || bad "logger: room again"
n=$(stat -c %s "$EV"); printf '%*s\n' $((1020 - n)) x | tr ' ' '#' >> "$EV"; b=$(md5sum < "$EV")   # 3 letters of room left
echo T50002 > "$T/linked"; poll 1; [ "$b" = "$(md5sum < "$EV")" ] && ok "logger, disk full in the middle: no half line stays" || bad "logger: half line ($(tail -c 60 "$EV"))"
poll 100; grep -q ' J 50002$' "$EV" && grep -q ' L 50001$' "$EV" && ok "logger: room again: who came and who left are both there" || bad "logger: lost a change ($(tail -3 "$EV"))"
# two saves of the net within one second are two changes
eval "$(sed -n '/^want_typed() {/,/^}/p' "$here/../src/net-logger-poll.sh")"; BASE=$L; cur_id=20270101-200000; net_mtime=""; seen=0
typed_calls() { echo K4JLB; }; want() { seen=$((seen+1)); }
touch -d '2027-01-01 10:00:00.1' "$L/nets/$cur_id.json"; want_typed; want_typed; touch -d '2027-01-01 10:00:00.6' "$L/nets/$cur_id.json"; want_typed
[ $seen = 2 ] && ok "logger: two saves in the same second are both looked at" || bad "logger: same second ($seen)"
rm "$L/nets/active"; touch -d '3 hours ago' "$EV"; mv "$L/nets" "$L/gone"; poll 100; [ -s "$EV" ] && ok "logger: the nets cannot be seen: no net's log is thrown away" || bad "logger: log thrown away"
mkdir "$L/nets"; poll 100; [ ! -e "$EV" ] && ok "logger: a deleted net's log is still tidied" || bad "logger: tidy"

# 4. remove: another program's net-logger.service is left alone, our own is stopped and removed
mkdir -p "$T/bin" "$T/root"; printf '#!/bin/sh\necho "$*" >> "%s/sysctl.log"\n' "$T" > "$T/bin/systemctl"; chmod +x "$T/bin/systemctl"
sed "s|=/var/|=$T/root/var/|; s|=/etc/|=$T/root/etc/|; s|=/usr/|=$T/root/usr/|; s|id -u|echo 0|" "$here/../install-net-logger.sh" > "$T/inst.sh"
U=$T/root/etc/systemd/system/net-logger.service; mkdir -p "$(dirname "$U")"
grep -q "^UNIT=$T/root/" "$T/inst.sh" || { echo "FAIL could not point the installer at the temp folder"; exit 1; }
P=$T/root/usr/local/sbin/net-logger-poll; mkdir -p "$(dirname "$P")"; echo '# net-logger-installer-v1' > "$P"
echo '[Service]' > "$U"; : > "$T/sysctl.log"
PATH="$T/bin:$PATH" bash "$T/inst.sh" --uninstall --yes > "$T/out" 2>&1
[ -f "$U" ] && [ ! -s "$T/sysctl.log" ] && [ -f "$P" ] && grep -q 'nothing was removed' "$T/out" && ok "remove: another program's service there: nothing is touched" || bad "remove: another program's service ($(cat "$T/sysctl.log"))"
printf '# net-logger-installer-v1\n[Service]\n' > "$U"
PATH="$T/bin:$PATH" bash "$T/inst.sh" --uninstall --yes > "$T/out" 2>&1
[ ! -f "$U" ] && [ ! -f "$P" ] && grep -q 'disable --now net-logger.service' "$T/sysctl.log" && ok "remove: our own service is stopped and removed" || bad "remove: our own service"

[ $fail = 0 ] && echo "All 0.8.32 tests passed." || { echo "Some 0.8.32 tests FAILED."; exit 1; }
