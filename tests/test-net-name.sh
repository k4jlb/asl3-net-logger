#!/bin/bash
# Tests the net name box (0.8.9): it keeps the last net name typed (e.g. 2 CENT NET) for the next net,
# on any browser, until someone types a new one. Runs the real pages from a temp copy, never goes online.
#   bash tests/test-net-name.sh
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
page() {
  local f=$1; shift
  php -d session.save_path="$T/sess" -r '
    session_name("netlogger"); session_id("aaaaaaaa11"); session_start(); $_SESSION["ok"] = 1; $_SESSION["csrf"] = "tok";
    $f = $argv[1]; $p = array_slice($argv, 2);
    $_SERVER["REQUEST_METHOD"] = $p ? "POST" : "GET"; $_SERVER["REQUEST_URI"] = "/";
    foreach ($p as $kv) { $e = explode("=", $kv, 2); $_POST[$e[0]] = $e[1] ?? ""; }
    if ($p) $_POST["csrf"] = "tok";
    include $f;' "$T/web/$f" "$@" 2>&1
}
box() { page index.php | grep -o '<input name="name" maxlength="60" placeholder="Tuesday Night Net"[^>]*>'; }

[[ $(box) == *'value=""'* ]] && ok "first time: the box is empty" || bad "first time: the box is empty ($(box))"
page index.php do=start name="2 CENT NET" node=684973 >/dev/null
[ -s "$T/base/nets/active" ] && ok "net started" || bad "net started"
page index.php do=end >/dev/null; sleep 1
[[ $(box) == *'value="2 CENT NET"'* ]] && ok "next net: the box says 2 CENT NET" || bad "next net: the box says 2 CENT NET ($(box))"
page index.php do=start name="Tuesday Swap Net" node=684973 >/dev/null
page index.php do=end >/dev/null; sleep 1
[[ $(box) == *'value="Tuesday Swap Net"'* ]] && ok "a new name typed replaces it" || bad "a new name typed replaces it ($(box))"
# a node updated from 0.8.8: no saved name yet, so the newest saved net's name is used
rm -f "$T/base/nets/settings.json"
[[ $(box) == *'value="Tuesday Swap Net"'* ]] && ok "after the update: last net's name is used" || bad "after the update: last net's name ($(box))"

# 0.8.13: RF check-ins go on My regulars at End Net; deleting one with Edit takes it off My regulars
regs() { cat "$T/base/nets/regulars.txt" 2>/dev/null; }
page index.php do=start name="2 CENT NET" node=684973 >/dev/null
page index.php do=walkin via=RF call=K9ABC name="Bob Test" >/dev/null
page index.php do=end >/dev/null; sleep 1
[[ $(regs) == *'K9ABC Bob Test'* ]] && ok "RF check-in K9ABC is on My regulars after End Net" || bad "K9ABC on My regulars ($(regs))"
page index.php do=start name="2 CENT NET" node=684973 >/dev/null
k=$(php -r '$n = json_decode(file_get_contents($argv[1]), true); foreach ($n["walkins"] as $i => $w) if ($w["call"] === "K9ABC") { echo "w$i"; break; }' "$T/base/nets/$(cut -d' ' -f1 "$T/base/nets/active").json")
[ -n "$k" ] && ok "K9ABC is on the next net's list ($k)" || bad "K9ABC on the next net's list"
page index.php do=edit key="$k" oldcall=K9ABC call=K9ABC remove=1 >/dev/null
[[ $(regs) != *'K9ABC'* ]] && ok "deleted with Edit: K9ABC is off My regulars" || bad "K9ABC off My regulars ($(regs))"
page index.php do=end >/dev/null; sleep 1
page index.php do=start name="2 CENT NET" node=684973 >/dev/null
k=$(php -r '$n = json_decode(file_get_contents($argv[1]), true); foreach ($n["walkins"] as $i => $w) if ($w["call"] === "K9ABC") echo "w$i";' "$T/base/nets/$(cut -d' ' -f1 "$T/base/nets/active").json")
[ -z "$k" ] && ok "K9ABC is not carried over again" || bad "K9ABC carried over again"

# 0.8.14: Add to My regulars from the Edit box
page index.php do=walkin via=RF call=K8XYZ >/dev/null
f="$T/base/nets/$(cut -d' ' -f1 "$T/base/nets/active").json"
k=$(php -r '$n = json_decode(file_get_contents($argv[1]), true); foreach ($n["walkins"] as $i => $w) if ($w["call"] === "K8XYZ") echo "w$i";' "$f")
t=$(page index.php)
[[ $t == *'Add to My regulars</button>'* ]] && ok "Edit box has Add to My regulars" || bad "Edit box has Add to My regulars"
[[ $t == *'&quot;call&quot;:&quot;K8XYZ&quot;'*'&quot;reg&quot;:false'* ]] && ok "K8XYZ not on My regulars yet" || bad "K8XYZ not on My regulars yet"
page index.php do=edit key="$k" oldcall=K8XYZ call=K8XYZ name="Sam Smith" addreg=1 >/dev/null
[[ $(regs) == *'K8XYZ Sam Smith'* ]] && ok "Add to My regulars saves K8XYZ Sam Smith" || bad "Add to My regulars ($(regs))"
t=$(page index.php)
[[ $t == *'&quot;call&quot;:&quot;K8XYZ&quot;'*'&quot;reg&quot;:true'* ]] && ok "Edit box now shows already on My regulars" || bad "Edit box now shows already on My regulars"
c=$(php -r '$n = json_decode(file_get_contents($argv[1]), true); echo $n["walkins"][(int)substr($argv[2],1)]["name"];' "$f" "$k")
[ "$c" = "Sam Smith" ] && ok "the line's name was saved too" || bad "the line's name was saved too ($c)"

# 0.8.14: a regular added with no name gets the name looked up online (QRZ or HamDB)
echo 'K7NONE|Fred Q Real|Knoxville, TN|1' >> "$T/base/lookup/names.txt"
page index.php do=walkin via=RF call=K7NONE >/dev/null
page index.php do=end >/dev/null; sleep 1
[[ $(regs) == *'K7NONE Fred Q Real'* ]] && ok "End Net: K7NONE added with the looked-up name" || bad "K7NONE looked-up name ($(regs))"

# 0.8.16: a new net starts with My regulars only, not everyone typed in at the last net
page index.php do=start name="2 CENT NET" node=684973 >/dev/null
page index.php do=walkin via=hand call=W1HND >/dev/null
page index.php do=end >/dev/null; sleep 1
page index.php do=start name="2 CENT NET" node=684973 >/dev/null
f="$T/base/nets/$(cut -d' ' -f1 "$T/base/nets/active").json"
calls=$(php -r '$n = json_decode(file_get_contents($argv[1]), true); echo implode(" ", array_map(function ($w) { return $w["call"]; }, $n["walkins"]));' "$f")
[[ " $calls " != *' W1HND '* ]] && ok "last net's non-regular W1HND is not carried over" || bad "W1HND carried over ($calls)"
[[ " $calls " == *' K7NONE '* && " $calls " == *' K8XYZ '* ]] && ok "My regulars are on the new list ($calls)" || bad "My regulars on the new list ($calls)"
[ "$(echo $calls | wc -w)" = "$(grep -c . "$T/base/nets/regulars.txt" | awk '{print $1-1}')" ] && ok "only My regulars, nothing else" || bad "only My regulars ($calls / $(cat "$T/base/nets/regulars.txt"))"

[ $fail = 0 ] && echo "All net name tests passed." || { echo "Some net name tests FAILED."; exit 1; }
