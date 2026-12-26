#!/bin/bash
# Tests the 0.8.24 fixes: a net is never lost to a badly stored letter, a full disk does not end the net,
# the right Time in for a regular who links, and Add brings a checked-out linked station back in.
# Runs the real pages from a temp copy, never goes online.
#   bash tests/test-0824.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
is() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (got: $2, wanted: $3)"; fail=1; fi; }
mkdir -p "$T/web" "$T/base/nets" "$T/base/live" "$T/base/lookup" "$T/sess"
cp "$here"/../src/web/*.php "$T/web/"
sed -i "s|^const NL_BASE  = '/var/lib/net-logger';|const NL_BASE  = '$T/base';|; s|@VERSION@|9.9.9|; s|^const NL_CONF  = '/etc/net-logger.conf';|const NL_CONF  = '$T/c.conf';|; s|/var/lib/asterisk/astdb.txt|$T/astdb.txt|" "$T/web/common.php"
printf 'NODES="684973"\nLOOKUP="off"\n' > "$T/c.conf"
ID=20261213-190000; S=$(( $(date +%s) - 3600 )); NET=$T/base/nets/$ID.json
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
row() { php -r 'include $argv[1]; $n = nl_load_net($argv[2]); if (!$n) { echo "NO NET"; exit; } foreach (nl_roster($n)["rows"] as $x) if (in_array($argv[3], $x["keys"], true)) { $v = $x[$argv[4]] ?? null; echo $argv[4] === "in" ? ($v - $n["start"]) / 60 : json_encode($v, JSON_UNESCAPED_UNICODE); exit; } echo none;' "$T/web/common.php" "$ID" "$1" "$2"; }
fresh() {
  cat > "$NET" <<J
{"id":"$ID","name":"Fix Net","node":"684973","netcontrol":"K4JLB","start":$S,"edits":{},"walkins":[
 {"call":"K1ECH","name":"Al","loc":"x","note":"","via":"RF","time":$S,"wait":true},
 {"call":"K2RF","name":"Bo","loc":"x","note":"","via":"RF","time":$((S+600))}]}
J
  echo "$ID 684973" > "$T/base/nets/active"
  printf '%s J 3123456\n%s J 3222222\n%s J 2000\n' $((S+1800)) $((S+1920)) $((S+2040)) > "$T/base/live/$ID.events"
  printf '3123456|K1ECH\n3222222|K2RF\n' > "$T/base/live/$ID.names"
  printf '2000|K3HUB|Hub|Montr\351al, QC\n' > "$T/astdb.txt"   # an accented letter in the old one-byte style
}

fresh
is "regular who linked at 30 minutes: in at 30, not at the start" "$(row 3123456 in)" 30
is "on RF at 10 minutes, then linked: still in at 10" "$(row 3222222 in)" 10
is "accented town shows right" "$(row 2000 loc)" '"Montréal, QC"'
page index.php '' do=end > /dev/null
is "End Net with an accented town: the net is saved" "$(row 2000 loc)" '"Montréal, QC"'
is "and the net has ended" "$([ -e "$T/base/nets/active" ] && echo running || echo ended)" ended

fresh
page index.php '' do=walkin via=RF call=K9ZZ "note=$(printf 'a%.0s' $(seq 59))’b" > /dev/null
is "a note cut after 60 letters keeps the net and the whole curly mark" "$(row w2 note | tail -c 4)" '’"'
is "half a letter at the end of a long text is dropped" "$(php -r 'include $argv[1]; echo strlen(nl_utf8(str_repeat("a", 59) . "\xE2"));' "$T/web/common.php")" 59
is "bad letters straight into a save: still a readable net" "$(php -r 'include $argv[1]; $n = nl_load_net($argv[2]); $n["name"] = "x\xE9"; nl_save_net($n); echo is_array(nl_load_net($argv[2])) ? "yes" : "no";' "$T/web/common.php" "$ID")" yes

# a save that fails (nowhere to write, like a full disk) leaves the net running and whole
fresh; before=$(md5sum < "$NET")
cp "$T/web/common.php" "$T/common.keep"
sed -i "s|\$tmp = \$f . '.tmp' . getmypid();|\$tmp = NL_NETS . '/no-such-folder/x';|" "$T/web/common.php"
out=$(page index.php '' do=end)
cp "$T/common.keep" "$T/web/common.php"
is "disk full at End Net: says so" "$(grep -c 'could not be saved, so it is still running' <<< "$out")" 1
is "disk full at End Net: still running, file untouched" "$([ -e "$T/base/nets/active" ] && md5sum < "$NET")" "$before"

for w in "3123456 w0,3123456 K1ECH regular" "2000 2000 K3HUB station"; do
  read -r k keys call what <<< "$w"; fresh
  page index.php '' do=ci key=$keys on=1 call=$call > /dev/null
  page index.php '' do=rfout key=$keys out=1 call=$call > /dev/null
  is "linked $what checked out" "$(row $k rfout)" true
  page index.php '' do=walkin via=RF call=$call > /dev/null
  is "linked $what typed in again: back in, not Out" "$(row $k rfout) $(row $k ci)" "false true"
done
fresh
page index.php '' do=ci key=3222222,w1 on=1 call=K2RF > /dev/null
page index.php '' do=rfout key=3222222 out=1 call=K2RF > /dev/null
page index.php '' do=walkin via=RF call=K2RF > /dev/null
is "RF and linked, link checked out, typed in again: back in" "$(row 3222222 rfout)" false
[ $fail = 0 ] && echo "All 0.8.24 tests passed." || echo "Some 0.8.24 tests FAILED."
exit $fail
