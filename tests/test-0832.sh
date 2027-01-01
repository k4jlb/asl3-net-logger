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

# 4. remove: another program's net-logger.service is left alone, our own is stopped and removed
mkdir -p "$T/bin" "$T/root"; printf '#!/bin/sh\necho "$*" >> "%s/sysctl.log"\n' "$T" > "$T/bin/systemctl"; chmod +x "$T/bin/systemctl"
sed "s|=/var/|=$T/root/var/|; s|=/etc/|=$T/root/etc/|; s|=/usr/|=$T/root/usr/|; s|id -u|echo 0|" "$here/../install-net-logger.sh" > "$T/inst.sh"
U=$T/root/etc/systemd/system/net-logger.service; mkdir -p "$(dirname "$U")"
grep -q "^UNIT=$T/root/" "$T/inst.sh" || { echo "FAIL could not point the installer at the temp folder"; exit 1; }
echo '[Service]' > "$U"; : > "$T/sysctl.log"
PATH="$T/bin:$PATH" bash "$T/inst.sh" --uninstall --yes > "$T/out" 2>&1
[ -f "$U" ] && [ ! -s "$T/sysctl.log" ] && grep -q 'left alone' "$T/out" && ok "remove: another program's service is not touched" || bad "remove: another program's service ($(cat "$T/sysctl.log"))"
printf '# net-logger-installer-v1\n[Service]\n' > "$U"
PATH="$T/bin:$PATH" bash "$T/inst.sh" --uninstall --yes > "$T/out" 2>&1
[ ! -f "$U" ] && grep -q 'disable --now net-logger.service' "$T/sysctl.log" && ok "remove: our own service is stopped and removed" || bad "remove: our own service"

[ $fail = 0 ] && echo "All 0.8.32 tests passed." || { echo "Some 0.8.32 tests FAILED."; exit 1; }
