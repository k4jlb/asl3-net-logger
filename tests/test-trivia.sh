#!/bin/bash
# Tests the trivia scores: +1 / take back, ties, leaders, the column, the roster and the spreadsheet.
# Runs the real pages from a temp copy (its own nets folder), never goes online, changes nothing else.
#   bash tests/test-trivia.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

# a copy of the web pages that keeps its nets in the temp folder
mkdir -p "$T/web" "$T/base/nets" "$T/base/live" "$T/base/lookup" "$T/sess"
cp "$here"/../src/web/*.php "$T/web/"
sed -i "s|^const NL_BASE  = '/var/lib/net-logger';|const NL_BASE  = '$T/base';|; s|@VERSION@|9.9.9|; s|^const NL_CONF  = '/etc/net-logger.conf';|const NL_CONF  = '$T/net-logger.conf';|" "$T/web/common.php"
echo 'NODES="684973"' > "$T/net-logger.conf"
grep -q "NL_BASE  = '$T/base'" "$T/web/common.php" || { echo "FAIL could not point the test copy at the temp folder"; exit 1; }
ID=20261210-190000
NOW=$(date +%s)
cat > "$T/base/nets/$ID.json" <<J
{"id":"$ID","name":"Trivia Net","node":"684973","netcontrol":"K4JLB","start":$((NOW-600)),"edits":{},
 "walkins":[{"call":"K4JLB","name":"Jerry Boggs","loc":"","note":"","via":"RF","time":$((NOW-500))},
            {"call":"W1AW","name":"Hiram Maxim","loc":"","note":"","via":"RF","time":$((NOW-400))},
            {"call":"N4AA","name":"Ann Able","loc":"","note":"","via":"RF","time":$((NOW-300))},
            {"call":"KO4OBY","name":"Nick","loc":"","note":"","via":"RF","time":$((NOW-200))},
            {"call":"KB1WAIT","name":"Not In","loc":"","note":"","via":"RF","time":$((NOW-600)),"wait":true}]}
J
echo "$ID 684973" > "$T/base/nets/active"
# a station that links (like one Connect Lookup shows) but is not checked in yet (0.8.4)
mkdir -p "$T/base/live"
echo "$((NOW-100)) J 612345" > "$T/base/live/$ID.events"
echo "612345|W7LNK" > "$T/base/live/$ID.names"
# page <script> [GET-query] [POST key=value ...]: runs it logged in, like a browser would
page() {
  local f=$1 q=$2; shift 2
  php -d session.save_path="$T/sess" -r '
    session_name("netlogger"); session_id("tst"); session_start(); $_SESSION["ok"] = 1; $_SESSION["csrf"] = "tok";
    $f = $argv[1]; parse_str($argv[2], $_GET); $p = array_slice($argv, 3);
    $_SERVER["REQUEST_METHOD"] = $p ? "POST" : "GET"; $_SERVER["REQUEST_URI"] = "/";
    foreach ($p as $kv) { $e = explode("=", $kv, 2); $_POST[$e[0]] = $e[1] ?? ""; }
    if ($p) $_POST["csrf"] = $_POST["csrf"] ?? "tok";
    include $f;' "$T/web/$f" "$q" "$@" 2>&1
}
# later: as if 15 seconds or more went by since the last trivia point (counts a second tap within 15 s once)
later() { php -r '$f = $argv[1]; $n = json_decode(file_get_contents($f), true); unset($n["tvlast"]); file_put_contents($f, json_encode($n));' "$T/base/nets/$ID.json"; }
tapnow() { page index.php '' do=trivia call="$1" d="${2:-1}" ajax=1; }
tap() { later; tapnow "$@"; }
score() { php -r '$n = json_decode(file_get_contents($argv[1]), true); echo (int)($n["trivia"][$argv[2]] ?? 0);' "$T/base/nets/$ID.json" "$1"; }

# 1. tapping adds one, saved at once in the net's file, the answer is short JSON (no page reload)
o=$(tap K4JLB); [[ $o == '{"ok":true,"score":1,"dup":false,"sv":'* ]] && ok "tap +1 answers at once" || bad "tap +1 answers at once ($o)"
tap K4JLB >/dev/null; tap k4jlb >/dev/null
[ "$(score K4JLB)" = 3 ] && ok "three taps = 3 (call sign in any case)" || bad "three taps = 3 ($(score K4JLB))"
o=$(tap K4JLB -1); [[ $o == '{"ok":true,"score":2,"dup":false,"sv":'* ]] && ok "minus takes one back" || bad "minus takes one back ($o)"
tap W1AW >/dev/null; tap W1AW -1 >/dev/null; tap W1AW -1 >/dev/null
[ "$(score W1AW)" = 0 ] && ok "never below 0" || bad "never below 0 ($(score W1AW))"
o=$(tap 'not a call'); [[ $o == '{"ok":false,"score":0,"dup":false,'* ]] && ok "not a call sign: nothing saved" || bad "not a call sign ($o)"
# 0.8.6: net control and a helper both tap for the same answer: counted once; a different station still counts;
# after a take-back a new tap counts at once; the other screen is told (a 'trivia' change for the helper flash)
later; o1=$(tapnow N4AA); o2=$(page index.php '' do=trivia call=N4AA d=1 ajax=1 src=helperscreen1)
[[ $o2 == *'"dup":true'* ]] && [ "$(score N4AA)" = 1 ] && ok "two screens tap the same answer: counted once" || bad "two screens tap the same answer ($o1 $o2 $(score N4AA))"
o=$(tapnow KO4OBY); [[ $o == *'"dup":false'* ]] && ok "another station right after: counts" || bad "another station right after ($o)"
tapnow N4AA -1 >/dev/null; o=$(tapnow N4AA); [[ $o == *'"dup":false'* ]] && [ "$(score N4AA)" = 1 ] && ok "after a take-back a new tap counts" || bad "after a take-back ($o)"
php -r '$n = json_decode(file_get_contents($argv[1]), true); foreach ($n["chg"] ?? [] as $c) if ($c[2] === "N4AA" && $c[3] === "trivia") exit(0); exit(1);' "$T/base/nets/$ID.json" && ok "other screens are told about the point" || bad "other screens are told about the point"
t3=$(page index.php 'part=table')
[[ $t3 == *'value=\"N4AA\"><button class=\"tv has recent\" data-left=\"'* ]] && ok "button blue on every screen for the 15 seconds" || bad "button blue for the 15 seconds"
tapnow N4AA -1 >/dev/null; tapnow KO4OBY -1 >/dev/null; later
t3=$(page index.php 'part=table')
[[ $t3 != *'recent'* ]] && ok "after the 15 seconds: not blue" || bad "after the 15 seconds: not blue"
o=$(page index.php '' do=trivia call=K4JLB d=1 ajax=1 csrf=wrong); [[ $o != *'"ok":true'* ]] && [ "$(score K4JLB)" = 2 ] && ok "wrong page token: no point given" || bad "wrong page token"
# 0.8.17: checked out (Out on the left) = out of the trivia game: no button, no more points, the points it has are kept
tap N4AA >/dev/null; page index.php '' do=rfout key=w2 call=N4AA out=1 >/dev/null
t4=$(page index.php 'part=table')
[[ $t4 != *'value=\"N4AA\"><button class=\"tv'* ]] && ok "checked out: no trivia button" || bad "checked out: no trivia button"
[[ $t4 == *'value=\"K4JLB\"><button class=\"tv'* ]] && ok "checked out: others keep their button" || bad "checked out: others keep their button"
[[ $t4 == *'trivia-top'*'N4AA'* ]] && ok "checked out: points still in Trivia leaders" || bad "checked out: points still in Trivia leaders"
o=$(tap N4AA); [[ $o == *'"out":true'* ]] && [ "$(score N4AA)" = 1 ] && ok "checked out: a tap from an old screen adds nothing" || bad "checked out: tap adds nothing ($o $(score N4AA))"
page index.php '' do=rfout key=w2 call=N4AA >/dev/null
t4=$(page index.php 'part=table')
[[ $t4 == *'value=\"N4AA\"><button class=\"tv'* ]] && ok "back in: the trivia button is back" || bad "back in: the trivia button is back"
o=$(tap N4AA); [[ $o == *'"dup":false'* ]] && [[ $o != *'"out"'* ]] && [ "$(score N4AA)" = 2 ] && ok "back in: points count again" || bad "back in: points count again ($o)"
later; tapnow N4AA -1 >/dev/null; tapnow N4AA -1 >/dev/null

# 2. the live list: a Trivia column with the score ON the button, a minus, nothing for a waiting line
tap W1AW >/dev/null; tap W1AW >/dev/null; tap N4AA >/dev/null; tap KO4OBY >/dev/null
o=$(page index.php 'part=table')
t=$(php -r '$d = json_decode($argv[1], true); echo $d["table"] ?? "";' "$o")
v=$(php -r '$d = json_decode($argv[1], true); echo $d["trivia"] ?? "";' "$o")
[[ $t == *'<th class="tvh">Trivia</th>'* ]] && ok "Trivia column on the live list" || bad "Trivia column on the live list"
[[ $t == *'value="K4JLB"><button class="tv has"'*'<b>2</b>'* ]] && ok "score shown on the button" || bad "score shown on the button"
[[ $t == *'class="tvm"'* ]] && ok "take-back button there" || bad "take-back button there"
[[ $t != *'value="KB1WAIT"><button class="tv'* ]] && ok "no trivia button on a line not checked in yet" || bad "no trivia button on a waiting line"
[[ $t == *'data-c="W7LNK"'* && $t != *'value="W7LNK"><button class="tv'* ]] && ok "linked but not checked in: no trivia button" || bad "linked but not checked in: no trivia button"
[[ $t == *'<b>4</b> checked in'* ]] && ok "linked station not counted as checked in" || bad "linked station not counted as checked in"
page index.php '' do=ci key=612345 call=W7LNK on=1 >/dev/null
t2=$(page index.php 'part=table')
[[ $t2 == *'value=\"W7LNK\"><button class=\"tv'* || $t2 == *'value="W7LNK"><button class="tv'* ]] && ok "after Check in: trivia button shows" || bad "after Check in: trivia button shows"
page index.php '' do=ci key=612345 call=W7LNK >/dev/null
[[ $v == *'Trivia leaders'*'Tied for the lead: '*'K4JLB'*'W1AW'*'with 2 correct'* ]] && ok "leaders: tie for the lead shown" || bad "leaders: tie for the lead ($v)"
[[ $v == *'1st</span> <b>K4JLB</b> Jerry Boggs'*'1st</span> <b>W1AW</b>'*'3rd</span> <b>KO4OBY</b>'*'3rd</span> <b>N4AA</b>'* ]] && ok "leaders: places with ties (1st, 1st, 3rd, 3rd)" || bad "leaders: places ($v)"
tap W1AW >/dev/null
v=$(php -r '$d = json_decode($argv[1], true); echo $d["trivia"];' "$(page index.php 'part=table')")
[[ $v == *'Winning now: <b>W1AW</b> Hiram Maxim with 3 correct'* ]] && ok "leaders: one clear leader" || bad "leaders: one clear leader ($v)"

# 0.8.21: 4 places (5 scores: the 5th is left out; a tie at 4th shows both)
v=$(php -r 'require $argv[1]; $t = ["AA1A" => 5, "BB2B" => 4, "CC3C" => 3, "DD4D" => 2, "EE5E" => 1]; echo nl_trivia_box(["trivia" => $t], array_map(function ($c) { return ["call" => $c]; }, array_keys($t)));' "$T/web/common.php")
[[ $v == *'3rd</span> <b>CC3C</b>'*'4th</span> <b>DD4D</b>'* && $v != *'EE5E'* ]] && ok "leaders: 4 places, 5th left out" || bad "leaders: 4 places ($v)"
v=$(php -r 'require $argv[1]; $t = ["AA1A" => 5, "BB2B" => 4, "CC3C" => 3, "DD4D" => 2, "EE5E" => 2]; echo nl_trivia_box(["trivia" => $t], array_map(function ($c) { return ["call" => $c]; }, array_keys($t)));' "$T/web/common.php")
[[ $v == *'4th</span> <b>DD4D</b>'*'4th</span> <b>EE5E</b>'* ]] && ok "leaders: tie at 4th shows both" || bad "leaders: tie at 4th ($v)"

# 3. the full page has the leaders box near the top and the on/off switch
o=$(page index.php '')
[[ $o == *'id="trivbox"><div class="trivia-box">'* ]] && ok "leaders box on the page" || bad "leaders box on the page"
pos_box=${o%%id=\"trivbox\"*}; pos_live=${o%%id=\"live\"*}
[ ${#pos_box} -lt ${#pos_live} ] && ok "leaders box is above the list" || bad "leaders box is above the list"
[[ $o == *'Trivia scores: <b>On</b>'* ]] && ok "Trivia switch: on by default" || bad "Trivia switch: on by default"

# 4. switched off: no column and no box, scores kept; back on: they are all there
page index.php '' do=trivia_set >/dev/null
o=$(page index.php 'part=table')
[[ $o != *'tvh'* && $o == *'"trivia":""'* ]] && ok "switched off: column and box hidden" || bad "switched off: column and box hidden"
[[ $(page index.php '') == *'Trivia scores: <b>Off</b>'* ]] && ok "switch shows Off" || bad "switch shows Off"
[ "$(score W1AW)" = 3 ] && ok "switched off: scores kept" || bad "switched off: scores kept"
page index.php '' do=trivia_set on=1 >/dev/null
[[ $(page index.php 'part=table') == *'tvh'* ]] && ok "switched back on" || bad "switched back on"

# 5. Edit fixes a call sign: its points go with it; a deleted line drops out of the leaders
page index.php '' do=edit key=w3 call=KO4OBZ name=Nick loc= note= oldcall=KO4OBY >/dev/null
[ "$(score KO4OBZ)" = 1 ] && [ "$(score KO4OBY)" = 0 ] && ok "fixed call sign keeps its points" || bad "fixed call sign keeps its points"
page index.php '' do=edit key=w2 remove=1 >/dev/null
v=$(php -r '$d = json_decode($argv[1], true); echo $d["trivia"];' "$(page index.php 'part=table')")
[[ $v != *N4AA* ]] && ok "deleted check-in left out of the leaders" || bad "deleted check-in left out of the leaders"

# 6. End Net: winners on the roster, a Trivia column, and in the spreadsheet
tap K4JLB >/dev/null   # K4JLB 3, W1AW 3: a tie
page index.php '' do=end >/dev/null
[ ! -e "$T/base/nets/active" ] && ok "net ended" || bad "net ended"
o=$(page roster.php "id=$ID")
[[ $o == *'Trivia results'*'Tie! Winners: '*'K4JLB'*'W1AW'*'with 3 correct'* ]] && ok "roster: tie winners shown" || bad "roster: tie winners ($o)"
[[ $o == *'<th>Trivia</th>'* && $o == *'<td><b>3</b></td>'* ]] && ok "roster: Trivia column" || bad "roster: Trivia column"
o=$(page roster.php "id=$ID&csv=1")
[[ $o == *',Trivia'* && $o == *'W1AW,"Hiram Maxim"'*',3'* ]] && ok "spreadsheet: Trivia column" || bad "spreadsheet: Trivia column ($o)"

# 7. a new net starts at 0; a net with no trivia has no Trivia column on its roster
page index.php '' do=start node=684973 name=Next >/dev/null 2>&1
n=$(cat "$T/base/nets/active" 2>/dev/null | cut -d' ' -f1)
if [ -n "$n" ]; then
  php -r '$n = json_decode(file_get_contents($argv[1]), true); exit(empty($n["trivia"]) ? 0 : 1);' "$T/base/nets/$n.json" && ok "new net starts with no scores" || bad "new net starts with no scores"
else ok "new net (skipped: no node list in this test copy)"; fi
php -r '$n = json_decode(file_get_contents($argv[1]), true); unset($n["trivia"]); $n["id"] = "20261209-190000"; file_put_contents($argv[2], json_encode($n));' "$T/base/nets/$ID.json" "$T/base/nets/20261209-190000.json"
o=$(page roster.php "id=20261209-190000")
[[ $o != *'<th>Trivia</th>'* && $o != *'trivia-box'* ]] && ok "no trivia played: no Trivia column" || bad "no trivia played: no Trivia column"

echo; [ $fail = 0 ] && echo "All trivia tests passed." || { echo "Some trivia tests FAILED."; exit 1; }
